import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { readFileSync, writeFileSync, copyFileSync, mkdirSync, existsSync, readdirSync, openSync, closeSync, rmdirSync, } from 'node:fs';
import { resolve, dirname, basename } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { randomUUID, randomBytes } from 'node:crypto';
import { initializeInstance, retainInstanceRuntime, assertInstanceOwnership, validateInstallation, RELEASE, } from './installer.mjs';
import { privateBackupDirectory, fileSha256, encryptBackup, decryptBackup, } from './backup-crypto.mjs';
import { validateArchiveEntries } from './recovery-plan.mjs';
export const instanceId = (id) => {
    if (!/^vc-[a-z0-9][a-z0-9-]{1,45}$/.test(id))
        throw Error('Invalid instance id');
    return id;
};
const linux = (p) => p.replaceAll('\\', '/').replace(/^([A-Za-z]):/, (_, d) => `/mnt/${d.toLowerCase()}`);
const host = (p) => (process.platform === 'win32' ? linux(p) : p);
function docker(args, output) {
    const blocked = [
        'COMPOSE_FILE',
        'COMPOSE_PROJECT_NAME',
        'COMPOSE_PROFILES',
        'COMPOSE_ENV_FILES',
        'DOCKER_HOST',
        'DOCKER_CONTEXT',
    ];
    const project = args.indexOf('--project-directory');
    if (project >= 0) {
        let dir = args[project + 1];
        if (process.platform === 'win32')
            dir = dir.replace(/^\/mnt\/([a-z])\//, (_, drive) => drive.toUpperCase() + ':/');
        const envFile = resolve(dir, '.env');
        if (existsSync(envFile))
            blocked.push(...Object.keys(envRead(readFileSync(envFile, 'utf8'))));
    }
    const childEnv = { ...process.env };
    for (const key of blocked)
        delete childEnv[key];
    const words = ['--context', 'default', ...args];
    const fd = output ? openSync(output, 'wx', 0o600) : undefined;
    try {
        const r = spawnSync(process.platform === 'win32' ? 'wsl.exe' : 'docker', process.platform === 'win32'
            ? [
                '-d',
                'Ubuntu',
                '--exec',
                'env',
                ...blocked.flatMap((key) => ['-u', key]),
                'docker',
                ...words,
            ]
            : words, {
            windowsHide: true,
            encoding: 'utf8',
            env: childEnv,
            stdio: ['ignore', fd ?? 'pipe', 'pipe'],
            maxBuffer: 32 * 1024 * 1024,
        });
        if (r.status !== 0)
            throw Error('Docker operation failed; check instance state without printing secrets');
        return r.stdout ?? '';
    }
    finally {
        if (fd !== undefined)
            closeSync(fd);
    }
}
const command = (dir, id, args, output) => docker([
    'compose',
    '--project-directory',
    host(dir),
    '--project-name',
    instanceId(id),
    '-f',
    host(resolve(dir, 'compose.yaml')),
    ...args,
], output);
const envRead = (text) => Object.fromEntries(text
    .split(/\r?\n/)
    .filter((x) => /^[A-Z][A-Z0-9_]*=/.test(x))
    .map((x) => [x.slice(0, x.indexOf('=')), x.slice(x.indexOf('=') + 1)]));
function reserve(dir) {
    const lock = resolve(dir, 'installer.lock');
    mkdirSync(lock);
    return () => rmdirSync(lock);
}
export async function checkpointInstance(root, id, images = true) {
    instanceId(id);
    const directory = resolve(root, '.runtime/instances', id);
    const profile = validateInstallation(JSON.parse(readFileSync(resolve(directory, 'installation.json'), 'utf8')));
    assert.equal(profile.id, id);
    const release = JSON.parse(readFileSync(resolve(directory, 'installation.json'), 'utf8')).release;
    assert.equal(release, RELEASE, 'Use the installer for this release');
    assertInstanceOwnership(directory, id);
    const unlock = reserve(directory);
    let writers = [];
    const backup = resolve(directory, 'backups', new Date().toISOString().replaceAll(/[:.]/g, '-'));
    privateBackupDirectory(backup);
    try {
        writers = command(directory, id, ['ps', '--services', '--status', 'running'])
            .trim()
            .split(/\s+/)
            .filter((x) => ['rails', 'sidekiq'].includes(x));
        if (writers.length)
            command(directory, id, ['stop', ...writers]);
        const container = (name) => {
            const c = command(directory, id, ['ps', '-aq', name]).trim();
            if (!c)
                throw Error('Create all containers before backup');
            return c;
        };
        const rails = container('rails'), redis = container('redis');
        const imageIds = [rails, container('postgres'), redis].map((c) => docker(['inspect', c, '--format', '{{.Image}}']).trim());
        for (const image of imageIds)
            assert.match(image, /^sha256:[a-f0-9]{64}$/);
        command(directory, id, ['exec', '-T', 'postgres', 'pg_dump', '-U', 'chatwoot', '--no-owner', '--no-acl', 'chatwoot'], resolve(backup, 'database.sql'));
        command(directory, id, ['exec', '-T', 'redis', 'redis-cli', 'SAVE']);
        command(directory, id, [
            'run',
            '--rm',
            '--pull',
            'never',
            '--no-deps',
            '--entrypoint',
            'sh',
            'rails',
            '-c',
            'tar czf /app/storage/gv-instance-backup.tar.gz --exclude=gv-instance-backup.tar.gz --exclude=gv-checkpoint.tar.gz --exclude=gv-upgrade-rollback.tar.gz -C /app/storage .',
        ]);
        docker([
            'cp',
            `${rails}:/app/storage/gv-instance-backup.tar.gz`,
            host(resolve(backup, 'storage.tar.gz')),
        ]);
        docker(['cp', `${redis}:/data/dump.rdb`, host(resolve(backup, 'redis.rdb'))]);
        for (const name of ['.env', 'installation.json', 'compose.yaml'])
            copyFileSync(resolve(directory, name), resolve(backup, name));
        if (images)
            docker([
                'image',
                'save',
                '--output',
                host(resolve(backup, 'runtime-images.tar')),
                ...imageIds,
            ]);
        const hashes = {};
        for (const name of readdirSync(backup))
            hashes[name] = await fileSha256(resolve(backup, name));
        writeFileSync(resolve(backup, 'manifest.json'), JSON.stringify({
            createdAt: new Date().toISOString(),
            instance: id,
            release,
            imageIds,
            hashes,
            imageArchiveIncluded: images,
            consistentWritersStopped: true,
        }, null, 2) + '\n', { mode: 0o600 });
        return { backup, images, files: Object.keys(hashes).length };
    }
    finally {
        try {
            if (writers.length)
                command(directory, id, ['start', ...writers]);
        }
        finally {
            unlock();
        }
    }
}
export async function restoreInstance(root, backup, input) {
    const profile = validateInstallation(input);
    const manifest = JSON.parse(readFileSync(resolve(backup, 'manifest.json'), 'utf8'));
    assert.equal(manifest.release, RELEASE, 'Use the matching installer release');
    assert.ok(Array.isArray(manifest.imageIds) &&
        manifest.imageIds.length === 3 &&
        manifest.imageIds.every((image) => typeof image === 'string' && /^sha256:[a-f0-9]{64}$/.test(image)), 'Invalid backup image identity');
    for (const required of [
        '.env',
        'installation.json',
        'compose.yaml',
        'database.sql',
        'storage.tar.gz',
        'redis.rdb',
    ])
        assert.ok(manifest.hashes[required], 'Incomplete backup');
    for (const [name, hash] of Object.entries(manifest.hashes)) {
        assert.equal(basename(name), name, 'Invalid manifest path');
        assert.equal(await fileSha256(resolve(backup, name)), hash, 'Backup hash mismatch');
    }
    const tar = (args) => {
        const r = spawnSync('tar', args, {
            windowsHide: true,
            encoding: 'utf8',
            maxBuffer: 16 * 1024 * 1024,
        });
        if (r.status !== 0)
            throw Error('Invalid storage archive');
        return r.stdout.trim().split(/\r?\n/);
    };
    validateArchiveEntries(tar(['-tzf', resolve(backup, 'storage.tar.gz')]), tar(['-tvzf', resolve(backup, 'storage.tar.gz')]));
    assert.equal(docker(['ps', '-aq', '--filter', `label=com.docker.compose.project=${profile.id}`]).trim(), '', 'Target Docker project already exists');
    assert.equal(docker([
        'volume',
        'ls',
        '-q',
        '--filter',
        `label=com.docker.compose.project=${profile.id}`,
    ]).trim(), '', 'Target volumes already exist');
    const originalProfile = JSON.parse(readFileSync(resolve(backup, 'installation.json'), 'utf8'));
    assert.equal(originalProfile.company, profile.company, 'Restoration must preserve customer identity');
    const directory = initializeInstance(root, profile);
    privateBackupDirectory(directory);
    const unlock = reserve(directory);
    try {
        if (manifest.imageArchiveIncluded)
            docker(['image', 'load', '--input', host(resolve(backup, 'runtime-images.tar'))]);
        const variables = envRead(readFileSync(resolve(backup, '.env'), 'utf8'));
        variables.VC_INSTANCE = profile.id;
        variables.VC_HTTP_PORT = String(profile.port);
        variables.FRONTEND_URL = profile.url;
        variables.FORCE_SSL = String(profile.url.startsWith('https:'));
        variables.VC_RECOVERY_PAUSED = 'true';
        variables.GV_AI_ENABLED = 'false';
        writeFileSync(resolve(directory, '.env'), Object.entries(variables)
            .map(([k, v]) => `${k}=${v}`)
            .join('\n') + '\n', { mode: 0o600 });
        const old = JSON.parse(readFileSync(resolve(backup, 'installation.json'), 'utf8'));
        assert.equal(old.company, profile.company, 'Restoration must preserve customer identity');
        writeFileSync(resolve(directory, 'installation.json'), JSON.stringify({
            ...old,
            ...profile,
            release: RELEASE,
            recoveredFrom: manifest.instance,
            recoveryPaused: true,
        }, null, 2));
        const pin = 'gv/vanguard-connect:restore-' + String(manifest.imageIds[0]).slice(7, 23);
        docker(['image', 'tag', manifest.imageIds[0], pin]);
        writeFileSync(resolve(directory, 'image-lock.json'), JSON.stringify({ release: RELEASE, imageId: manifest.imageIds[0], reference: pin }, null, 2));
        let compose = readFileSync(resolve(directory, 'compose.yaml'), 'utf8');
        compose = compose.replace('gv/vanguard-connect:${VC_RELEASE:?Set VC_RELEASE}', pin);
        writeFileSync(resolve(directory, 'compose.yaml'), compose);
        retainInstanceRuntime(directory, profile.id);
        command(directory, profile.id, ['up', '-d', '--wait', '--pull', 'never', 'postgres']);
        command(directory, profile.id, ['create', '--pull', 'never', 'redis', 'rails', 'sidekiq']);
        docker([
            'cp',
            host(resolve(backup, 'database.sql')),
            command(directory, profile.id, ['ps', '-aq', 'postgres']).trim() + ':/tmp/gv-restore.sql',
        ]);
        command(directory, profile.id, [
            'exec',
            '-T',
            'postgres',
            'psql',
            '-v',
            'ON_ERROR_STOP=1',
            '-U',
            'chatwoot',
            '-d',
            'chatwoot',
            '-f',
            '/tmp/gv-restore.sql',
        ]);
        const rails = command(directory, profile.id, ['ps', '-aq', 'rails']).trim(), redis = command(directory, profile.id, ['ps', '-aq', 'redis']).trim();
        docker([
            'cp',
            host(resolve(backup, 'storage.tar.gz')),
            rails + ':/app/storage/gv-restore.tar.gz',
        ]);
        command(directory, profile.id, [
            'run',
            '--rm',
            '--no-deps',
            '--entrypoint',
            'sh',
            'rails',
            '-c',
            'tar xzf /app/storage/gv-restore.tar.gz -C /app/storage',
        ]);
        docker(['cp', host(resolve(backup, 'redis.rdb')), redis + ':/data/dump.rdb']);
        command(directory, profile.id, ['up', '-d', '--wait', '--pull', 'never', 'redis', 'rails']);
        const result = {
            instance: profile.id,
            restored: true,
            source: manifest.instance,
            imageId: manifest.imageIds[0],
            workersPaused: true,
            aiDisabled: true,
        };
        writeFileSync(resolve(directory, 'recovery-receipt.json'), JSON.stringify(result, null, 2));
        return result;
    }
    finally {
        unlock();
    }
}
export async function sealInstanceBackup(root, backup) {
    const id = randomUUID();
    const directory = resolve(root, '.runtime/sealed-backups', id);
    privateBackupDirectory(directory);
    const tar = resolve(directory, 'payload.tar');
    const r = spawnSync('tar', ['cf', tar, '-C', backup, '.'], {
        windowsHide: true,
        encoding: 'utf8',
    });
    if (r.status !== 0)
        throw Error('Cannot package backup');
    const key = randomBytes(32), keyDirectory = resolve(root, '.runtime/recovery-keys');
    privateBackupDirectory(keyDirectory);
    const keyFile = resolve(keyDirectory, id + '.key');
    writeFileSync(keyFile, key, { flag: 'wx', mode: 0o600 });
    const artifact = resolve(directory, id + '.gvbackup');
    await encryptBackup(tar, artifact, key);
    const result = {
        artifact,
        keyFile,
        sha256: await fileSha256(artifact),
        plaintextStagingRetained: true,
    };
    writeFileSync(resolve(directory, 'receipt.json'), JSON.stringify(result, null, 2));
    return result;
}
export async function doctorInstance(root, id) {
    instanceId(id);
    const dir = resolve(root, '.runtime/instances', id);
    const profile = validateInstallation(JSON.parse(readFileSync(resolve(dir, 'installation.json'), 'utf8')));
    assert.equal(profile.id, id);
    assertInstanceOwnership(dir, id);
    const env = envRead(readFileSync(resolve(dir, '.env'), 'utf8'));
    assert.equal(env.VC_INSTANCE, id);
    assert.equal(env.FRONTEND_URL, profile.url);
    const running = command(dir, id, ['ps', '--services', '--status', 'running']).trim().split(/\s+/);
    const required = env.VC_RECOVERY_PAUSED === 'true'
        ? ['rails', 'postgres', 'redis']
        : ['rails', 'sidekiq', 'postgres', 'redis'];
    assert.ok(required.every((service) => running.includes(service)), 'Required instance service is stopped');
    assert.equal(command(dir, id, [
        'exec',
        '-T',
        'postgres',
        'psql',
        '-U',
        'chatwoot',
        '-d',
        'chatwoot',
        '-At',
        '-c',
        'SELECT 1',
    ]).trim(), '1');
    assert.equal(command(dir, id, ['exec', '-T', 'redis', 'redis-cli', 'PING']).trim(), 'PONG');
    const response = await fetch(new URL('/app/login', profile.url), {
        signal: AbortSignal.timeout(15000),
        redirect: 'manual',
    });
    assert.ok(response.status < 400, 'Application login is unhealthy');
    return {
        instance: id,
        healthy: true,
        services: running,
        workersPaused: env.VC_RECOVERY_PAUSED === 'true',
        encryptionStrict: env.GV_ENCRYPTION_STRICT === 'true',
    };
}
export async function activateRecovery(root, id) {
    const state = await doctorInstance(root, id);
    assert.equal(state.workersPaused, true, 'Instance is not a paused recovery');
    const dir = resolve(root, '.runtime/instances', instanceId(id)), unlock = reserve(dir);
    try {
        const env = envRead(readFileSync(resolve(dir, '.env'), 'utf8'));
        delete env.VC_RECOVERY_PAUSED;
        writeFileSync(resolve(dir, '.env'), Object.entries(env)
            .map(([k, v]) => k + '=' + v)
            .join('\n') + '\n', { mode: 0o600 });
        command(dir, id, ['up', '-d', '--wait', '--pull', 'never']);
        const profile = JSON.parse(readFileSync(resolve(dir, 'installation.json'), 'utf8'));
        profile.recoveryPaused = false;
        writeFileSync(resolve(dir, 'installation.json'), JSON.stringify(profile, null, 2));
        return { instance: id, activated: true, aiStillDisabled: env.GV_AI_ENABLED !== 'true' };
    }
    finally {
        unlock();
    }
}
export async function openInstanceBackup(root, artifact, keyFile) {
    const directory = resolve(root, '.runtime/imported-backups', randomUUID());
    privateBackupDirectory(directory);
    const tar = resolve(directory, 'authenticated.tar');
    await decryptBackup(artifact, tar, readFileSync(keyFile));
    const listing = (flag) => {
        const r = spawnSync('tar', [flag, tar], {
            windowsHide: true,
            encoding: 'utf8',
            maxBuffer: 16 * 1024 * 1024,
        });
        if (r.status !== 0)
            throw Error('Invalid authenticated archive');
        return r.stdout.trim().split(/\r?\n/);
    };
    validateArchiveEntries(listing('-tf'), listing('-tvf'));
    const backup = resolve(directory, 'backup');
    mkdirSync(backup);
    const r = spawnSync('tar', ['xf', tar, '-C', backup], { windowsHide: true, encoding: 'utf8' });
    if (r.status !== 0)
        throw Error('Authenticated extraction failed');
    const manifest = JSON.parse(readFileSync(resolve(backup, 'manifest.json'), 'utf8'));
    for (const [name, hash] of Object.entries(manifest.hashes)) {
        assert.equal(basename(name), name);
        assert.equal(await fileSha256(resolve(backup, name)), hash);
    }
    return { backup, authenticated: true, hashesVerified: Object.keys(manifest.hashes).length };
}
export async function exportSealedBackup(artifact, destination) {
    assert.ok(artifact.endsWith('.gvbackup'), 'Only encrypted backup artifacts can be exported');
    const receipt = JSON.parse(readFileSync(resolve(dirname(artifact), 'receipt.json'), 'utf8'));
    const hash = await fileSha256(artifact);
    assert.equal(hash, receipt.sha256, 'Encrypted artifact changed');
    mkdirSync(destination, { recursive: true });
    const target = resolve(destination, basename(artifact));
    if (existsSync(target))
        assert.equal(await fileSha256(target), hash, 'Refuse to replace another backup');
    else
        copyFileSync(artifact, target);
    const copyReceipt = {
        artifact: target,
        sha256: hash,
        copiedAt: new Date().toISOString(),
        keyIncluded: false,
    };
    writeFileSync(target + '.receipt.json', JSON.stringify(copyReceipt, null, 2));
    return copyReceipt;
}
if (process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href) {
    const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
    const [action, arg, profile] = process.argv.slice(2);
    if (action === 'export' && arg && profile)
        console.log(JSON.stringify(await exportSealedBackup(resolve(arg), resolve(profile))));
    else if (action === 'open' && arg && profile)
        console.log(JSON.stringify(await openInstanceBackup(root, resolve(arg), resolve(profile))));
    else if (action === 'doctor' && arg)
        console.log(JSON.stringify(await doctorInstance(root, arg)));
    else if (action === 'activate' && arg)
        console.log(JSON.stringify(await activateRecovery(root, arg)));
    else if (action === 'backup' && arg)
        console.log(JSON.stringify(await checkpointInstance(root, arg, !process.argv.includes('--data-only'))));
    else if (action === 'restore' && arg && profile)
        console.log(JSON.stringify(await restoreInstance(root, resolve(arg), JSON.parse(readFileSync(resolve(profile), 'utf8')))));
    else if (action === 'seal' && arg)
        console.log(JSON.stringify(await sealInstanceBackup(root, resolve(arg))));
    else
        throw Error('Usage: instance-ops export <artifact> <mounted-directory> | open <artifact> <key-file> | doctor <id> | activate <recovered-id> | backup <id> [--data-only] | restore <backup> <new-profile.json> | seal <backup>');
}
