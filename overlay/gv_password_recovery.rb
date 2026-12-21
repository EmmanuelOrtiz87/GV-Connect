# Keep Devise's password policy and the browser's existing response contract.
module GvPasswordRecovery
  def update
    token = params[:reset_password_token]
    user = gv_recover(token) if token.is_a?(String) && token.present?
    return render json: { message: 'Invalid token', redirect_url: '/' }, status: 422 unless user

    if user.mfa_enabled?
      # The web client redirects after success. Expire its session cookie and let
      # the regular sign-in controller handle the second factor.
      response.headers['expiry'] = '0'
      return render json: { data: {}, mfa_required: true }
    end

    send_auth_headers(user)
    render partial: 'devise/auth', formats: [:json], locals: { resource: user }
  end

  private

  def gv_recover(token)
    password = params[:password]
    confirmation = params[:password_confirmation]
    return unless [password, confirmation].all? { |value| value.is_a?(String) && value.present? }

    digest = Devise.token_generator.digest(User, :reset_password_token, token)
    User.transaction do
      # Lock before checking freshness so only one request can consume the code.
      user = User.lock.find_by(reset_password_token: digest)
      next unless user&.reset_password_period_valid?
      user.skip_confirmation! unless user.confirmed?
      user.confirmation_token = nil
      next unless user.reset_password(password, confirmation)

      user
    end
  end
end

module GvRevokeRecoveredSessions
  extend ActiveSupport::Concern

  included do
    # The password and the web sessions must change in the same database write.
    # This also covers resets initiated via Devise outside the HTTP controller.
    before_update do
      self.tokens = {} if will_save_change_to_encrypted_password? && reset_password_token_in_database.present?
    end
  end
end

Rails.application.config.to_prepare do
  User.include(GvRevokeRecoveredSessions) unless User < GvRevokeRecoveredSessions
  controller = DeviseOverrides::PasswordsController
  controller.prepend(GvPasswordRecovery) unless controller < GvPasswordRecovery
end
