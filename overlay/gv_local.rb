require 'socket'
require 'timeout'
require 'json'

# A single private socket inside Sidekiq. No TCP listener or shared files containing prompts.
module GvLocal
  PATH = '/tmp/gv-assist.sock'
  MODEL = 'qwen2.5-coder:7b'

  def self.call(payload)
    Timeout.timeout(75) do
      UNIXSocket.open(PATH) do |client|
        client.puts(JSON.generate(payload))
        JSON.parse(client.gets(65_536) || '{}')
      end
    end
  rescue StandardError
    raise GvAssist::Unavailable, 'Local assistant unavailable'
  end

  def self.serve
    abort 'Not the local pilot' unless ENV['GV_AI_BASE_URL'] == 'local://ollama' &&
      ENV['FRONTEND_URL'] == 'http://localhost:4200' && ENV['GV_AI_MODEL'] == MODEL &&
      ENV['GV_AI_API_KEY'].to_s.empty? && ENV['VC_INSTANCE'].to_s.empty?
    STDOUT.sync = true
    File.umask(0o077)
    File.open(PATH + '.lock', 'w') do |lock|
      exit 0 unless lock.flock(File::LOCK_EX | File::LOCK_NB)
      File.unlink(PATH) if File.socket?(PATH)
      UNIXServer.open(PATH) do |server|
        puts 'READY'
        loop do
          readable = IO.select([STDIN, server]).first
          break if readable.include?(STDIN)
          client = server.accept
          begin
            line = Timeout.timeout(3) { client.gets(196_608) }
            next unless line&.end_with?("\n")
            puts line
            reply = Timeout.timeout(70) { STDIN.gets(65_536) }
            break unless reply&.end_with?("\n")
            client.write(reply)
          rescue Errno::EPIPE, Errno::ECONNRESET
            # The job timed out or Sidekiq stopped. Never replay a request.
            break if STDOUT.closed?
          ensure
            client.close
          end
        end
      end
    end
  end
end

GvLocal.serve if __FILE__ == $PROGRAM_NAME
