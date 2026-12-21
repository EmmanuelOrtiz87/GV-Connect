# Idempotent per-account/inbox registry. Credentials stay in private storage.
require 'json'
spec = JSON.parse(STDIN.read)
key = spec.fetch('key')
raise 'Invalid bot key' unless key.match?(/\A[a-z0-9][a-z0-9-]{1,39}\z/)
raise 'Unsupported flow' unless spec.fetch('flow') == 'real-estate-v1'
account = Account.find(Integer(spec.fetch('accountId')))
profile = nil
account.with_lock do
  entries = account.custom_attributes.fetch('gv_connect_bots', {})
  entry = entries[key]
  if entry
    %w[companyName inboxName botName flow].each { |field| raise 'Existing bot configuration differs; explicit migration required' unless entry[field] == spec[field] }
    raise 'Existing inbox differs' if spec['inboxId'] && spec['inboxId'] != entry['inboxId']
    inbox = account.inboxes.find(entry.fetch('inboxId'))
    bot = account.agent_bots.find(entry.fetch('botId'))
    reader = account.users.find(entry.fetch('readerId'))
  else
    if spec['inboxId']
      inbox = account.inboxes.find(Integer(spec.fetch('inboxId')))
      raise 'Inbox already has a bot' if AgentBotInbox.exists?(inbox: inbox)
    else
      raise 'Inbox name exists; use its explicit inboxId after review' if account.inboxes.exists?(name: spec.fetch('inboxName'))
      channel = Channel::Api.create!(account: account)
      inbox = account.inboxes.create!(name: spec.fetch('inboxName'), channel: channel, enable_auto_assignment: false)
    end
    bot = account.agent_bots.create!(name: spec.fetch('botName'))
    reader = User.create!(name: "GV Bot · #{key}", email: "gv-bot-#{account.id}-#{key}-#{SecureRandom.hex(8)}@gentlevanguard.local", password: "Gv!#{SecureRandom.hex(48)}", confirmed_at: Time.current)
    AccountUser.create!(account: account, user: reader, role: :agent)
    InboxMember.create!(inbox: inbox, user: reader)
    AgentBotInbox.create!(agent_bot: bot, inbox: inbox, status: :active)
    entry = spec.slice('companyName', 'inboxName', 'botName', 'flow').merge('inboxId' => inbox.id, 'botId' => bot.id, 'readerId' => reader.id, 'activatedAt' => Time.now.to_i)
    entries[key] = entry
    account.update!(custom_attributes: account.custom_attributes.merge('gv_connect_bots' => entries))
  end
  assignment = AgentBotInbox.find_by!(inbox: inbox)
  raise 'Bot assignment changed; inspect configuration' unless assignment.agent_bot_id == bot.id && assignment.active?
  profile = { baseUrl: ENV.fetch('FRONTEND_URL'), accountId: account.id, inboxId: inbox.id, activatedAt: entry.fetch('activatedAt'), companyName: entry.fetch('companyName'), flow: entry.fetch('flow'), readerToken: reader.access_token.token, botToken: bot.access_token.token }
end
FileUtils.mkdir_p('/app/storage/gv-private/bots')
File.write("/app/storage/gv-private/bots/bridge-#{key}.json", JSON.pretty_generate(profile), perm: 0600)
puts({ accountId: profile[:accountId], inboxId: profile[:inboxId], key: key, profileWritten: true }.to_json)
