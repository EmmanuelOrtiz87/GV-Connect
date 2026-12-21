# Explicitly scoped to pilot installations. Never redirect another user's mail.
class GvPilotMail
  def self.delivering_email(message)
    mailbox = ENV.fetch('GV_PILOT_RECOVERY_MAILBOX').strip.downcase
    recipients = (message.destinations + Array(message.smtp_envelope_to)).map { |address| address.to_s.downcase }.uniq
    body = message.html_part || message.text_part || message
    recovery = body.body.decoded.include?('auth/password/edit') && body.body.decoded.include?('reset_password_token')
    return if !mailbox.empty? && recipients == [mailbox] && recovery

    message.perform_deliveries = false
    Rails.logger.warn('[GV] Pilot mail outside recovery policy was suppressed')
  end
end

# Loading ActionMailer before config/initializers/mailer.rb would freeze the default localhost:25.
Rails.application.config.after_initialize do
  if ENV.key?('GV_PILOT_RECOVERY_MAILBOX')
    settings = ActionMailer::Base.smtp_settings
    unless ENV['SMTP_ADDRESS'].present? && settings[:address] == ENV['SMTP_ADDRESS'] &&
           settings[:port].to_s == ENV.fetch('SMTP_PORT', '587')
      raise 'Pilot recovery mail transport is not configured'
    end
    ActionMailer::Base.register_interceptor(GvPilotMail)
  end
end
