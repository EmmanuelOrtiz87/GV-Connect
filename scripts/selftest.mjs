import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { writeFileSync, readFileSync } from 'node:fs';
import { resolve, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { randomBytes } from 'node:crypto';
import { createServer } from 'node:net';
import { initializeInstance, operate } from './installer.mjs';
import { doctorInstance } from './instance-ops.mjs';
import { labSubnetOption } from './recovery-plan.mjs';
const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const id = 'vc-selftest-' + randomBytes(4).toString('hex');
const port = await new Promise((done, reject) => {
    const server = createServer();
    server.once('error', reject);
    server.listen(0, '127.0.0.1', () => {
        const port = server.address().port;
        server.close(() => done(port));
    });
});
const profile = {
    id,
    company: 'GV Connect — synthetic acceptance',
    adminEmail: 'acceptance@example.invalid',
    url: `http://127.0.0.1:${port}`,
    port,
    template: 'general',
    locale: 'es',
};
const directory = initializeInstance(root, profile);
const subnet = labSubnetOption(process.argv, '--lab-subnet');
if (subnet) {
    const file = resolve(directory, 'compose.yaml');
    const source = readFileSync(file, 'utf8');
    assert.ok(!/^networks:/m.test(source), 'Inspect existing selftest network configuration');
    writeFileSync(file, source + `\nnetworks:\n  default:\n    ipam:\n      config:\n        - subnet: ${subnet}\n`);
}
const linux = (p) => p.replaceAll('\\', '/').replace(/^([A-Za-z]):/, (_, d) => `/mnt/${d.toLowerCase()}`);
const host = (p) => (process.platform === 'win32' ? linux(p) : p);
function docker(args) {
    const blocked = [
        'COMPOSE_FILE',
        'COMPOSE_PROJECT_NAME',
        'COMPOSE_PROFILES',
        'COMPOSE_ENV_FILES',
        'DOCKER_HOST',
        'DOCKER_CONTEXT',
        ...readFileSync(resolve(directory, '.env'), 'utf8')
            .split(/\r?\n/)
            .filter((line) => /^[A-Z][A-Z0-9_]*=/.test(line))
            .map((line) => line.slice(0, line.indexOf('='))),
    ];
    const childEnv = { ...process.env };
    for (const key of blocked)
        delete childEnv[key];
    const words = ['--context', 'default', ...args];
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
        : words, { windowsHide: true, encoding: 'utf8', env: childEnv, maxBuffer: 32 * 1024 * 1024 });
    if (r.status !== 0) {
        writeFileSync(resolve(directory, 'selftest.private.log'), r.stdout + r.stderr, { mode: 0o600 });
        throw Error('Self-test step failed; inspect private instance diagnostics');
    }
    return r.stdout;
}
const command = (args) => docker([
    'compose',
    '--project-directory',
    host(directory),
    '--project-name',
    id,
    '-f',
    host(resolve(directory, 'compose.yaml')),
    ...args,
]);
try {
    operate(root, id, 'install');
    const health = await doctorInstance(root, id);
    command(['stop', 'sidekiq']);
    const rails = command(['ps', '-q', 'rails']).trim();
    const result = {
        instance: id,
        health,
        synthetic: true,
        botsRequired: false,
        providers: 'local fixtures only',
    };
    for (const [script, prefix, key] of [
        ['check-whatsapp-encryption.rb', 'GV_WHATSAPP_ENCRYPTION_REPORT=', 'credentialProtection'],
        ['check-channel-contract.rb', 'GV_CHANNEL_CONTRACT=', 'whatsapp'],
        ['check-service-contracts.rb', 'GV_SERVICE_CONTRACT=', 'mailAndAi'],
        ['check-llm-compatibility.rb', 'GV_LLM_COMPATIBILITY=', 'llmCompatibility'],
        ['check-auth-compatibility.rb', 'GV_AUTH_COMPATIBILITY=', 'authentication'],
        ['check-cache-compatibility.rb', 'GV_CACHE_COMPATIBILITY=', 'cacheExpiry'],
    ]) {
        docker(['cp', host(resolve(root, 'scripts', script)), `${rails}:/tmp/${script}`]);
        const output = command([
            'exec',
            '-T',
            'rails',
            'bundle',
            'exec',
            'rails',
            'runner',
            `/tmp/${script}`,
        ]);
        const line = output.split(/\r?\n/).find((line) => line.startsWith(prefix));
        assert.ok(line, `Missing ${key} report`);
        result[key] = JSON.parse(line.slice(prefix.length));
    }
    const signature = command([
        'exec',
        '-T',
        'rails',
        'bundle',
        'exec',
        'rails',
        'runner',
        '/app/gv/check-meta-signature.rb',
    ]);
    assert.ok(signature.includes('PASS:'));
    result.signatureNegativeCases = true;
    writeFileSync(resolve(directory, 'selftest-report.json'), JSON.stringify(result, null, 2) + '\n');
    console.log(JSON.stringify({
        report: resolve(directory, 'selftest-report.json'),
        passed: true,
        instance: id,
    }));
}
finally {
    operate(root, id, 'stop');
}
