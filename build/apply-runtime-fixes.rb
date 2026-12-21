# Small, guarded adaptations to the pinned MIT CE runtime. No feature/license gates.
def replace_once(path, before, after)
  source = File.read(path)
  raise "Unexpected source contract: #{path}" unless source.scan(Regexp.new(Regexp.escape(before))).length == 1
  File.write(path, source.sub(before, after))
end

# Rails 7.2 emits low-level pipeline.call commands through the obsolete
# Redis::Namespace blind-passthrough API. Let Rails apply the same velma:
# prefix consistently, while keeping the existing single connection pool.
replace_once('/app/config/initializers/01_redis.rb',
  "Redis::Namespace.new('velma', redis: config, warning: true)",
  'config # velma: is applied consistently by RedisCacheStore below')
replace_once('/app/config/initializers/rack_attack.rb',
  'ActiveSupport::Cache::RedisCacheStore.new(redis: $velma, pool: false)',
  "ActiveSupport::Cache::RedisCacheStore.new(redis: $velma, pool: false, namespace: 'velma')")

# Asset compilation has no database and never configures a live AI provider.
# The flag is passed to the compiler command only, not persisted in runtime ENV.
replace_once('/app/config/initializers/ai_agents.rb',
  'Rails.application.config.after_initialize do',
  "Rails.application.config.after_initialize do\n  next if ENV['GV_BUILD_ONLY'] == 'true'")
