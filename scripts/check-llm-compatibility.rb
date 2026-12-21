# Exercise upstream's RubyLLM boundary against a local OpenAI-compatible server, no real API keys.
raise 'LLM compatibility check restricted to recovery lab' unless ENV.fetch('FRONTEND_URL').match?(%r{\Ahttp://127\.0\.0\.1:\d+\z})
require 'socket'
server = TCPServer.new('127.0.0.1', 0)
requests = []
worker = Thread.new do
  loop do
    socket = server.accept
    first = socket.gets
    break unless first
    verb, path, = first.split(' ')
    headers = {}
    while (line = socket.gets) && line != "\r\n"
      key, value = line.split(':', 2); headers[key.downcase] = value.strip
    end
    body = socket.read(headers.fetch('content-length', '0').to_i)
    requests << { verb: verb, path: path, auth: headers['authorization'], body: JSON.parse(body) }
    payload = { id: 'gv-synthetic-llm', object: 'chat.completion', model: 'gpt-4.1-mini',
      choices: [{ index: 0, message: { role: 'assistant', content: 'Compatibilidad GV verificada' }, finish_reason: 'stop' }],
      usage: { prompt_tokens: 5, completion_tokens: 4, total_tokens: 9 } }.to_json
    socket.write("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: #{payload.bytesize}\r\nConnection: close\r\n\r\n#{payload}")
    socket.close
  end
rescue IOError, Errno::EBADF
end
begin
  Llm::Config.reset!
  result = Llm::Config.with_api_key('gv-synthetic-only', api_base: "http://127.0.0.1:#{server.addr[1]}/v1") do |context|
    context.chat(model: 'gpt-4.1-mini', provider: :openai, assume_model_exists: true).ask('Prueba sintética GV')
  end
  raise "Response parsing failed on #{requests.map { |r| r[:path] }.join(',')}" unless result.content == 'Compatibilidad GV verificada'
  normalized = Captain::BaseTaskService.allocate.send(:build_ruby_llm_response, result, [])
  raise 'Upstream response/usage API changed' unless normalized[:message] == result.content && normalized[:usage]['total_tokens'] == 9
  raise 'Legacy instrumentation usage changed' unless result.input_tokens == 5 && result.output_tokens == 4
  unreported = RubyLLM::Message.new(role: :assistant, content: 'No usage reported')
  raise 'Unreported usage must remain nil' unless unreported.input_tokens.nil? && unreported.output_tokens.nil?
  raise 'Wrong provider request' unless requests.size == 1 && requests[0][:path] == '/v1/chat/completions' &&
    requests[0][:auth] == 'Bearer gv-synthetic-only' && requests[0][:body]['messages'].any? { |m| m['content'] == 'Prueba sintética GV' }
  puts 'GV_LLM_COMPATIBILITY=' + { rubyLlmVersion: Gem.loaded_specs.fetch('ruby_llm').version.to_s,
    upstreamContextConfigured: true, compatibleHttpRequest: true, parsedResponse: true,
    upstreamResponseAdapterVerified: true, realProviderUsed: false }.to_json
ensure
  server.close; worker.kill; worker.join; Llm::Config.reset!
end
