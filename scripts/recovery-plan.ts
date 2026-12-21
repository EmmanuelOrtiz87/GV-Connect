import { randomBytes } from 'node:crypto';
export function labSubnetOption(args: string[], flag: '--lab-subnet' | '--rollback-subnet'): string | undefined {
  const count = args.filter(value => value === flag).length;
  if (!count) return undefined;
  const value = args[args.indexOf(flag) + 1];
  if (count !== 1 || !value || !/^10\.(?:\d{1,3})\.(?:\d{1,3})\.(?:\d{1,3})\/28$/.test(value))
    throw Error('Choose one explicit private 10.x.x.x/28 subnet');
  const parts = value.split('/')[0].split('.');
  if (parts.some(part => Number(part) > 255 || String(Number(part)) !== part) || Number(parts[3]) % 16 !== 0)
    throw Error('Invalid lab subnet boundary');
  return value;
}
export function latestNativeCheckpoint(names: string[]): string {
  const latest = names.filter(name => /^\d{4}-\d{2}-\d{2}T[\d-]+Z$/.test(name)).sort().at(-1);
  if (!latest) throw Error('No native checkpoint available; select an imported backup explicitly');
  return latest;
}
export function recoveryCompose(id: string, port: number, image: string) {
  if (!/^vc-recovery-[a-f0-9]{8}$/.test(id) || !Number.isInteger(port) || port < 1024 || port > 65535 || port === 4200 || !/^sha256:[a-f0-9]{64}$/.test(image)) throw Error('Invalid isolated recovery identity');
  return {
    name: id,
    services: {
      postgres: { image: 'sha256:7b822b0aac60967beb1ea5e576b8602c94c300a157d187f385ae3e0da199b90a', env_file: '.env', volumes: ['postgres:/var/lib/postgresql/data'], restart: 'no' },
      redis: { image: 'sha256:858f009f9709ce576febc734aa78b8f6d624b82571f9ddb6bda4377c833b3499', command: ['redis-server', '--appendonly', 'no', '--save', '', '--dbfilename', 'dump.rdb'], volumes: ['redis:/data'], restart: 'no' },
      rails: { image, env_file: '.env', environment: { RAILS_ENV: 'production', NODE_ENV: 'production', INSTALLATION_ENV: 'docker', CW_EDITION: 'ce' }, volumes: ['storage:/app/storage'], entrypoint: 'docker/entrypoints/rails.sh', command: ['bundle', 'exec', 'rails', 's', '-p', '3000', '-b', '0.0.0.0'], restart: 'no' },
    },
    networks: { default: { internal: true } },
    volumes: { postgres: {}, redis: {}, storage: {} },
  };
}
export function recoverySecrets(source: Record<string, string>, port: number): Record<string, string> {
  const strict = source.GV_ENCRYPTION_STRICT ?? 'false';
  if (!['true', 'false'].includes(strict)) throw Error('Unsupported global encryption policy');
  const mode = source.GV_WHATSAPP_SECRET_MODE ?? 'legacy-read';
  if (!['legacy-read', 'strict'].includes(mode)) throw Error('Unsupported WhatsApp credential policy');
  const preserved: Record<string, string> = { GV_WHATSAPP_SECRET_MODE: mode, GV_ENCRYPTION_STRICT: strict };
  const encryption = ['ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY', 'ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY', 'ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT'];
  const configured = encryption.filter(key => !!source[key]);
  if (configured.length !== 0 && configured.length !== encryption.length) throw Error('Partial checkpoint encryption identity');
  for (const key of ['SECRET_KEY_BASE', ...configured]) {
    const value = source[key];
    if (!value || value.length < 24 || /[\r\n\x00$]/.test(value)) throw Error('Checkpoint encryption identity missing or unsupported');
    preserved[key] = value;
  }
  return { ...preserved, POSTGRES_HOST: 'postgres', POSTGRES_USER: 'chatwoot', POSTGRES_USERNAME: 'chatwoot', POSTGRES_DB: 'chatwoot', POSTGRES_DATABASE: 'chatwoot', POSTGRES_PASSWORD: randomBytes(48).toString('hex'), REDIS_URL: 'redis://redis:6379', FRONTEND_URL: `http://127.0.0.1:${port}`, ACTIVE_STORAGE_SERVICE: 'local', FORCE_SSL: 'false', ENABLE_ACCOUNT_SIGNUP: 'false', DISABLE_TELEMETRY: 'true', ENABLE_PUSH_RELAY_SERVER: 'false', RAILS_LOG_TO_STDOUT: 'true', RAILS_MAX_THREADS: '2', DEFAULT_LOCALE: 'es' };
}
export function validateArchiveEntries(names: string[], modes: string[]) {
  if (!names.length || names.some(name => !name || /^[\/\\]|^[A-Za-z]:|[\\\x00-\x1f]/.test(name) || name.split('/').includes('..'))) throw Error('Unsafe archive path');
  if (modes.some(mode => !/^[d-]/.test(mode))) throw Error('Only regular files and directories allowed in storage archive');
}
