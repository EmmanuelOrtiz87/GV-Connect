require 'json'

# Explicit provider addressing only. Never infer country rewrites or change contact identities.
module GvRecipientAliases
  class InvalidConfiguration < StandardError; end
  def self.parse(value)
    return {} if value.nil? || value == ''
    raise InvalidConfiguration, 'Invalid recipient alias configuration' unless value.is_a?(String) && value.bytesize <= 65_536
    entries = JSON.parse(value)
    valid = entries.is_a?(Hash) && entries.size <= 1000 && entries.all? do |canonical, destination|
      canonical.is_a?(String) && destination.is_a?(String) &&
        canonical.match?(/\A[1-9]\d{7,14}\z/) && destination.match?(/\A[1-9]\d{7,14}\z/) &&
        canonical != destination && !entries.key?(destination)
    end
    raise InvalidConfiguration, 'Invalid recipient alias configuration' unless valid && entries.values.uniq.size == entries.size
    entries
  rescue JSON::ParserError
    raise InvalidConfiguration, 'Invalid recipient alias configuration'
  end
end

module GvWhatsappRecipientAliases
  def validate_provider_config?
    GvRecipientAliases.parse(whatsapp_channel.provider_config['recipient_aliases'])
    super
  rescue GvRecipientAliases::InvalidConfiguration
    false
  end

  def recipient_params(identifier)
    aliases = GvRecipientAliases.parse(whatsapp_channel.provider_config['recipient_aliases'])
    super(aliases.fetch(identifier.to_s, identifier))
  end
end

if defined?(Rails)
  Rails.application.config.to_prepare do
    provider = Whatsapp::Providers::WhatsappCloudService
    provider.prepend(GvWhatsappRecipientAliases) unless provider < GvWhatsappRecipientAliases
  end
end
