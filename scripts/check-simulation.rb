# Fail closed before a local simulation; no incoming messages are created by this preflight.
require 'json'
spec = JSON.parse(STDIN.read)
raise 'Simulation requires local pilot' unless ENV['FRONTEND_URL'] == 'http://localhost:4200'
account = Account.find(Integer(spec.fetch('accountId')))
inbox = account.inboxes.find(Integer(spec.fetch('inboxId')))
raise 'Simulation only accepts an API inbox with no delivery webhook' unless inbox.channel.is_a?(Channel::Api) && inbox.channel.webhook_url.blank?
raise 'Disable account webhooks in an isolated QA account first' if account.webhooks.exists?
raise 'Disable automation rules in an isolated QA account first' if account.automation_rules.where(active: true).exists?
bot = inbox.agent_bot_inbox&.agent_bot
raise 'Simulation requires a native polling bot without an outgoing URL' unless bot && bot.outgoing_url.blank?
puts({ simulationAllowed: true, accountId: account.id, inboxId: inbox.id }.to_json)
