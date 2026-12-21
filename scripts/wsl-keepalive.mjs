import { spawn } from 'node:child_process';
export function launchWslKeepalive(lock, owner, marker) {
    const linuxMarker = marker
        .replaceAll('\\', '/')
        .replace(/^([A-Za-z]):/, (_, drive) => `/mnt/${drive.toLowerCase()}`);
    // Detach Node. Keep it alive while the non-detached WSL client runs without a console.
    const keeper = `
    const { spawnSync } = require('node:child_process');
    const result = spawnSync('wsl.exe', process.argv.slice(1), { windowsHide: true });
    process.exitCode = result.status ?? 1;
  `;
    const child = spawn(process.execPath, [
        '--input-type=commonjs',
        '-e',
        keeper,
        '--',
        '-d',
        'Ubuntu',
        '--exec',
        'flock',
        '-n',
        lock,
        'sh',
        '-c',
        'while [ -f "$1" ]; do sleep 2; done',
        owner,
        linuxMarker,
    ], { windowsHide: true, detached: true, stdio: 'ignore' });
    child.once('error', (error) => console.error('Cannot launch the WSL keepalive:', error.message));
    if (!child.pid)
        throw Error('Cannot launch the WSL keepalive');
    child.unref();
    return child.pid;
}
