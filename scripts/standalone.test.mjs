import test from 'node:test';
import assert from 'node:assert/strict';
import { copyFileSync, mkdirSync, mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { resolve } from 'node:path';

test('creates an isolated instance and rejects a second initialization', async (t) => {
  const { initializeInstance } = await import('./installer.mjs');
  const root = mkdtempSync(resolve(tmpdir(), 'gv-connect-check-'));
  t.after(() => rmSync(root, { recursive: true, force: true }));
  mkdirSync(resolve(root, 'deploy'));
  copyFileSync('deploy/compose.yaml', resolve(root, 'deploy/compose.yaml'));
  const profile = JSON.parse(readFileSync('deploy/general.example.json', 'utf8'));
  const dir = initializeInstance(root, profile);
  const secret = () => readFileSync(resolve(dir, '.env'), 'utf8');
  const original = secret();
  assert.ok(/^SECRET_KEY_BASE=.+/m.test(original));
  assert.throws(() => initializeInstance(root, profile), /already exists/);
  assert.ok(secret() === original);
});

test('ships the GV Connect identity, manuals and licensing notices', () => {
  const manifest = JSON.parse(readFileSync('overlay/public/gv/manifest.webmanifest', 'utf8'));
  assert.equal(manifest.name, 'GV Connect');
  assert.equal(manifest.id, '/gv/vanguard-connect');
  for (const name of [
    'README.md',
    'INSTALL.md',
    'docs/customer-installation.md',
    'docs/CHANGELOG.md',
  ]) {
    const body = readFileSync(name, 'utf8');
    assert.match(body, /GV Connect/);
    assert.doesNotMatch(body, /apps\/vanguard-connect|tests\/evidence/);
  }
  assert.ok(readFileSync('LICENSE.upstream', 'utf8').length > 0);
  const readme = readFileSync('README.md', 'utf8');
  for (const [, file] of readme.matchAll(/\]\((?!#|https?:)([^)]+)\)/g)) {
    assert.ok(readFileSync(file).length > 0, file);
  }
  assert.match(readme, /`npm run package`/);
});
