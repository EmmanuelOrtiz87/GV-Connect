# Run with Rails runner against the isolated pilot. Everything rolls back.
account = Account.find_by!(name: 'GentleVanguard · piloto interno')
inbox = account.inboxes.find_by!(name: 'Inmobiliaria · validación local')
bot = account.agent_bots.find_by!(name: 'GV Inmobiliaria — flujo nativo')
ActiveRecord::Base.transaction do
  contact = account.contacts.create!(name: 'QA atomic handoff', phone_number: '+5491100000098')
  link = ContactInbox.create!(contact: contact, inbox: inbox, source_id: SecureRandom.uuid)
  conversation = account.conversations.create!(inbox: inbox, contact: contact, contact_inbox: link, status: :pending)
  Messages::MessageBuilder.new(bot, conversation, {content: 'QA pending allowed', message_type: 'outgoing'}).perform
  conversation.open!
  denied = false
  begin
    Messages::MessageBuilder.new(bot, conversation, {content: 'QA must never send after human handoff', message_type: 'outgoing'}).perform
  rescue ArgumentError => e
    denied = e.message.include?('GV_BOT_HANDOFF')
  end
  raise 'FAIL: bot wrote to an open human conversation' unless denied
  raise 'FAIL: unexpected outgoing message persisted' unless conversation.messages.outgoing.count == 1
  puts 'PASS: pending reply allowed; open conversation rejects bot; no extra message persisted'
  raise ActiveRecord::Rollback
end
