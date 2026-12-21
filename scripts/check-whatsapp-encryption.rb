# Integration contract: run with Rails in an isolated recovery lab, no Meta traffic.
raise 'Candidate missing native WhatsApp credential type' unless defined?(GvWhatsappConfigType)
raise 'Encryption keys missing' unless Chatwoot.encryption_configured?
original_mode = ENV['GV_WHATSAPP_SECRET_MODE']
ENV['GV_WHATSAPP_SECRET_MODE'] = 'legacy-read'
result = {}
connection = ApplicationRecord.connection
ApplicationRecord.transaction do
  secrets = GvWhatsappConfigType::SECRET_KEYS.to_h { |key| [key, SecureRandom.hex(24)] }
  config = secrets.merge('business_account_id' => 'gv-business-qa', 'phone_number_id' => 'gv-phone-qa', 'source' => 'manual_setup_v2', 'calling_enabled' => true)
  id = connection.select_value("INSERT INTO channel_whatsapp (account_id, phone_number, provider, provider_config, created_at, updated_at) VALUES (#{Account.first!.id}, '+19995550199', 'whatsapp_cloud', #{connection.quote(config.to_json)}::jsonb, NOW(), NOW()) RETURNING id")
  row = Channel::Whatsapp.find(id)
  raise 'Legacy read incompatible' unless row.provider_config == config
  row.update_columns(provider_config: row.provider_config)
  raw = connection.select_value("SELECT provider_config::text FROM channel_whatsapp WHERE id=#{id}")
  raise 'Secret present in SQL JSON' if secrets.values.any? { |value| raw.include?(value) }
  raise 'Roundtrip changed config' unless row.reload.provider_config == config
  raise 'Routing JSON query broken' unless Channel::Whatsapp.where(id: id).where("provider_config->>'business_account_id' = ?", 'gv-business-qa').exists?
  raise 'Calling flag SQL query broken' unless Channel::Whatsapp.where(id: id).where("provider_config->>'calling_enabled' = 'true'").exists?
  raise 'Provider authorization broken' unless row.provider_service.send(:api_headers)['Authorization'] == "Bearer #{secrets.fetch('api_key')}"
  row.provider_config['verification_pin'] = 'gv-new-pin'
  raise 'In-place change lost' unless row.provider_config_changed?
  row.save!(validate: false)
  raise 'In-place persistence broken' unless row.reload.provider_config['verification_pin'] == 'gv-new-pin'
  raw = connection.select_value("SELECT provider_config::text FROM channel_whatsapp WHERE id=#{id}")
  raise 'Changed PIN persisted plaintext' if raw.include?('gv-new-pin')
  # A saved/reloaded logical value is not dirty; no extra rewrites on an idle save.
  raise 'Reload became dirty' if row.provider_config_changed?
  parsed = JSON.parse(raw)
  parsed['api_key']['ciphertext'] = parsed['api_key']['ciphertext'].reverse
  rejected = false
  begin
    Channel::Whatsapp.type_for_attribute('provider_config').deserialize(parsed.to_json)
  rescue ActiveRecord::Encryption::Errors::Decryption, GvWhatsappConfigType::InvalidSecret
    rejected = true
  end
  raise 'Tampered secret accepted' unless rejected
  mode = ENV['GV_WHATSAPP_SECRET_MODE']
  begin
    ENV['GV_WHATSAPP_SECRET_MODE'] = 'strict'
    strict_rejected = false
    begin
      Channel::Whatsapp.type_for_attribute('provider_config').deserialize(config.to_json)
    rescue GvWhatsappConfigType::InvalidSecret
      strict_rejected = true
    end
    raise 'Strict mode allowed legacy plaintext' unless strict_rejected
    raise 'Strict mode cannot read encrypted JSON' unless Channel::Whatsapp.type_for_attribute('provider_config').deserialize(raw)['api_key'] == secrets.fetch('api_key')
  ensure
    mode.nil? ? ENV.delete('GV_WHATSAPP_SECRET_MODE') : ENV['GV_WHATSAPP_SECRET_MODE'] = mode
  end
  wrong_key_rejected = false
  begin
    ActiveRecord::Encryption.with_encryption_context(key_provider: ActiveRecord::Encryption::DerivedSecretKeyProvider.new(SecureRandom.hex(48))) do
      Channel::Whatsapp.type_for_attribute('provider_config').deserialize(raw)
    end
  rescue ActiveRecord::Encryption::Errors::Decryption
    wrong_key_rejected = true
  end
  raise 'Wrong key accepted' unless wrong_key_rejected
  swapped = JSON.parse(raw)
  swapped['api_key'] = swapped['app_secret']
  swapped_rejected = false
  begin
    Channel::Whatsapp.type_for_attribute('provider_config').deserialize(swapped.to_json)
  rescue GvWhatsappConfigType::InvalidSecret
    swapped_rejected = true
  end
  raise 'Field substitution accepted' unless swapped_rejected
  result = { legacyRead: true, sqlSecretsAbsent: true, routingQuery: true, callingQuery: true, providerAuthorization: true, inPlaceDirtyTracking: true, inPlacePersistence: true, idleReloadClean: true, tamperRejected: true, strictPlaintextRejected: true, strictCiphertextReadable: true, wrongKeyRejected: true, fieldSubstitutionRejected: true, syntheticTransactionRolledBack: true }
  raise ActiveRecord::Rollback
end
raise 'Synthetic WhatsApp fixture leaked' if Channel::Whatsapp.exists?(phone_number: '+19995550199')
puts 'GV_WHATSAPP_ENCRYPTION_REPORT=' + result.to_json

original_mode.nil? ? ENV.delete('GV_WHATSAPP_SECRET_MODE') : ENV['GV_WHATSAPP_SECRET_MODE'] = original_mode
