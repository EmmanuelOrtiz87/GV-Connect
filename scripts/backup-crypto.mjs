import { createCipheriv, createDecipheriv, randomBytes, randomUUID, createHash } from 'node:crypto';
import { createReadStream, createWriteStream, statSync, openSync, closeSync, readSync, writeSync, appendFileSync, linkSync, unlinkSync, existsSync, mkdirSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { join } from 'node:path';
import { pipeline } from 'node:stream/promises';
const MAGIC = Buffer.from('GVBACK01');
const HEADER = 20, TAG = 16, MAX = 16 * 1024 ** 3;
function validKey(key) { if (key.length !== 32)
    throw Error('A 32-byte recovery key is required'); }
/** Only call on newly created backup directories owned by this tool, never a workspace root. */
export function privateBackupDirectory(directory) {
    mkdirSync(directory, { recursive: true, mode: 0o700 });
    if (process.platform !== 'win32')
        return;
    const system32 = join(process.env.SystemRoot || 'C:\\Windows', 'System32');
    const identity = spawnSync(join(system32, 'whoami.exe'), ['/user', '/fo', 'csv', '/nh'], { windowsHide: true, encoding: 'utf8' });
    const sid = identity.stdout?.match(/S-1-5-\d+(?:-\d+)+/)?.[0];
    if (identity.status !== 0 || !sid)
        throw Error('Cannot resolve Windows backup owner');
    const acl = spawnSync(join(system32, 'icacls.exe'), [directory, '/inheritance:r', '/grant:r', `*${sid}:(OI)(CI)F`, '*S-1-5-18:(OI)(CI)F'], { windowsHide: true, encoding: 'utf8' });
    if (acl.status !== 0) {
        const details = [acl.stderr, acl.stdout].filter(Boolean).join(' ').trim();
        throw Error(`Cannot restrict Windows backup directory permissions (icacls exit ${acl.status ?? 'unknown'}${details ? `: ${details}` : ''})`);
    }
}
export async function fileSha256(file) { const hash = createHash('sha256'); for await (const bytes of createReadStream(file))
    hash.update(bytes); return hash.digest('hex'); }
export async function encryptBackup(source, destination, key) {
    validKey(key);
    const size = statSync(source).size;
    if (size === 0 || size > MAX)
        throw Error('Backup payload must be between 1 byte and 16 GiB');
    const header = Buffer.concat([MAGIC, randomBytes(12)]);
    const cipher = createCipheriv('aes-256-gcm', key, header.subarray(8));
    cipher.setAAD(header);
    const fd = openSync(destination, 'wx', 0o600);
    try {
        writeSync(fd, header);
        await pipeline(createReadStream(source), cipher, createWriteStream(destination, { fd, autoClose: true }));
        appendFileSync(destination, cipher.getAuthTag());
    }
    catch (error) {
        try {
            closeSync(fd);
        }
        catch { }
        if (existsSync(destination))
            unlinkSync(destination);
        throw error;
    }
}
export async function decryptBackup(source, destination, key) {
    validKey(key);
    if (existsSync(destination))
        throw Error('Recovery destination already exists');
    const size = statSync(source).size;
    if (size <= HEADER + TAG || size > MAX + HEADER + TAG)
        throw Error('Invalid backup size');
    const fd = openSync(source, 'r'), header = Buffer.alloc(HEADER), tag = Buffer.alloc(TAG);
    try {
        readSync(fd, header, 0, HEADER, 0);
        readSync(fd, tag, 0, TAG, size - TAG);
    }
    finally {
        closeSync(fd);
    }
    if (!header.subarray(0, 8).equals(MAGIC))
        throw Error('Unknown backup format');
    const decipher = createDecipheriv('aes-256-gcm', key, header.subarray(8));
    decipher.setAAD(header);
    decipher.setAuthTag(tag);
    const quarantine = `${destination}.unauth-${randomUUID()}`;
    try {
        await pipeline(createReadStream(source, { start: HEADER, end: size - TAG - 1 }), decipher, createWriteStream(quarantine, { flags: 'wx', mode: 0o600 }));
        // Publication occurs only after GCM authentication. Hard link refuses an existing destination.
        linkSync(quarantine, destination);
    }
    finally {
        if (existsSync(quarantine))
            unlinkSync(quarantine);
    }
}
