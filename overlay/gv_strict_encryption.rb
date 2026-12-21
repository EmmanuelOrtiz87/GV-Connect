# Strict reads are enabled only after a legacy migration or on a fresh installation.
Rails.application.config.after_initialize do
  mode = ENV.fetch('GV_ENCRYPTION_STRICT', 'false')
  raise 'Invalid GV encryption policy' unless %w[true false].include?(mode)
  if mode == 'true'
    raise 'Strict encryption identity missing' unless Chatwoot.encryption_configured?
    ActiveRecord::Encryption.config.support_unencrypted_data = false
  end
end
