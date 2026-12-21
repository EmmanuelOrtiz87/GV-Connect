(() => {
  'use strict';
  const copy = {
    es: ['Asistente GV', 'Resumen', 'Borrador de respuesta', 'Ayuda operativa', 'Pregunta para el asistente', 'Generar', 'Copiar', 'Cerrar', 'Revisá la propuesta antes de usarla. No envía mensajes ni modifica la conversación.', 'IA sin configurar para esta cuenta. El administrador debe habilitar un proveedor y autorizar la cuenta.', 'Procesando…', 'No se pudo generar. Revisá la configuración o esperá unos segundos y reintentá.'],
    en: ['GV Assistant', 'Summary', 'Reply draft', 'Operator help', 'Question for the assistant', 'Generate', 'Copy', 'Close', 'Review before use. No messages are sent and the conversation is not changed.', 'AI is not configured for this account. An administrator must configure a provider and authorize the account.', 'Processing…', 'Generation failed. Check configuration or wait a few seconds and retry.'],
    pt: ['Assistente GV', 'Resumo', 'Rascunho de resposta', 'Ajuda operacional', 'Pergunta para o assistente', 'Gerar', 'Copiar', 'Fechar', 'Revise antes de usar. Não envia mensagens nem altera a conversa.', 'IA não configurada nesta conta. O administrador deve configurar um provedor e autorizar a conta.', 'Processando…', 'Falha na geração. Verifique a configuração ou aguarde alguns segundos.'],
  };
  const lang = localStorage.getItem('gv-cc-lang') || document.documentElement.lang;
  let t = copy[lang?.slice(0, 2)] || copy.es;
  let local = false;
  const language = () => t === copy.en ? 'en' : t === copy.pt ? 'pt' : 'es';
  const localCopy = {
    es: ['Ollama local · La ayuda consulta la guía de Chatwoot. Revisá los textos antes de usarlos. No se envían automáticamente.', 'No se pudo generar el texto. Revisá que Ollama esté activo o probá la ayuda sin conexión.'],
    en: ['Local Ollama · Help uses the Chatwoot guide. Review generated text before use. Nothing is sent automatically.', 'Generation failed. Check that Ollama is running or try offline help.'],
    pt: ['Ollama local · A ajuda consulta o guia do Chatwoot. Revise os textos antes de usar. Nada é enviado automaticamente.', 'Falha ao gerar o texto. Confira se o Ollama está ativo ou use a ajuda offline.']
  };
  const host = document.createElement('div'); host.id = 'gv-assist';
  const el = (tag, text) => { const item = document.createElement(tag); if (text) item.textContent = text; return item; };
  const launch = el('button', t[0]); launch.type = 'button'; launch.hidden = true; launch.setAttribute('aria-expanded', 'false');
  const dialog = el('dialog'); dialog.setAttribute('aria-label', t[0]);
  const heading = el('h2', t[0]); const close = el('button', t[7]); close.type = 'button';
  const note = el('p', t[8]); const task = el('select'); task.setAttribute('aria-label', t[0]);
  ['summary', 'draft', 'help'].forEach((value, index) => { const option = el('option', t[index + 1]); option.value = value; task.append(option); });
  const label = el('label', t[4]); const question = el('textarea'); question.maxLength = 1800; question.rows = 3; label.append(question);
  const generate = el('button', t[5]); generate.type = 'button';
  const status = el('p'); status.setAttribute('role', 'status');
  function setStatus(index) { status.dataset.copyKey = String(index); status.textContent = local && index === 11 ? localCopy[language()][1] : t[index]; }
  const output = el('textarea'); output.readOnly = true; output.rows = 9; output.setAttribute('aria-label', t[2]);
  const clipboard = el('button', t[6]); clipboard.type = 'button'; clipboard.disabled = true;
  dialog.append(heading, close, note, task, label, generate, status, output, clipboard); host.append(launch, dialog); document.body.append(host);
  window.addEventListener('gv-language', event => {
    t = copy[event.detail?.language] || copy.es;
    launch.textContent = t[0]; heading.textContent = t[0]; close.textContent = t[7];
    note.textContent = t[8]; label.firstChild.textContent = t[4]; generate.textContent = t[5]; clipboard.textContent = t[6];
    task.setAttribute('aria-label', t[0]); dialog.setAttribute('aria-label', t[0]); output.setAttribute('aria-label', t[2]);
    if (local) note.textContent = localCopy[language()][0];
    if (status.dataset.copyKey) setStatus(Number(status.dataset.copyKey));
    Array.from(task.options).forEach((option, i) => { option.textContent = t[i + 1]; });
  });
  const scope = () => location.pathname.match(/^\/app\/accounts\/(\d+)\/conversations\/(\d+)(?:\/|$)/);
  function headers() {
    const raw = document.cookie.split('; ').find(x => x.startsWith('cw_d_session_info='));
    if (!raw) return {};
    const credentials = JSON.parse(decodeURIComponent(raw.slice('cw_d_session_info='.length)));
    return Object.fromEntries(['access-token', 'token-type', 'client', 'expiry', 'uid'].filter(key => credentials[key]).map(key => [key, credentials[key]]));
  }
  let lastPath = location.pathname;
  setInterval(() => {
    launch.hidden = !scope();
    if (lastPath !== location.pathname) { dialog.close(); output.value = ''; question.value = ''; clipboard.disabled = true; lastPath = location.pathname; }
  }, 700);
  launch.onclick = async () => {
    dialog.showModal(); launch.setAttribute('aria-expanded', 'true');
    status.textContent = ''; delete status.dataset.copyKey; generate.disabled = true;
    try {
      const match = scope(); if (!match) return;
      const response = await fetch(`/api/v1/accounts/${match[1]}/gv_assist/status`, { headers: headers() });
      if (!response.ok) throw Error();
      const config = await response.json();
      local = config.local === true;
      note.textContent = local ? localCopy[language()][0] : t[8];
      generate.disabled = !(config.enabled && config.providerConfigured);
      if (generate.disabled) setStatus(9);
    } catch { setStatus(11); }
  };
  close.onclick = () => dialog.close();
  dialog.addEventListener('close', () => { launch.setAttribute('aria-expanded', 'false'); launch.focus(); });
  generate.onclick = async () => {
    const match = scope(); if (!match) return;
    const requestPath = location.pathname;
    const hadFocus = document.activeElement === generate;
    generate.disabled = true; clipboard.disabled = true; output.value = ''; setStatus(10);
    try {
      const payload = { task: task.value, conversation_id: match[2], question: question.value };
      if (local) payload.language = language();
      const response = await fetch(`/api/v1/accounts/${match[1]}/gv_assist`, { method: 'POST', headers: { ...headers(), 'Content-Type': 'application/json' }, body: JSON.stringify(payload) });
      if (!response.ok) throw Error();
      const accepted = await response.json();
      let result;
      const deadline = Date.now() + 100000;
      while (Date.now() < deadline && location.pathname === requestPath) {
        await new Promise(done => setTimeout(done, 1200));
        const progress = await fetch(`/api/v1/accounts/${match[1]}/gv_assist/${encodeURIComponent(accepted.jobId)}`, { headers: headers() });
        if (!progress.ok) throw Error();
        result = await progress.json();
        if (result.state === 'failed') throw Error();
        if (result.state === 'ready') break;
      }
      if (result?.state !== 'ready') throw Error();
      if (location.pathname !== requestPath) return;
      output.value = result.text; clipboard.disabled = false; setStatus(8);
    } catch { if (location.pathname === requestPath) setStatus(11); }
    finally {
      if (location.pathname === requestPath) {
        generate.disabled = false;
        // Disabling a focused button blurs it. Respect any focus change during the request.
        if (hadFocus && dialog.open && document.activeElement === document.body) generate.focus();
      }
    }
  };
  clipboard.onclick = async () => { try { await navigator.clipboard.writeText(output.value); } catch { output.focus(); output.select(); } };
})();
