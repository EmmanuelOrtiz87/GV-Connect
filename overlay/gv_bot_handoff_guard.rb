# GV owns this extension. Upstream CE authorization is preserved.
# The row lock orders a bot send against human status changes in PostgreSQL.
module GvBotHandoffGuard
  def perform
    return super unless @user.is_a?(AgentBot) && @message_type.to_s == 'outgoing' && !ActiveModel::Type::Boolean.new.cast(@private)

    @conversation.with_lock do
      raise ArgumentError, 'GV_BOT_HANDOFF: conversation is no longer pending' unless @conversation.pending?

      super
    end
  end
end

Rails.application.config.to_prepare do
  Messages::MessageBuilder.prepend(GvBotHandoffGuard) unless Messages::MessageBuilder < GvBotHandoffGuard
end
