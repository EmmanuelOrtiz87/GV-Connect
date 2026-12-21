# Synthetic controller checks: no channel save, provider call, or real message.
require 'stringio'
require 'securerandom'
body = '{"object":"whatsapp_business_account","entry":[]}'
secret = SecureRandom.hex(32)
def controller_for(body, secret: nil, signature: nil)
  channel = Channel::Whatsapp.new(phone_number: '+5491100000096', provider: 'whatsapp_cloud', provider_config: secret ? { 'app_secret' => secret } : {})
  controller = Webhooks::WhatsappController.new
  controller.instance_variable_set(:@whatsapp_channel, channel)
  request = ActionDispatch::TestRequest.create
  request.env['RAW_POST_DATA'] = body
  request.env['HTTP_X_HUB_SIGNATURE_256'] = signature if signature
  controller.request = request
  controller
end
unconfigured = controller_for(body)
raise 'FAIL: manual Cloud API can skip signature verification without an app secret' unless unconfigured.send(:meta_signature_verification_required?)
raise 'FAIL: missing signature accepted' if unconfigured.send(:valid_meta_signature?)
signature = "sha256=#{OpenSSL::HMAC.hexdigest('SHA256', secret, body)}"
raise 'FAIL: valid HMAC rejected' unless controller_for(body, secret: secret, signature: signature).send(:valid_meta_signature?)
raise 'FAIL: tampered body accepted' if controller_for(body + ' ', secret: secret, signature: signature).send(:valid_meta_signature?)
raise 'FAIL: wrong secret accepted' if controller_for(body, secret: SecureRandom.hex(32), signature: signature).send(:valid_meta_signature?)
puts 'PASS: manual Cloud API requires verification; missing, tampered, wrong-secret rejected; valid HMAC accepted (5 checks)'
