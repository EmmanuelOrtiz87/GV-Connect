# Local synthetic pilot QA identity; never resets an existing operator password.
require 'json'
raise 'Local pilot only' unless ENV['FRONTEND_URL'] == 'http://localhost:4200'
account = Account.find_by!(name: 'GentleVanguard · piloto interno')
file = '/app/storage/gv-private/qa-browser.json'
if File.exist?(file)
  credentials = JSON.parse(File.read(file))
  user = User.find_by(email: credentials.fetch('email'))
  raise 'Existing QA identity changed; inspect it before re-provisioning' unless user && user.valid_password?(credentials.fetch('password'))
else
  credentials = { email: "qa-connect-#{SecureRandom.hex(8)}@gentlevanguard.local", password: "Gv!#{SecureRandom.hex(48)}" }
  user = User.create!(name: 'GV QA · pruebas locales', email: credentials[:email], password: credentials[:password], confirmed_at: Time.current)
  AccountUser.create!(account: account, user: user, role: :administrator)
  FileUtils.mkdir_p(File.dirname(file))
  File.write(file, JSON.pretty_generate(credentials), perm: 0600)
end
puts({ qa_profile_written: true }.to_json)
