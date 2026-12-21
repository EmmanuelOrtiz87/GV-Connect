# Local API-channel pilot; no WhatsApp number or external provider is connected.
require 'json'
account = Account.find_by!(name: 'GentleVanguard · piloto interno')
admin = account.account_users.administrator.order(:id).first!.user
reader = User.find_or_initialize_by(email: 'bridge-reader@gentlevanguard.local')
if reader.new_record?
  reader.name = 'GV Bot · lectura de bandeja piloto'
  reader.password = SecureRandom.base64(48) + 'Aa1!'
  reader.confirmed_at = Time.current
  reader.save!
end
AccountUser.find_or_create_by!(account: account, user: reader) { |m| m.role = :agent }
inbox = account.inboxes.find_by(name: 'Inmobiliaria · validación local')
unless inbox
  channel = Channel::Api.create!(account: account)
  inbox = account.inboxes.create!(name: 'Inmobiliaria · validación local', channel: channel, enable_auto_assignment: false)
end
[reader, admin].each { |member| InboxMember.find_or_create_by!(inbox: inbox, user: member) }
bot = account.agent_bots.find_or_create_by!(name: 'GV Inmobiliaria — flujo nativo')
AgentBotInbox.find_or_create_by!(agent_bot: bot, inbox: inbox) { |m| m.status = :active }
profile = {
  baseUrl: ENV.fetch('FRONTEND_URL'), accountId: account.id, inboxId: inbox.id,
  readerToken: reader.access_token.token, botToken: bot.access_token.token,
  activatedAt: Time.now.to_i
}
FileUtils.mkdir_p('/app/storage/gv-private')
File.write('/app/storage/gv-private/bridge-pilot.json', JSON.pretty_generate(profile), perm: 0600)
puts({account_id: account.id, inbox_id: inbox.id, agent_bot_id: bot.id, profile_written: true}.to_json)
