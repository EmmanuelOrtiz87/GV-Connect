require Rails.root.join('gv/assist')
Rails.application.config.filter_parameters += [:question]
Rails.application.config.after_initialize do
  require Rails.root.join('gv/assist_job')
  class Api::V1::Accounts::GvAssistController < Api::V1::Accounts::BaseController
    def status
      render json: { enabled: GvAssist.enabled?(Current.account.id), providerConfigured: GvAssist.configured?, local: GvAssist.local?, tasks: GvAssist::TASKS.keys, autoSend: false }
    end
    def create
      task = params[:task].to_s
      return render(json: { error: 'invalid_task' }, status: :unprocessable_entity) unless GvAssist::TASKS.key?(task)
      return render(json: { error: 'ai_not_enabled_for_account' }, status: :service_unavailable) unless GvAssist.enabled?(Current.account.id)
      return render(json: { error: 'ai_provider_not_configured' }, status: :service_unavailable) unless GvAssist.configured?
      conversation = Current.account.conversations.find_by!(display_id: params[:conversation_id])
      authorize conversation, :show?
      question = params[:question].to_s
      return render(json: { error: 'question_too_large' }, status: :unprocessable_entity) if question.bytesize > 2000
      # Redis SET NX is shared across Rails processes, not a per-process rate counter.
      key = "gv:assist:throttle:#{Current.account.id}:#{Current.user.id}"
      accepted = Redis::Alfred.set(key, '1', nx: true, ex: 10)
      return render(json: { error: 'rate_limited' }, status: :too_many_requests) unless accepted
      id = SecureRandom.uuid
      key = GvAssistJob.result_key(Current.account.id, Current.user.id, id)
      Redis::Alfred.setex(key, { state: 'pending', conversationId: conversation.display_id }.to_json, 600)
      language = %w[es en pt].include?(params[:language]) ? params[:language] : 'es'
      Redis::Alfred.setex("#{key}:request", { question: question, language: language }.to_json, 600)
      GvAssistJob.perform_later(Current.account.id, Current.user.id, conversation.display_id, task, id)
      render json: { jobId: id, state: 'pending', sent: false }, status: :accepted
    rescue GvAssist::Unavailable
      render json: { error: 'ai_provider_unavailable' }, status: :bad_gateway
    end
    def show
      return head :not_found unless params[:id].to_s.match?(/\A[0-9a-f-]{36}\z/)
      key = GvAssistJob.result_key(Current.account.id, Current.user.id, params[:id])
      raw = Redis::Alfred.get(key)
      return head :not_found unless raw
      result = JSON.parse(raw)
      conversation = Current.account.conversations.find_by!(display_id: result.fetch('conversationId'))
      authorize conversation, :show?
      return render(json: { error: 'ai_not_enabled_for_account' }, status: :service_unavailable) unless GvAssist.enabled?(Current.account.id)
      render json: result
    end
  end
  Rails.application.routes.prepend do
    get '/api/v1/accounts/:account_id/gv_assist/status', to: 'api/v1/accounts/gv_assist#status'
    post '/api/v1/accounts/:account_id/gv_assist', to: 'api/v1/accounts/gv_assist#create'
    get '/api/v1/accounts/:account_id/gv_assist/:id', to: 'api/v1/accounts/gv_assist#show'
  end
end
