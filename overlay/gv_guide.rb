# Reviewed extracts. Never let model output or user text supply a source URL.
module GvGuide
  ROOT = 'https://www.chatwoot.com/hc/user-guide/articles/'
  GUIDE = [
    [/\b(notas? (privadas?|internas?)|private notes?|mencion\w*|mentions?|mencoes)\b/,
     '1677229173-lesson-1-your-first-chatwoot-conversation',
     'En la conversación, elegí Nota privada antes de escribir. Pueden leerla vos y los miembros del equipo con acceso a esa conversación. El cliente no la ve. Para avisarle a un compañero, mencionalo con @.',
     'Choose Private note before typing. You and teammates with access to the conversation can read it. The customer cannot. Use @ to notify a teammate.',
     'Escolha Nota privada antes de escrever. Você e os colegas com acesso à conversa podem ler a nota. O cliente não a vê. Use @ para avisar um colega.'],
    [/\b(pendientes?|pendentes?|pending|handoff|bot|bots|derivar|transferir)\b/,
     '1677141565-chatwoot-glossary',
     'Una conversación pendiente puede estar en manos del bot. Para atenderla, pasala a Abierta y verificá la asignación antes de responder. En Connect el bot solo puede responder mientras siga pendiente.',
     'A pending conversation may be handled by a bot. Switch it to Open and check the assignment before replying. In Connect the bot can only reply while it is pending.',
     'Uma conversa pendente pode estar com o bot. Mude para Aberta e confira a atribuição antes de responder. No Connect o bot só responde enquanto ela está pendente.'],
    [/\b(resolv\w*|resolved|reabrir|reopen|cerrar conversacion|snooz\w*|posponer|adiar|estados?)\b/,
     '1677229173-lesson-1-your-first-chatwoot-conversation',
     'Al resolver una conversación, el historial se conserva. Si todavía esperás una respuesta, podés posponerla. Volvé a abrirla para retomar la atención.',
     'Resolving a conversation preserves its history. Snooze it if you are waiting for a reply. Reopen it to resume work.',
     'Resolver a conversa mantém o histórico. Adie se estiver esperando uma resposta. Reabra para retomar o atendimento.'],
    [/\b(bandejas?|inbox(?:es)?|caixa de entrada|canales?|channels?|canais|canal)\b/,
     '1677492191-adding-inboxes',
     'El canal es el medio de contacto. La bandeja reúne sus conversaciones. En Configuración, abrí Bandejas de entrada, agregá una bandeja, elegí el canal y asigná los agentes que deben atenderlo.',
     'The channel is how customers contact you. Its inbox holds conversations. In Settings, open Inboxes, add an inbox, choose a channel and assign agents.',
     'O canal é o meio de contato. A caixa de entrada reúne as conversas. Em Configurações, abra Caixas de entrada, adicione uma caixa, escolha o canal e atribua os agentes.'],
    [/\b(asign\w*|assign\w*|atribui\w*|equipos?|teams?|equipes?)\b/,
     '1677492970-adding-teams',
     'En los detalles de la conversación, elegí el equipo o agente responsable. Si no aparece, revisá con un administrador su acceso a la bandeja y su pertenencia al equipo.',
     'Select the responsible team or agent in the conversation details. If missing, ask an administrator to check inbox access and team membership.',
     'Nos detalhes da conversa, selecione a equipe ou o agente. Se não aparecer, peça ao administrador para conferir o acesso à caixa e a participação na equipe.'],
    [/\b(etiquetas?|labels?|tags?)\b/, '1677496066-how-to-add-labels',
     'Creá la etiqueta en Configuración, en Etiquetas. Seleccionala en los detalles de la conversación para clasificarla y buscarla por etiqueta.',
     'Create a label under Settings, Labels. Select it in the conversation details to categorize the conversation and filter by label.',
     'Crie a etiqueta em Configurações, Etiquetas. Selecione nos detalhes da conversa para classificar e filtrar por etiqueta.'],
    [/\b(respuestas? (rapidas?|guardadas?|predefinidas?)|canned responses?|respostas? (rapidas?|prontas?))\b/,
     '1677501325-how-to-create-saved-reply-templates-with-canned-responses',
     'Guardá el texto y su atajo en Respuestas predefinidas dentro de Configuración. Escribí / en el editor para elegir una respuesta. Revisala antes de enviarla.',
     'Save a shortcut and text under Settings, Canned responses. Type / in the editor to select a response. Review before sending.',
     'Salve o atalho e o texto em Configurações, Respostas prontas. Digite / no editor para selecionar a resposta. Revise antes de enviar.'],
    [/\b(prioridad\w*|priorit\w*|prioridade\w*)\b/, '1682679737-how-to-assign-a-priority',
     'Abrí los detalles de la conversación, buscá Prioridad y elegí el nivel que corresponda a la urgencia del caso.',
     'Open conversation details and select the appropriate priority for the urgency of the case.',
     'Abra os detalhes da conversa e selecione a prioridade conforme a urgência do caso.'],
    [/\b(filtros?|filter\w*|filtrar)\b/, '1677688192-how-to-use-conversation-filters',
     'En la lista de conversaciones, abrí Filtros, elegí los criterios y aplicalos. Si faltan resultados, revisá los filtros activos.',
     'Open Filters in the conversation list, choose criteria and apply them. Check active filters if results are missing.',
     'Abra Filtros na lista de conversas, escolha os critérios e aplique. Confira os filtros ativos se faltarem resultados.'],
    [/\b(whatsapp|24 horas|24 hours)\b/, '1754940076-whatsapp-templates',
     'En WhatsApp, fuera de las 24 horas posteriores al último mensaje del cliente, necesitás una plantilla aprobada para iniciar el contacto. Comprobá la hora y el consentimiento antes de enviar.',
     'On WhatsApp, outside the 24 hours following the last customer message, use an approved template to initiate contact. Check timing and consent before sending.',
     'No WhatsApp, após 24 horas da última mensagem do cliente, use um modelo aprovado para iniciar o contato. Confira o horário e o consentimento antes de enviar.']
  ].freeze

  def self.answer(question, language)
    i = %w[es en pt].index(language) || 0
    query = question.downcase.unicode_normalize(:nfd).gsub(/\p{Mn}/, '')
    matches = GUIDE.select { |entry| entry.first.match?(query) }
    if matches.empty? || matches.size > 2 || query.match?(/\b(precio\w*|cost\w*|price\w*|preco\w*|password\w*|senha\w*|contrasena\w*|tokens?|factura\w*|api key|secret\w*|borrar|delete|excluir)\b/)
      return ['No encontré una respuesta documentada. Consultá la guía o precisá la pregunta.',
              'No documented answer found. Check the guide or narrow your question.',
              'Não encontrei uma resposta documentada. Consulte o guia ou detalhe sua pergunta.'][i] +
             "\nhttps://www.chatwoot.com/hc/user-guide/en"
    end
    matches.map { |entry| "#{entry[i + 2]}\n\n#{%w[Fuente Source Fonte][i]} · Chatwoot\n#{ROOT}#{entry[1]}" }.join("\n\n")
  end
end
