import { randomBytes, createHash } from 'node:crypto';
import { mkdirSync, readFileSync, writeFileSync, existsSync, rmdirSync, rmSync, unlinkSync, renameSync, } from 'node:fs';
import { resolve, dirname } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { spawnSync } from 'node:child_process';
import { privateBackupDirectory } from './backup-crypto.mjs';
import { encryptionIdentity } from './encryption-identity.mjs';
import { launchWslKeepalive } from './wsl-keepalive.mjs';
export const RELEASE = '4.21.0-ce-gv10';
export function validateInstallation(value) {
    const p = value;
    if (!p || !/^vc-[a-z0-9][a-z0-9-]{1,45}$/.test(p.id))
        throw Error('Invalid instance id (vc-…)');
    for (const field of [p.company, p.adminEmail, p.url])
        if (typeof field !== 'string' || !field.trim() || /[\r\n\x00#$"'\\]/.test(field))
            throw Error('Invalid configuration text');
    if (p.company.length > 100 || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(p.adminEmail))
        throw Error('Invalid company/email');
    if (!Number.isInteger(p.port) || p.port < 1024 || p.port > 65535)
        throw Error('Invalid port');
    const url = new URL(p.url);
    if (url.username || url.password || url.search || url.hash || url.pathname !== '/')
        throw Error('Use an origin URL');
    const local = ['localhost', '127.0.0.1'].includes(url.hostname);
    if (url.protocol !== 'https:' &&
        !(local && url.protocol === 'http:' && Number(url.port) === p.port))
        throw Error('HTTPS required; local URL must match port');
    if (!['general', 'real-estate', 'food-service'].includes(p.template))
        throw Error('Unknown template');
    if (!['es', 'en', 'pt_BR'].includes(p.locale))
        throw Error('Unknown locale');
    return p;
}
const linuxPath = (path) => path.replaceAll('\\', '/').replace(/^([A-Za-z]):/, (_, d) => `/mnt/${d.toLowerCase()}`);
export function initializeInstance(root, input) {
    const p = validateInstallation(input);
    const template = readFileSync(resolve(root, 'deploy/compose.yaml'), 'utf8');
    const directory = resolve(root, '.runtime/instances', p.id);
    if (existsSync(directory))
        throw Error('Instance already exists; configuration was not overwritten');
    mkdirSync(resolve(root, '.runtime/instances'), { recursive: true, mode: 0o700 });
    privateBackupDirectory(directory);
    const secret = () => randomBytes(48).toString('hex');
    const env = {
        VC_INSTANCE: p.id,
        VC_RELEASE: RELEASE,
        VC_HTTP_PORT: p.port,
        VC_COMPANY: p.company,
        VC_TEMPLATE: p.template,
        VC_ADMIN_EMAIL: p.adminEmail,
        VC_ADMIN_PASSWORD: `Gv!${secret()}`,
        FRONTEND_URL: p.url,
        FORCE_SSL: p.url.startsWith('https:'),
        SECRET_KEY_BASE: secret(),
        POSTGRES_PASSWORD: secret(),
        ...encryptionIdentity({}),
        GV_WHATSAPP_SECRET_MODE: 'strict',
        GV_ENCRYPTION_STRICT: 'true',
        GV_META_GRAPH_VERSION: 'v24.0',
        POSTGRES_HOST: 'postgres',
        POSTGRES_DB: 'chatwoot',
        POSTGRES_DATABASE: 'chatwoot',
        POSTGRES_USERNAME: 'chatwoot',
        POSTGRES_USER: 'chatwoot',
        REDIS_URL: 'redis://redis:6379',
        RAILS_LOG_TO_STDOUT: true,
        RAILS_MAX_THREADS: 3,
        SIDEKIQ_CONCURRENCY: 3,
        ACTIVE_STORAGE_SERVICE: 'local',
        DEFAULT_LOCALE: p.locale,
        ENABLE_ACCOUNT_SIGNUP: false,
        DISABLE_TELEMETRY: true,
        ENABLE_PUSH_RELAY_SERVER: false,
    };
    writeFileSync(resolve(directory, '.env'), Object.entries(env)
        .map(([k, v]) => `${k}=${v}`)
        .join('\n') + '\n', { flag: 'wx', mode: 0o600 });
    writeFileSync(resolve(directory, 'installation.json'), JSON.stringify({
        ...p,
        release: RELEASE,
        createdAt: new Date().toISOString(),
        ai: 'disabled',
        channel: 'unconfigured',
    }, null, 2), { flag: 'wx', mode: 0o600 });
    const context = process.platform === 'win32' ? linuxPath(root) : root;
    writeFileSync(resolve(directory, 'compose.yaml'), template.replace('context: ..', `context: ${JSON.stringify(context)}`), { flag: 'wx' });
    return directory;
}
export function dockerMetadata(args) {
    const childEnv = { ...process.env };
    delete childEnv.DOCKER_HOST;
    delete childEnv.DOCKER_CONTEXT;
    const words = ['--context', 'default', ...args];
    const r = spawnSync(process.platform === 'win32' ? 'wsl.exe' : 'docker', process.platform === 'win32'
        ? [
            '-d',
            'Ubuntu',
            '--exec',
            'env',
            '-u',
            'DOCKER_HOST',
            '-u',
            'DOCKER_CONTEXT',
            'docker',
            ...words,
        ]
        : words, { windowsHide: true, encoding: 'utf8', env: childEnv, maxBuffer: 4 * 1024 * 1024 });
    if (r.status !== 0)
        throw Error('Cannot inspect Docker installation ownership');
    return r.stdout;
}
export function assertInstanceOwnership(directory, id) {
    // Compose build images inherit project/service labels. Only runtime containers carry config-hash.
    const ids = dockerMetadata(['ps', '-aq', '--filter', 'label=com.docker.compose.project=' + id,
        '--filter', 'label=com.docker.compose.config-hash'])
        .trim()
        .split(/\s+/)
        .filter(Boolean);
    for (const container of ids) {
        const owner = dockerMetadata([
            'inspect',
            container,
            '--format',
            '{{index .Config.Labels "com.docker.compose.project.working_dir"}}',
        ]).trim();
        if (owner !== (process.platform === 'win32' ? linuxPath(directory) : directory))
            throw Error('Docker project belongs to another installation directory');
    }
    if (!ids.length &&
        !existsSync(resolve(directory, 'image-lock.json')) &&
        dockerMetadata([
            'volume',
            'ls',
            '-q',
            '--filter',
            'label=com.docker.compose.project=' + id,
        ]).trim())
        throw Error('Unmanaged volumes exist for this instance id; choose a new id or recover explicitly');
}
export function retainInstanceRuntime(directory, id) {
    const marker = resolve(directory, 'wsl-keepalive.active');
    if (process.platform === 'win32') {
        writeFileSync(marker, id);
        const linuxLock = `/tmp/gv-connect-${createHash('sha256').update(directory).digest('hex').slice(0, 16)}.lock`;
        launchWslKeepalive(linuxLock, 'gv-connect-keepalive', marker);
    }
}
export function operate(root, id, action) {
    if (!['install', 'start', 'stop', 'doctor'].includes(action))
        throw Error('Unknown action');
    if (!/^vc-[a-z0-9][a-z0-9-]{1,45}$/.test(id))
        throw Error('Invalid instance id');
    const directory = resolve(root, '.runtime/instances', id);
    const p = validateInstallation(JSON.parse(readFileSync(resolve(directory, 'installation.json'), 'utf8')));
    if (p.id !== id)
        throw Error('Instance identity mismatch');
    const receipt = JSON.parse(readFileSync(resolve(directory, 'installation.json'), 'utf8'));
    if (receipt.release !== RELEASE)
        throw Error('Release changed: checkpoint and an explicit upgrade plan required');
    const variables = Object.fromEntries(readFileSync(resolve(directory, '.env'), 'utf8')
        .split(/\r?\n/)
        .filter((line) => /^[A-Z][A-Z0-9_]*=/.test(line))
        .map((line) => [line.slice(0, line.indexOf('=')), line.slice(line.indexOf('=') + 1)]));
    if (variables.VC_INSTANCE !== id ||
        variables.VC_RELEASE !== RELEASE ||
        variables.VC_HTTP_PORT !== String(p.port) ||
        variables.FRONTEND_URL !== p.url)
        throw Error('Private configuration identity differs from installation profile');
    if (['install', 'start'].includes(action)) {
        if (variables.VC_RECOVERY_PAUSED === 'true')
            throw Error('Recovered workers are paused; use instance-ops activate after acceptance');
        if (variables.GV_WHATSAPP_SECRET_MODE !== 'strict')
            throw Error('New customer installations require strict WhatsApp credential policy');
        for (const key of [
            'SECRET_KEY_BASE',
            'POSTGRES_PASSWORD',
            'VC_ADMIN_PASSWORD',
            'ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY',
            'ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY',
            'ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT',
        ])
            if (!variables[key] || variables[key].length < 24 || /REPLACE|CHANGE_ME/.test(variables[key]))
                throw Error(`Missing generated secret: ${key}`);
    }
    if (action === 'install' && receipt.recoveredFrom)
        throw Error('Use activate/start for a recovered installation; never bootstrap it again');
    assertInstanceOwnership(directory, id);
    const lock = resolve(directory, 'installer.lock');
    mkdirSync(lock); // no stale-lock removal: inspect interrupted execution before retrying
    const marker = resolve(directory, 'wsl-keepalive.active');
    const startsRuntime = ['install', 'start'].includes(action);
    const hadKeeper = existsSync(marker);
    const run = (args) => {
        const base = [
            'docker',
            '--context',
            'default',
            'compose',
            '--project-directory',
            process.platform === 'win32' ? linuxPath(directory) : directory,
            '--project-name',
            id,
            '-f',
            process.platform === 'win32'
                ? linuxPath(resolve(directory, 'compose.yaml'))
                : resolve(directory, 'compose.yaml'),
            ...args,
        ];
        const childEnv = { ...process.env };
        const blocked = [
            ...Object.keys(variables),
            'COMPOSE_FILE',
            'COMPOSE_PROJECT_NAME',
            'COMPOSE_PROFILES',
            'COMPOSE_ENV_FILES',
            'DOCKER_HOST',
            'DOCKER_CONTEXT',
        ];
        for (const key of blocked)
            delete childEnv[key];
        // Shell variables must not silently redirect another customer's project/ports/secrets.
        const unset = blocked.flatMap((key) => ['-u', key]);
        const result = spawnSync(process.platform === 'win32' ? 'wsl.exe' : base.shift(), process.platform === 'win32' ? ['-d', 'Ubuntu', '--exec', 'env', ...unset, ...base] : base, { windowsHide: true, stdio: 'inherit', env: childEnv });
        if (result.error || result.status !== 0)
            throw Error(`Installation step failed: ${args[0]}`);
        writeFileSync(resolve(directory, 'last-step.json'), JSON.stringify({ action, step: args[0], at: new Date().toISOString(), release: RELEASE }));
    };
    try {
        if (startsRuntime)
            retainInstanceRuntime(directory, id);
        run(['config', '--quiet']);
        if (action === 'install') {
            const lockFile = resolve(directory, 'image-lock.json');
            let imageLock;
            if (existsSync(lockFile)) {
                imageLock = JSON.parse(readFileSync(lockFile, 'utf8'));
                if (imageLock.release !== RELEASE ||
                    dockerMetadata([
                        'image',
                        'inspect',
                        imageLock.reference,
                        '--format',
                        '{{.Id}}',
                    ]).trim() !== imageLock.imageId)
                    throw Error('Retained installation image changed or is unavailable');
            }
            else {
                const existing = dockerMetadata([
                    'ps',
                    '-aq',
                    '--filter',
                    'label=com.docker.compose.project=' + id,
                    '--filter',
                    'label=com.docker.compose.service=rails',
                    '--filter',
                    'label=com.docker.compose.oneoff=False',
                ]).trim();
                if (!existing)
                    run(['build', 'rails']);
                const imageId = existing
                    ? dockerMetadata(['inspect', existing, '--format', '{{.Image}}']).trim()
                    : dockerMetadata([
                        'image',
                        'inspect',
                        'gv/vanguard-connect:' + RELEASE,
                        '--format',
                        '{{.Id}}',
                    ]).trim();
                if (!/^sha256:[a-f0-9]{64}$/.test(imageId))
                    throw Error('Invalid installation image identity');
                const reference = 'gv/vanguard-connect:instance-' +
                    createHash('sha256').update(directory).digest('hex').slice(0, 12) +
                    '-' +
                    imageId.slice(7, 19);
                dockerMetadata(['image', 'tag', imageId, reference]);
                imageLock = { imageId, reference, release: RELEASE };
                writeFileSync(lockFile, JSON.stringify(imageLock, null, 2), { flag: 'wx' });
            }
            const composeFile = resolve(directory, 'compose.yaml');
            const compose = readFileSync(composeFile, 'utf8');
            const templateImage = 'gv/vanguard-connect:' + '$' + '{VC_RELEASE:?Set VC_RELEASE}';
            if (!compose.includes(imageLock.reference) && !compose.includes(templateImage))
                throw Error('Unexpected instance image configuration');
            writeFileSync(composeFile + '.next', compose.replace(templateImage, imageLock.reference), {
                flag: 'wx',
            });
            renameSync(composeFile + '.next', composeFile);
            run(['up', '-d', '--wait', 'postgres', 'redis']);
            run(['run', '--rm', 'rails', 'bundle', 'exec', 'rails', 'db:chatwoot_prepare']);
            run([
                'run',
                '--rm',
                'rails',
                'bundle',
                'exec',
                'rails',
                'runner',
                '/app/gv/provision-customer.rb',
            ]);
            run(['up', '-d', '--wait', '--no-build', '--pull', 'never']);
        }
        else if (action === 'start')
            run(['up', '-d', '--wait', '--no-build', '--pull', 'never']);
        else if (action === 'stop') {
            run(['stop']);
            if (existsSync(marker))
                unlinkSync(marker);
        }
        else if (action === 'doctor') {
            const source = import.meta.url.endsWith('.ts');
            const script = resolve(root, 'scripts/instance-ops.' + (source ? 'ts' : 'mjs'));
            const r = spawnSync(process.execPath, [...(source ? ['--import', 'tsx'] : []), script, 'doctor', id], { windowsHide: true, stdio: 'inherit' });
            if (r.status !== 0)
                throw Error('Instance doctor failed');
        }
        else
            throw Error('Action must be install/start/stop/doctor');
    }
    catch (error) {
        if (startsRuntime && !hadKeeper)
            rmSync(marker, { force: true });
        throw error;
    }
    finally {
        rmdirSync(lock);
    }
}
if (process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href) {
    const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
    const [action, argument] = process.argv.slice(2);
    if (action === 'init' && argument) {
        const directory = initializeInstance(root, JSON.parse(readFileSync(resolve(argument), 'utf8')));
        console.log(`Configuration created: ${directory}. Credentials remain in its private .env.`);
    }
    else if (argument && ['install', 'start', 'stop', 'doctor'].includes(action))
        operate(root, argument, action);
    else
        throw Error('Usage: installer init <profile.json> | install/start/stop/doctor <vc-instance>');
}
