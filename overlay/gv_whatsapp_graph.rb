# Single version boundary for WhatsApp REST calls; the installed target is explicit.
module GvWhatsappGraph
  def self.version
    value = ENV.fetch('GV_META_GRAPH_VERSION', 'v24.0')
    raise ArgumentError, 'Invalid Meta Graph version' unless value.match?(/\Av[1-9]\d\.0\z/)
    value
  end
end
module GvWhatsappVersionConfig
  def load(key, default)
    key == 'WHATSAPP_API_VERSION' ? GvWhatsappGraph.version : super
  end
end
Rails.application.config.after_initialize do
  require Rails.root.join('lib/global_config_service').to_s unless defined?(GlobalConfigService)
  GlobalConfigService.singleton_class.prepend(GvWhatsappVersionConfig)
end
module GvCloudGraphPaths
  def media_url(media_id)
    "#{api_base_path}/#{GvWhatsappGraph.version}/#{media_id}"
  end
  def validate_provider_config?
    response = HTTParty.get("#{business_account_path}/message_templates", headers: api_headers)
    return log_transfer_failure('waba_or_token_check', response) unless response.success?
    return true unless whatsapp_channel.provider_config_changed?
    phones = HTTParty.get("#{business_account_path}/phone_numbers", headers: api_headers, query: {fields: 'id', limit: 100})
    ids = phones.parsed_response.is_a?(Hash) ? Array(phones.parsed_response['data']) : []
    return true if phones.success? && ids.any? { |number| number['id'] == whatsapp_channel.provider_config['phone_number_id'].to_s }
    log_transfer_failure('phone_number_id_check', phones)
  end
  private
  def phone_id_path(_legacy_version = nil)
    "#{api_base_path}/#{GvWhatsappGraph.version}/#{whatsapp_channel.provider_config['phone_number_id']}"
  end
  def business_account_path
    "#{api_base_path}/#{GvWhatsappGraph.version}/#{whatsapp_channel.provider_config['business_account_id']}"
  end
end
module GvCsatGraphPath
  private
  def business_account_path
    "#{api_base_path}/#{GvWhatsappGraph.version}/#{@whatsapp_channel.provider_config['business_account_id']}"
  end
end
Rails.application.config.to_prepare do
  Whatsapp::Providers::WhatsappCloudService.prepend(GvCloudGraphPaths) unless Whatsapp::Providers::WhatsappCloudService < GvCloudGraphPaths
  Whatsapp::CsatTemplateService.prepend(GvCsatGraphPath) unless Whatsapp::CsatTemplateService < GvCsatGraphPath
end
GvWhatsappGraph.version
