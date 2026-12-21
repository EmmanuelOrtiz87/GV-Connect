# Real Rails middleware/controllers and cryptography; synthetic user rolled back.
raise 'Authentication check restricted to recovery lab' unless ENV.fetch('FRONTEND_URL').match?(%r{\Ahttp://127\.0\.0\.1:\d+\z})
require 'securerandom'
headers = { 'CONTENT_TYPE' => 'application/json', 'ACCEPT' => 'application/json' }
client = -> { ActionDispatch::Integration::Session.new(Rails.application).tap { |session| session.host!('127.0.0.1') } }
post = lambda do |session, payload|
  session.post('/auth/sign_in', params: payload.to_json, headers: headers)
  session.response
end
report = {}
# Exercise the pilot's routing policy in memory. Never send a message from this test.
previous_mailbox = ENV['GV_PILOT_RECOVERY_MAILBOX']
begin
  allowed = 'recovery@example.test'
  ENV['GV_PILOT_RECOVERY_MAILBOX'] = allowed
  body = 'auth/password/edit?reset_password_token=fixture'
  [[allowed, nil, body, true], ['other@example.test', nil, body, false],
   [allowed, 'cc@example.test', body, false], [allowed, nil, 'other', false]].each do |to, cc, content, expected|
    message = Mail.new
    message.to = to
    message.cc = cc if cc
    message.body = content
    GvPilotMail.delivering_email(message)
    raise 'Unexpected pilot mail routing' unless message.perform_deliveries == expected
  end
  report[:restrictedPilotMail] = true
ensure
  ENV['GV_PILOT_RECOVERY_MAILBOX'] = previous_mailbox
end
ActiveRecord::Base.transaction do
  password = 'Gv.AuthFixture.2026!A'
  changed_password = 'Gv.AuthReset.2026!B'
  email = "gv-auth-#{SecureRandom.hex(8)}@example.invalid"
  user = User.new(name: 'GV synthetic auth compatibility', email: email,
    password: password, password_confirmation: password)
  user.skip_confirmation!
  user.save!

  anonymous = client.call
  anonymous.get('/api/v1/profile', headers: headers)
  raise 'Anonymous profile accepted' unless anonymous.response.status == 401
  raise 'Invalid password accepted' unless post.call(client.call, { email: email, password: 'incorrect-synthetic' }).status == 401
  session = client.call
  response = post.call(session, { email: email, password: password })
  raise 'Password login failed' unless response.status == 200
  auth = %w[access-token client uid token-type].to_h { |key| [key, response.headers[key]] }
  raise 'Authentication headers missing' if auth.values.any?(&:blank?)
  session.get('/api/v1/profile', headers: headers.merge(auth))
  raise 'Authenticated profile failed' unless session.response.status == 200
  foreign_account = Account.order(:id).first!
  session.get("/api/v1/accounts/#{foreign_account.id}/inboxes", headers: headers.merge(auth))
  raise 'User accessed an unrelated account' unless [401, 403, 404].include?(session.response.status)
  report.merge!(anonymousRejected: true, wrongPasswordRejected: true, passwordLogin: true,
    authenticatedProfile: true, unrelatedAccountRejected: true)
  account = Account.create!(name: 'GV synthetic authentication boundary')
  account.account_users.create!(user: user, role: :administrator)
  user_access = user.access_token || AccessToken.create!(owner: user)
  operator = client.call
  operator.get("/api/v1/accounts/#{account.id}/gv_assist/status", headers: headers.merge('api_access_token' => user_access.token))
  raise 'Operator assistant status rejected' unless operator.response.status == 200
  bot = AgentBot.create!(name: 'GV synthetic authentication bot', outgoing_url: 'http://127.0.0.1:1/synthetic')
  bot_access = bot.access_token || AccessToken.create!(owner: bot)
  machine = client.call
  machine.get("/api/v1/accounts/#{account.id}/gv_assist/status", headers: headers.merge('api_access_token' => bot_access.token))
  raise 'Bot token accessed operator assistant' unless machine.response.status == 401
  report.merge!(operatorAssistantStatus: true, validBotTokenRejectedFromOperatorAssistant: true)

  raw, encrypted = Devise.token_generator.generate(User, :reset_password_token)
  user.update_columns(reset_password_token: encrypted, reset_password_sent_at: Time.current)
  reset = User.reset_password_by_token(reset_password_token: raw,
    password: changed_password, password_confirmation: changed_password)
  raise 'Password reset failed' unless reset.errors.empty?
  user.reload
  raise 'Old password remained valid' if user.valid_password?(password)
  raise 'New password not active' unless user.valid_password?(changed_password)
  old_client = client.call
  old_client.get('/api/v1/profile', headers: headers.merge(auth))
  raise 'Session survived password recovery' unless old_client.response.status == 401
  replay = User.reset_password_by_token(reset_password_token: raw,
    password: password, password_confirmation: password)
  raise 'Reset token replay accepted' if replay.errors.empty?
  report.merge!(passwordReset: true, oldPasswordInvalidated: true, resetTokenReplayRejected: true,
    oldSessionRevoked: true)

  recover = lambda do |code, secret|
    browser = client.call
    browser.put('/auth/password', params: { reset_password_token: code,
      password: secret, password_confirmation: secret }.to_json, headers: headers)
    browser.response
  end
  code, digest = Devise.token_generator.generate(User, :reset_password_token)
  user.update_columns(reset_password_token: digest, reset_password_sent_at: 1.year.ago)
  raise 'Expired recovery accepted' unless recover.call(code, password).status == 422
  user.update_columns(reset_password_sent_at: Time.current)
  raise 'Empty password accepted' unless recover.call(code, '').status == 422
  recovered = recover.call(code, changed_password + '2')
  raise 'Browser reset failed' unless recovered.status == 200 && recovered.headers['access-token'].present?
  web_auth = %w[access-token client uid token-type].to_h { |key| [key, recovered.headers[key]] }
  old_client.get('/api/v1/profile', headers: headers.merge(web_auth))
  raise 'New session unavailable' unless old_client.response.status == 200
  raise 'Browser reset replay accepted' unless recover.call(code, password).status == 422
  changed_password += '2'
  report.merge!(browserReset: true, expiredResetDenied: true, browserResetReplayDenied: true)

  management = Mfa::ManagementService.new(user: user)
  management.enable_two_factor!
  user.reload
  raw_secret = user.read_attribute_before_type_cast(:otp_secret)
  raise 'OTP secret stored as plaintext' if raw_secret == user.otp_secret || raw_secret.include?(user.otp_secret)
  backup_codes = management.verify_and_activate!
  code, digest = Devise.token_generator.generate(User, :reset_password_token)
  user.reload.update_columns(reset_password_token: digest, reset_password_sent_at: Time.current)
  recovered = recover.call(code, changed_password + '3')
  raise 'MFA reset must require sign-in' unless recovered.status == 200 &&
    recovered.headers['access-token'].blank? && JSON.parse(recovered.body)['mfa_required']
  old_client.get('/api/v1/profile', headers: headers.merge(web_auth))
  raise 'Browser session survived recovery' unless old_client.response.status == 401
  report[:browserSessionRevoked] = true
  changed_password += '3'
  report[:mfaResetRequiresSignIn] = true
  first_backup_code = backup_codes.first.dup
  challenge = post.call(client.call, { email: email, password: changed_password })
  raise 'MFA challenge missing' unless challenge.status == 206
  challenge_data = JSON.parse(challenge.body)
  raise 'MFA token missing' unless challenge_data['mfa_required'] && challenge_data['mfa_token'].present?
  token = challenge_data.fetch('mfa_token')
  raise 'Invalid OTP accepted' unless post.call(client.call, { mfa_token: token, otp_code: 'invalid' }).status == 400
  otp = user.reload.current_otp
  raise 'Valid OTP rejected' unless post.call(client.call, { mfa_token: token, otp_code: otp }).status == 200
  raise 'OTP replay accepted' unless post.call(client.call, { mfa_token: token, otp_code: otp }).status == 400
  raise 'Backup code rejected' unless post.call(client.call, { mfa_token: token, backup_code: first_backup_code }).status == 200
  raise 'Backup code replay accepted' unless post.call(client.call, { mfa_token: token, backup_code: first_backup_code }).status == 400
  raise 'Backup count did not decrease' unless Mfa::ManagementService.new(user: user.reload).remaining_backup_codes_count == 9
  report.merge!(mfaChallenge: true, otpSecretEncrypted: true, invalidOtpRejected: true,
    validOtpAccepted: true, otpReplayRejected: true, backupCodeAcceptedOnce: true)

  Mfa::ManagementService.new(user: user.reload).disable_two_factor!
  raise 'MFA disable failed' if user.reload.mfa_enabled? || user.otp_secret.present? || user.otp_backup_codes.present?
  raise 'Login after MFA disable failed' unless post.call(client.call, { email: email, password: changed_password }).status == 200
  report.merge!(mfaDisable: true, passwordLoginAfterMfaDisable: true,
    currentDeviseSecretMatchesApp: Devise.secret_key == Rails.application.secret_key_base,
    deviseVersion: Gem.loaded_specs.fetch('devise').version.to_s,
    syntheticUserRolledBack: true, rateLimitTested: false, noExternalProvider: true)
  raise ActiveRecord::Rollback
end
raise 'Synthetic user escaped rollback' if User.exists?(name: 'GV synthetic auth compatibility')
puts 'GV_AUTH_COMPATIBILITY=' + report.to_json
