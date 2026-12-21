# Idempotent local pilot provisioning. No enterprise unlocks or customer credentials.
raise 'GV provisioning requires community edition' if ChatwootApp.enterprise?
load Rails.root.join('gv/apply-brand.rb')
raise 'Local pilot bootstrap only' unless ENV['FRONTEND_URL'] == 'http://localhost:4200' && ENV['VC_INSTANCE'].blank?
account_marker = InstallationConfig.find_or_initialize_by(name: 'GV_PILOT_ACCOUNT_ID')
account = account_marker.value ? Account.find(account_marker.value) : Account.find_by(name: 'GentleVanguard · piloto interno')
raise 'Existing account identity changed; inspect before bootstrap' if !account && Account.exists?
account ||= Account.create!(name: 'GentleVanguard · piloto interno', locale: 'es')
account.with_lock do
  owner_marker = InstallationConfig.find_or_initialize_by(name: 'GV_PILOT_ADMIN_ID')
  user = owner_marker.value ? account.users.find(owner_marker.value) : account.account_users.administrator.order(:id).first&.user
  unless user
    user = User.create!(name: 'Administrador GV — piloto', email: ENV.fetch('GV_ADMIN_EMAIL'), password: ENV.fetch('GV_ADMIN_PASSWORD'), confirmed_at: Time.current)
    AccountUser.create!(account: account, user: user, role: :administrator)
  end
  owner_marker.value = user.id
  owner_marker.save!
  account_marker.value = account.id
  account_marker.save!
end
::Redis::Alfred.delete(::Redis::Alfred::CHATWOOT_INSTALLATION_ONBOARDING)
puts({ account_id: account.id, edition: 'ce', production_ready: false, existing_operator_identity_preserved: true }.to_json)
