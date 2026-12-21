# Exercise the production Rack::Attack store against the real isolated Redis.
raise 'Cache check restricted to recovery lab' unless ENV.fetch('FRONTEND_URL').match?(%r{\Ahttp://127\.0\.0\.1:\d+\z})
require 'stringio'
key = 'gv-qa-cache-' + SecureRandom.hex(12)
namespaced = 'velma:' + key
other = 'alfred:' + key
raw = Redis.new(Redis::Config.app)
store = Rack::Attack.cache.store
warnings = StringIO.new
original_stderr = $stderr
begin
  raw.set(other, 'other-namespace', ex: 60)
  $stderr = warnings
  first = store.increment(key, 1, expires_in: 30)
  ttl = raw.ttl(namespaced)
  raise 'Namespaced counter did not receive its expiry' unless first == 1 && ttl.between?(1, 30)
  raise 'Unprefixed counter created' if raw.exists?(key)
  results = 4.times.map { Thread.new { 16.times.map { store.increment(key, 1, expires_in: 30) } } }.flat_map(&:value)
  raise 'Concurrent increments were lost or duplicated' unless results.sort == (2..65).to_a
  raise 'Counter changed another namespace' unless raw.get(other) == 'other-namespace'
  raise 'Expiry was reset or lost' unless raw.ttl(namespaced).between?(1, ttl)
  raise 'Redis namespace still uses deprecated blind passthrough' if warnings.string.include?('blind passthrough')
  client_ip = "2001:db8:#{SecureRandom.hex(2)}:#{SecureRandom.hex(2)}::42"
  client = ActionDispatch::Integration::Session.new(Rails.application)
  client.host!('127.0.0.1')
  email = "gv-rate-#{SecureRandom.hex(8)}@example.invalid"
  statuses = 6.times.map do
    client.post('/auth/sign_in', params: { email: email, password: 'invalid-synthetic' }.to_json,
      headers: { 'REMOTE_ADDR' => client_ip, 'CONTENT_TYPE' => 'application/json', 'ACCEPT' => 'application/json' })
    client.response.status
  end
  raise 'Synthetic remote address not applied' unless client.request.remote_ip == client_ip
  raise 'Login rate limit changed' unless statuses == [401, 401, 401, 401, 401, 429]
  $stderr = original_stderr
  puts 'GV_CACHE_COMPATIBILITY=' + { counterCreatedWithExpiry: true, namespacePreserved: true,
    concurrentIncrements: 64, atomicIncrements: true, otherNamespacePreserved: true,
    expiryNotExtended: true, blindPassthroughWarnings: 0, loginRateLimitEnforced: true,
    sixthInvalidLoginRejected: true, noExternalProvider: true }.to_json
ensure
  $stderr = original_stderr
  original_stderr.write(warnings.string) unless warnings.string.empty?
  raw.del(namespaced, key, other)
  raw.close
end
