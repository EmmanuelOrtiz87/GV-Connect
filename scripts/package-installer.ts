import {
  mkdtempSync,
  mkdirSync,
  lstatSync,
  copyFileSync,
  readFileSync,
  writeFileSync,
} from 'node:fs';
import { resolve, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import ts from 'typescript';
const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const runtime = resolve(root, '.runtime');
mkdirSync(runtime, { recursive: true });
const output = mkdtempSync(resolve(runtime, 'installer-package-'));
const fromRepository = process.argv.includes('--from-repository');
const repository = process.argv.includes('--repository');
const bundle = resolve(output, 'gv-connect');
mkdirSync(bundle);
// Explicit allowlist: never copy .env, instances, backups, laboratory or customer data.
for (const file of [
  'build/apply-runtime-fixes.rb',
  'build/check-image-processing.rb',
  'build/emitted-modules.mjs',
  'build/i18n-compatibility.spec.ts.fixture',
  'build/replace-default-json.rb',
  'deploy/locked/Gemfile',
  'deploy/locked/Gemfile.lock',
  'deploy/locked/package.json',
  'deploy/locked/pnpm-lock.yaml',
  'overlay/chatwoot-rails81.patch',
  'overlay/gv_assist.rb',
  'overlay/gv_assist_controller.rb',
  'overlay/gv_assist_job.rb',
  'overlay/gv_bot_handoff_guard.rb',
  'overlay/gv_guide.rb',
  'overlay/gv_llm_protocol_compatibility.rb',
  'overlay/gv_local.rb',
  'overlay/gv_meta_signature_guard.rb',
  'overlay/gv_password_recovery.rb',
  'overlay/gv_pilot_mail.rb',
  'overlay/gv_recipient_aliases.rb',
  'overlay/gv_strict_encryption.rb',
  'overlay/gv_whatsapp_config_encryption.rb',
  'overlay/gv_whatsapp_graph.rb',
  'overlay/public/gv/assist.css',
  'overlay/public/gv/assist.js',
  'overlay/public/gv/fonts/Inter-400.woff2',
  'overlay/public/gv/fonts/Inter-500.woff2',
  'overlay/public/gv/fonts/Inter-600.woff2',
  'overlay/public/gv/fonts/LICENSE-Inter.txt',
  'overlay/public/gv/fonts/LICENSE-Poppins.txt',
  'overlay/public/gv/fonts/Poppins-700.woff2',
  'overlay/public/gv/gv-interactions.css',
  'overlay/public/gv/icon-192.png',
  'overlay/public/gv/icon-512.png',
  'overlay/public/gv/icon.svg',
  'overlay/public/gv/logo.svg',
  'overlay/public/gv/main.css',
  'overlay/public/gv/manifest.webmanifest',
  'overlay/public/gv/openapi.json',
  'overlay/public/gv/shell.css',
  'overlay/public/gv/shell.js',
  'overlay/public/gv/theme.css',
  'overlay/vueapp.html.erb',
]) {
  if (!lstatSync(resolve(root, file)).isFile())
    throw Error('Expected a regular build input: ' + file);
  mkdirSync(dirname(resolve(bundle, file)), { recursive: true });
  copyFileSync(resolve(root, file), resolve(bundle, file));
}
mkdirSync(resolve(bundle, 'scripts'));
mkdirSync(resolve(bundle, 'docs'));
for (const file of [
  'customer-installation.md',
  'whatsapp-meta-cookbook.md',
  'whatsapp-api-map.md',
  'whatsapp-sources.json',
])
  copyFileSync(resolve(root, 'docs', file), resolve(bundle, 'docs', file));
const standaloneReadmePath = resolve(root, fromRepository ? 'README.md' : 'standalone/README.md');
let standaloneReadme = readFileSync(standaloneReadmePath, 'utf8');
if (!repository) {
  // Both installer paths omit package.json. Only the source export can run npm scripts.
  standaloneReadme =
    standaloneReadme
      .replace('## Licencias y desarrollo', '## Licencias')
      .split(/\r?\n\r?\n/)
      .filter(
        (paragraph) =>
          !paragraph.startsWith('Ejecutá `npm test` para validar una instalación sintética'),
      )
      .join('\n\n')
      .trimEnd() + '\n';
  if (/`npm (?:ci|test|run package)`/.test(standaloneReadme)) {
    throw Error('Installer manual requires unavailable development scripts');
  }
}
writeFileSync(resolve(bundle, 'README.md'), standaloneReadme);
copyFileSync(
  resolve(root, fromRepository ? 'cover.png' : 'standalone/cover.png'),
  resolve(bundle, 'cover.png'),
);
mkdirSync(resolve(bundle, 'docs/screenshots'), { recursive: true });
for (const [srcRel, dstRel] of [
  [
    fromRepository
      ? 'docs/screenshots/desktop-inbox.png'
      : 'tests/evidence/vanguard-connect-desktop.png',
    'docs/screenshots/desktop-inbox.png',
  ],
  [
    fromRepository
      ? 'docs/screenshots/assistant-desktop.png'
      : 'tests/evidence/vanguard-connect-assistant-desktop.png',
    'docs/screenshots/assistant-desktop.png',
  ],
]) {
  copyFileSync(resolve(root, srcRel), resolve(bundle, dstRel));
}
if (repository) {
  writeFileSync(
    resolve(bundle, 'package.json'),
    JSON.stringify(
      {
        name: 'gv-connect',
        private: true,
        type: 'module',
        scripts: {
          test: 'node --test scripts/standalone.test.mjs',
          package: 'node scripts/package-installer.ts --from-repository',
        },
        devDependencies: { typescript: ts.version },
      },
      null,
      2,
    ) + '\n',
  );
  for (const name of ['package-installer.ts', 'standalone.test.mjs'])
    copyFileSync(resolve(root, 'scripts', name), resolve(bundle, 'scripts', name));
}
copyFileSync(
  resolve(root, fromRepository ? 'docs/CHANGELOG.md' : 'docs/standalone/CHANGELOG.md'),
  resolve(bundle, 'docs/CHANGELOG.md'),
);
for (const file of ['Dockerfile', '.dockerignore', '.gitignore', 'LICENSE.upstream'])
  copyFileSync(resolve(root, file), resolve(bundle, file));
const {
  repository: url,
  tag,
  commit,
  image,
  edition,
  license,
  excludedSource,
} = JSON.parse(readFileSync(resolve(root, 'upstream.lock.json'), 'utf8'));
writeFileSync(
  resolve(bundle, 'upstream.lock.json'),
  JSON.stringify(
    { repository: url, tag, commit, image, edition, license, excludedSource },
    null,
    2,
  ) + '\n',
);
for (const file of [
  'check-whatsapp-encryption.rb',
  'check-recipient-aliases.rb',
  'check-channel-contract.rb',
  'check-service-contracts.rb',
  'check-static-artifacts.rb',
  'check-auth-compatibility.rb',
  'check-cache-compatibility.rb',
  'check-llm-compatibility.rb',
  'migrate-credentials.rb',
  'provision.rb',
  'provision-customer.rb',
  'apply-brand.rb',
  'provision-bridge.rb',
  'check-handoff.rb',
  'check-meta-signature.rb',
  'check-assist.rb',
  'register-bot.rb',
  'provision-qa.rb',
  'check-simulation.rb',
  'check-bootstrap-identity.rb',
])
  copyFileSync(resolve(root, 'scripts', file), resolve(bundle, 'scripts', file));
for (const file of [
  'Caddyfile',
  'compose.yaml',
  '.env.example',
  'general.example.json',
  'real-estate.example.json',
  'ai-provider.example.json',
  'bot-real-estate.example.json',
  'scenario-handoff.example.json',
])
  copyFileSync(resolve(root, 'deploy', file), resolve(bundle, 'deploy', file));
for (const script of [
  'selftest',
  'installer',
  'wsl-keepalive',
  'configure-ai',
  'encryption-identity',
  'instance-ops',
  'backup-crypto',
  'recovery-plan',
]) {
  if (repository)
    copyFileSync(resolve(root, `scripts/${script}.ts`), resolve(bundle, `scripts/${script}.ts`));
  let source = readFileSync(resolve(root, `scripts/${script}.ts`), 'utf8');
  for (const dependency of [
    'installer',
    'wsl-keepalive',
    'encryption-identity',
    'backup-crypto',
    'recovery-plan',
    'instance-ops',
  ])
    source = source.replaceAll(`'./${dependency}.js'`, `'./${dependency}.mjs'`);
  writeFileSync(
    resolve(bundle, `scripts/${script}.mjs`),
    ts.transpileModule(source, {
      compilerOptions: { target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.ES2022 },
    }).outputText,
  );
}
if (fromRepository) {
  copyFileSync(resolve(root, 'INSTALL.md'), resolve(bundle, 'INSTALL.md'));
} else {
  const manual = readFileSync(resolve(root, 'docs/core-release-and-handover.md'), 'utf8');
  const start = manual.indexOf('## Alcance');
  const end = manual.indexOf('## Piloto del stack');
  const test = manual.indexOf('## Autoprueba');
  if (start < 0 || end <= start || test <= end) throw Error('Review installation manual sections');
  const standalone = (
    '# GV Connect — instalación y operación\n\n' +
    manual.slice(start, end) +
    manual.slice(test)
  )
    .replace(
      'Los perfiles de\nbots del Command Center son un sandbox opcional.',
      'Los conectores de bots externos son opcionales.',
    )
    .replace(
      'Los perfiles de bots del Command Center son un sandbox opcional.',
      'Los conectores de bots externos son opcionales.',
    )
    .replace(
      '## Instalación desde el paquete, sin workspace GV',
      '## Instalación independiente desde el paquete',
    );
  writeFileSync(resolve(bundle, 'INSTALL.md'), standalone);
}

const archive = resolve(output, 'gv-connect-installer.tar.gz');
const result = spawnSync('tar', ['czf', archive, '-C', output, 'gv-connect'], {
  windowsHide: true,
  encoding: 'utf8',
});
if (result.status !== 0) throw Error('Installer archive failed');
const sha256 = createHash('sha256').update(readFileSync(archive)).digest('hex');
writeFileSync(
  resolve(output, 'receipt.json'),
  JSON.stringify(
    {
      archive,
      sha256,
      createdAt: new Date().toISOString(),
      bundledRuntime: false,
      includesSecrets: false,
    },
    null,
    2,
  ),
);
console.log(JSON.stringify({ archive, sha256 }));
