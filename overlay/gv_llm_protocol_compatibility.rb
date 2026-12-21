# Preserve the existing CE OpenAI-compatible contract when upgrading RubyLLM 1.x -> 2.x.
# Scope: contexts created through upstream Llm::Config only; explicit protocol selection wins.
module GvLlmChatCompletions
  def chat(**options)
    super(**{ protocol: :chat_completions }.merge(options))
  end
end

module GvLlmLegacyConfigProtocol
  def with_api_key(api_key, api_base: nil)
    super(api_key, api_base: api_base) do |context|
      context.singleton_class.prepend(GvLlmChatCompletions) unless context.is_a?(GvLlmChatCompletions)
      yield context
    end
  end
end

# CE services and instrumentation still consume the 1.x token accessors.
# Preserve nil for unreported usage; do not fabricate usage or change billing totals.
module GvLlmLegacyMessageUsage
  def input_tokens
    tokens.input
  end

  def output_tokens
    tokens.output
  end
end

Rails.application.config.to_prepare do
  if Gem.loaded_specs['ruby_llm'] && Gem.loaded_specs['ruby_llm'].version >= Gem::Version.new('2.0.0')
    target = Llm::Config.singleton_class
    target.prepend(GvLlmLegacyConfigProtocol) unless target < GvLlmLegacyConfigProtocol
    unless RubyLLM::Message.method_defined?(:input_tokens)
      RubyLLM::Message.include(GvLlmLegacyMessageUsage)
    end
  end
end
