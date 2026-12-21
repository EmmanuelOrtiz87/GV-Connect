# Encrypt only sensitive values: routing JSONB keys remain queryable by upstream.
# Ciphertexts bypass Rails' legacy plaintext fallback and fail closed on corruption.
class GvWhatsappConfigType < ActiveRecord::ConnectionAdapters::PostgreSQL::OID::Jsonb
  SECRET_KEYS = %w[api_key webhook_verify_token verification_pin app_secret app_secret_key client_secret api_secret recipient_aliases].freeze
  class InvalidSecret < StandardError; end

  def serialize(value)
    return super if value.nil?
    raise InvalidSecret, 'WhatsApp provider configuration must be an object' unless value.is_a?(Hash)
    protected = value.stringify_keys.dup
    SECRET_KEYS.each do |field|
      secret = protected[field]
      next if secret.nil? || secret == ''
      raise InvalidSecret, 'WhatsApp secret must be text' unless secret.is_a?(String)
      raise InvalidSecret, 'WhatsApp encryption identity missing' unless Chatwoot.encryption_configured?
      protected[field] = { 'gv_secret' => 1, 'ciphertext' => ActiveRecord::Encryption.encryptor.encrypt(JSON.generate({ 'field' => field, 'value' => secret })) }
    end
    super(protected)
  end

  def deserialize(value)
    config = super
    return config if config.nil?
    raise InvalidSecret, 'Stored WhatsApp configuration is not an object' unless config.is_a?(Hash)
    mode = ENV.fetch('GV_WHATSAPP_SECRET_MODE', 'legacy-read')
    raise InvalidSecret, 'Unsupported WhatsApp credential mode' unless %w[legacy-read strict].include?(mode)
    SECRET_KEYS.each do |field|
      secret = config[field]
      next if secret.nil? || secret == ''
      if secret.is_a?(Hash)
        unless secret.keys.sort == %w[ciphertext gv_secret] && secret['gv_secret'] == 1 && secret['ciphertext'].is_a?(String)
          raise InvalidSecret, 'Unsupported WhatsApp secret envelope'
        end
        raise InvalidSecret, 'WhatsApp encryption identity missing' unless Chatwoot.encryption_configured?
        decoded = JSON.parse(ActiveRecord::Encryption.encryptor.decrypt(secret['ciphertext']))
        unless decoded.is_a?(Hash) && decoded['field'] == field && decoded['value'].is_a?(String)
          raise InvalidSecret, 'WhatsApp secret context mismatch'
        end
        config[field] = decoded['value']
      elsif !secret.is_a?(String) || mode == 'strict'
        raise InvalidSecret, 'Unmigrated WhatsApp credential rejected'
      end
    end
    config
  rescue JSON::ParserError
    raise InvalidSecret, 'Malformed WhatsApp secret payload'
  end
end

Rails.application.config.to_prepare do
  Channel::Whatsapp.attribute :provider_config, GvWhatsappConfigType.new
end
Rails.application.config.filter_parameters += GvWhatsappConfigType::SECRET_KEYS.map(&:to_sym)
