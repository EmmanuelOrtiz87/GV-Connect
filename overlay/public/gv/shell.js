// Adapted from GV's shared vanilla shell template; canonical CSS and tokens retained.
(() => {
  'use strict';
  const words = {
    es: { language: 'Idioma', theme: 'Cambiar tema', light: 'Tema claro', dark: 'Tema oscuro', skip: 'Ir a la aplicación', paused: 'Recuperación: envíos pausados', footer: 'Una solución de GentleVanguard', assistant: 'Asistente GV' },
    en: { language: 'Language', theme: 'Change theme', light: 'Light theme', dark: 'Dark theme', skip: 'Skip to application', paused: 'Recovery: delivery paused', footer: 'A GentleVanguard solution', assistant: 'GV Assistant' },
    pt: { language: 'Idioma', theme: 'Alterar tema', light: 'Tema claro', dark: 'Tema escuro', skip: 'Ir para o aplicativo', paused: 'Recuperação: envios pausados', footer: 'Uma solução GentleVanguard', assistant: 'Assistente GV' },
  };
  const read = key => { try { return localStorage.getItem(key); } catch { return null; } };
  const save = (key, value) => { try { localStorage.setItem(key, value); } catch { /* Private browser still works for this visit. */ } };
  let language = ['es', 'en', 'pt'].includes(read('gv-cc-lang')) ? read('gv-cc-lang') : 'es';
  let theme = read('gv-cc-theme') === 'light' ? 'light' : 'dark';
  const el = (tag, cls, text) => { const node = document.createElement(tag); if (cls) node.className = cls; if (text) node.textContent = text; return node; };
  const skip = el('a', 'gv-connect-skip'); skip.href = '#app';
  const header = el('header', 'gv-topbar gv-connect-header'); header.id = 'gv-connect-header';
  const inner = el('div', 'gv-topbar-inner');
  const brand = el('a', 'gv-brand'); brand.href = '/app'; brand.setAttribute('aria-label', 'GV Connect');
  const logo = el('img', 'gv-brand-logo'); logo.src = '/gv/icon.svg'; logo.alt = ''; logo.width = 30; logo.height = 30;
  brand.append(logo, el('span', 'gv-connect-name', 'GV Connect'));
  const controls = el('div', 'gv-shell-controls');
  const selector = el('select', 'gv-connect-language'); selector.id = 'gv-connect-language';
  [['es','Español'],['en','English'],['pt','Português']].forEach(([value, label]) => { const option = el('option', '', label); option.value = value; selector.append(option); });
  const toggle = el('button', 'gv-connect-theme'); toggle.type = 'button'; toggle.id = 'gv-connect-theme';
  controls.append(selector, toggle); inner.append(brand, controls); header.append(inner);
  const footer = el('footer', 'gv-connect-footer'); footer.id = 'gv-connect-footer';
  document.body.prepend(skip, header); document.body.append(footer);
  document.body.classList.add('gv-connect-shell');
  const appRoot = document.getElementById('app'); appRoot.setAttribute('tabindex', '-1');
  const vue = () => appRoot.__vue_app__?.config.globalProperties;
  function applyLanguage(persistProfile = false) {
    const t = words[language]; document.documentElement.lang = language; selector.value = language;
    selector.setAttribute('aria-label', t.language); skip.textContent = t.skip; footer.textContent = t.footer + (document.querySelector('meta[name="gv-recovery-paused"]')?.content === 'true' ? ' · ' + t.paused : '');
    toggle.setAttribute('aria-label', t.theme); toggle.textContent = theme === 'dark' ? t.light : t.dark;
    const globals = vue(); const locale = language === 'pt' ? 'pt_BR' : language;
    if (globals?.$i18n) globals.$i18n.locale = locale;
    if (persistProfile && globals?.$store?.getters.getCurrentUser?.id) globals.$store.dispatch('updateUISettings', {locale});
    window.dispatchEvent(new CustomEvent('gv-language', {detail: {language}}));
  }
  function applyTheme() {
    document.documentElement.dataset.theme = theme; document.documentElement.style.colorScheme = theme;
    document.body.classList.toggle('dark', theme === 'dark');
    save('gv-cc-theme', theme); save('color_scheme', theme);
    toggle.textContent = theme === 'dark' ? words[language].light : words[language].dark;
    window.dispatchEvent(new CustomEvent('gv-theme', {detail: {theme}}));
  }
  selector.addEventListener('change', () => { language = selector.value; save('gv-cc-lang', language); applyLanguage(true); });
  toggle.addEventListener('click', () => { theme = theme === 'dark' ? 'light' : 'dark'; applyTheme(); });
  window.addEventListener('storage', event => {
    if (event.key === 'gv-cc-lang' && words[event.newValue]) { language = event.newValue; applyLanguage(); }
    if (event.key === 'gv-cc-theme' && ['light','dark'].includes(event.newValue)) { theme = event.newValue; applyTheme(); }
  });
  applyTheme(); applyLanguage();
  // Mount is owned by the pinned Vue entrypoint. Reapply when the profile is hydrated.
  let mounted = false;
  const observer = new MutationObserver(() => {
    if (!mounted && vue()) {
      mounted = true; applyLanguage();
      vue().$store?.subscribe(mutation => { if (mutation.type === 'SET_CURRENT_USER') queueMicrotask(() => applyLanguage()); });
    }
    const current = document.body.classList.contains('dark') ? 'dark' : 'light';
    if (current !== theme) { theme = current; applyTheme(); }
  });
  observer.observe(document.body, {attributes: true, attributeFilter: ['class']});
  const mountTimer = setInterval(() => { if (vue()) { applyLanguage(); clearInterval(mountTimer); } }, 250);
  setTimeout(() => clearInterval(mountTimer), 5000);
  window.addEventListener('pagehide', () => { observer.disconnect(); clearInterval(mountTimer); }, {once: true});
})();
