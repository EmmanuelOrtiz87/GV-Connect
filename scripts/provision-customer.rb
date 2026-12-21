abort 'Community Edition required' if ChatwootApp.enterprise?
instance = ENV.fetch('VC_INSTANCE')
marker = InstallationConfig.find_by(name: 'GV_CUSTOMER_INSTANCE')
abort 'Existing installation has another identity; manual migration required' if marker && marker.value != instance
abort 'Refusing to adopt existing customer data' if !marker && Account.exists?
load '/app/gv/apply-brand.rb'
ActiveRecord::Base.transaction do
  unless marker
    account = Account.create!(name: ENV.fetch('VC_COMPANY'), locale: ENV.fetch('DEFAULT_LOCALE', 'es'))
    user = User.create!(name: ENV.fetch('VC_COMPANY'), email: ENV.fetch('VC_ADMIN_EMAIL'),
                        password: ENV.fetch('VC_ADMIN_PASSWORD'), confirmed_at: Time.current)
    AccountUser.create!(account: account, user: user, role: :administrator)
    InstallationConfig.create!(name: 'GV_CUSTOMER_INSTANCE', value: instance)
  end
  account = Account.find_by!(name: ENV.fetch('VC_COMPANY'))
  teams = { 'general' => %w[atencion], 'real-estate' => %w[ventas alquileres], 'food-service' => %w[pedidos postventa] }
  teams.fetch(ENV.fetch('VC_TEMPLATE', 'general')).each do |name|
    account.teams.find_or_create_by!(name: name) { |team| team.allow_auto_assign = false }
  end
  account.canned_responses.find_or_create_by!(short_code: 'gv_handoff') do |reply|
    reply.content = 'Te derivamos a nuestro equipo de atención para continuar con tu consulta.'
  end
end
Redis::Alfred.delete(Redis::Alfred::CHATWOOT_INSTALLATION_ONBOARDING)
puts 'GV customer identity ready (no pilot data, no channels, AI disabled)'
