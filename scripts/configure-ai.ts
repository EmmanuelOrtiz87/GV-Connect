import { readFileSync, copyFileSync, writeFileSync, renameSync, mkdirSync, rmdirSync } from 'node:fs';
import { resolve, dirname } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
interface AiProfile { baseUrl: string; model: string; accountIds: number[]; enabled: boolean; apiKeyEnv?: string; allowHttp?: boolean }
export function renderAiSettings(original: string, profile: AiProfile, environment: NodeJS.ProcessEnv): string {
  const url = new URL(profile.baseUrl);
  if (url.username || url.password || url.search || url.hash || /[\r\n#$'"\\]/.test(profile.baseUrl)) throw Error('Invalid model URL');
  if (!(url.protocol === 'https:' || (profile.allowHttp === true && url.protocol === 'http:'))) throw Error('HTTPS required; private HTTP needs allowHttp explicitly');
  if (!/^[\w./:@-]{1,200}$/.test(profile.model)) throw Error('Invalid model name');
  if (typeof profile.enabled !== 'boolean' || !Array.isArray(profile.accountIds) || !profile.accountIds.length || !profile.accountIds.every(x => Number.isSafeInteger(x) && x > 0)) throw Error('Account allowlist required');
  if (profile.apiKeyEnv && !/^[A-Z][A-Z0-9_]*$/.test(profile.apiKeyEnv)) throw Error('Invalid secret reference');
  const secret = profile.apiKeyEnv ? environment[profile.apiKeyEnv] : '';
  if (profile.apiKeyEnv && !secret) throw Error('Missing provider secret in environment');
  if (/[\r\n#$'"\\]/.test(secret || '')) throw Error('Unsupported secret encoding');
  const values = { GV_AI_ENABLED: profile.enabled, GV_AI_ACCOUNT_IDS: profile.accountIds.join(','), GV_AI_BASE_URL: profile.baseUrl.replace(/\/+$/, ''), GV_AI_MODEL: profile.model, GV_AI_API_KEY: secret || '', GV_AI_ALLOW_HTTP: profile.allowHttp === true };
  return original.split(/\r?\n/).filter(line => !/^GV_AI_[A-Z_]+=/.test(line)).join('\n').trimEnd() + '\n' + Object.entries(values).map(([k, v]) => `${k}=${v}`).join('\n') + '\n';
}
if (process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href) {
  const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
  const [file, instance] = process.argv.slice(2);
  if (!file || (instance && !/^vc-[a-z0-9][a-z0-9-]{1,45}$/.test(instance))) throw Error('Usage: configure-ai <profile.json> [vc-instance]');
  const directory = instance ? resolve(root, '.runtime/instances', instance) : root;
  const target = resolve(directory, '.env');
  const profile = JSON.parse(readFileSync(resolve(file), 'utf8'));
  const lock = resolve(directory, instance ? 'installer.lock' : '.runtime/checkpoint.lock');
  mkdirSync(lock);
  try {
    const rendered = renderAiSettings(readFileSync(target, 'utf8'), profile, process.env);
    const backup = `${target}.before-ai-${Date.now()}`;
    copyFileSync(target, backup);
    writeFileSync(`${target}.ai-next`, rendered, { mode: 0o600, flag: 'wx' });
    renameSync(`${target}.ai-next`, target);
    console.log('AI configuration saved with private backup. Recreate Rails/Sidekiq to apply it. No provider request or message was sent.');
  } finally { rmdirSync(lock); }
}
