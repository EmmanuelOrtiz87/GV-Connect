# GV Connect requires signed Meta Cloud API payloads even for manual onboarding.
# Missing configuration must reject a webhook rather than silently accept unsigned traffic.
module GvMetaSignatureGuard
  private

  def meta_signature_verification_required?
    return true if whatsapp_channel&.provider == 'whatsapp_cloud'

    super
  end
end

Rails.application.config.to_prepare do
  Webhooks::WhatsappController.prepend(GvMetaSignatureGuard) unless Webhooks::WhatsappController < GvMetaSignatureGuard
end
