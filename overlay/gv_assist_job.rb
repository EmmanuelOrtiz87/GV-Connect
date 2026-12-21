require Rails.root.join('gv/assist')
class GvAssistJob < ApplicationJob
  queue_as :default
  self.log_arguments = false
  discard_on StandardError
  def self.result_key(account, user, id)
    "gv:assist:result:#{account}:#{user}:#{id}"
  end
  def perform(account_id, user_id, display_id, task, id)
    key = self.class.result_key(account_id, user_id, id)
    # A duplicate delivery never invokes the provider twice, including after uncertain completion.
    owned = Redis::Alfred.set("#{key}:started", '1', nx: true, ex: 900)
    return unless owned
    request = JSON.parse(Redis::Alfred.get("#{key}:request") || '{}')
    question = request.fetch('question')
    account = Account.find(account_id)
    user = User.find(user_id)
    membership = account.account_users.find_by!(user_id: user.id)
    conversation = account.conversations.find_by!(display_id: display_id)
    context = { user: user, account: account, account_user: membership }
    raise GvAssist::Unavailable unless account.active? && GvAssist.enabled?(account.id) && ConversationPolicy.new(context, conversation).show?
    messages = task == 'help' ? [] : conversation.messages.where(private: false, message_type: [0, 1]).where.not(content: nil).order(id: :desc).limit(30).reverse
    parts = messages.map { |m| { role: m.incoming? ? 'customer' : 'operator', text: m.content.to_s.truncate(700) } }
    parts.shift while parts.to_json.bytesize > 22_000
    text = GvAssist.generate(task: task, transcript: parts.to_json, question: question, language: request.fetch('language', 'es'))
    Redis::Alfred.setex(key, { state: 'ready', text: text, task: task, draft: true, sent: false, conversationId: display_id }.to_json, 600)
  rescue StandardError
    Redis::Alfred.setex(key, { state: 'failed', error: 'ai_generation_failed', conversationId: display_id }.to_json, 600)
  ensure
    Redis::Alfred.delete("#{key}:request") if owned
  end
end
