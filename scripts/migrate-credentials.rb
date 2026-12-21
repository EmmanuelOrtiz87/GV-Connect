# Idempotent credential migration. The caller must quiesce all writers and checkpoint first.
raise 'Encryption identity missing' unless Chatwoot.encryption_configured?
raise 'Migration requires legacy-read mode' if ENV['GV_WHATSAPP_SECRET_MODE'] == 'strict'
Rails.application.eager_load!
counts = { encrypted_records: 0, whatsapp_configs: 0 }
ApplicationRecord.transaction do
  ApplicationRecord.descendants.sort_by(&:name).each do |model|
    next if model.abstract_class? || !model.table_exists? || model.encrypted_attributes.blank?
    model.find_each do |row|
      values = model.encrypted_attributes.to_h { |field| [field, row.public_send(field)] }
      next unless values.any? { |field, _| !row.read_attribute_before_type_cast(field).nil? && !row.encrypted_attribute?(field) }
      row.encrypt
      row.reload
      raise 'Decrypted value changed during migration' unless values.all? { |field, value| row.public_send(field) == value }
      counts[:encrypted_records] += 1
    end
  end
  Channel::Whatsapp.find_each do |row|
    logical = row.provider_config.deep_dup
    raw = row.read_attribute_before_type_cast('provider_config')
    raw = JSON.parse(raw) if raw.is_a?(String)
    next unless GvWhatsappConfigType::SECRET_KEYS.any? { |key| raw[key].is_a?(String) && raw[key].present? }
    row.update_columns(provider_config: logical)
    raise 'WhatsApp config changed during migration' unless row.reload.provider_config == logical
    counts[:whatsapp_configs] += 1
  end
  # Verify strict reads before committing any migration.
  ActiveRecord::Encryption.config.support_unencrypted_data = false
  ENV['GV_WHATSAPP_SECRET_MODE'] = 'strict'
  ApplicationRecord.descendants.each do |model|
    next if model.abstract_class? || !model.table_exists? || model.encrypted_attributes.blank?
    model.find_each { |row| model.encrypted_attributes.each { |field| row.public_send(field) } }
  end
  Channel::Whatsapp.find_each(&:provider_config)
end
puts 'GV_MIGRATION_REPORT=' + counts.merge(strict_reads_verified: true, callbacks_skipped: true).to_json
