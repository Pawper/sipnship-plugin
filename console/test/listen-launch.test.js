'use strict';
// The sign-in task's own launcher, kept outside every release folder (#3459), on Maya's rooftop-garden app.
const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const path = require('path');
const { spawnSync } = require('child_process');
const launcher = require('../listen-launch');

const scratch = path.resolve(__dirname, '..', '..', '..', '.scratch');
const home = () => { fs.mkdirSync(scratch, { recursive: true }); return fs.mkdtempSync(path.join(scratch, 'sns-launch-')); };

// A fake release folder: a version-named directory with a manifest and a cli.js, the same shape listen-update.js's
// own tests use. `runnable` writes a marker (its version and argv) to $LAUNCH_MARKER when run with `listen`, so a
// test can tell which release actually started without a real listener.
function release(root, v, { runnable } = {}) {
  const d = path.join(root, v);
  fs.mkdirSync(path.join(d, '.claude-plugin'), { recursive: true });
  fs.mkdirSync(path.join(d, 'console'), { recursive: true });
  fs.writeFileSync(path.join(d, '.claude-plugin', 'plugin.json'), JSON.stringify({ name: 'sipnship', version: v }));
  const body = runnable
    ? `if (process.argv[2] === 'listen') require('fs').writeFileSync(process.env.LAUNCH_MARKER, JSON.stringify({ version: ${JSON.stringify(v)}, argv: process.argv }));\n`
    : '';
  fs.writeFileSync(path.join(d, 'console', 'cli.js'), body);
  return d;
}

const waitFor = (file, ms = 4000) => new Promise((resolve, reject) => {
  const start = Date.now();
  const t = setInterval(() => {
    if (fs.existsSync(file)) { clearInterval(t); resolve(); }
    else if (Date.now() - start > ms) { clearInterval(t); reject(new Error(`${file} was never written`)); }
  }, 25);
});

test('the newest fully-installed release wins; an older or half-unpacked one never does', () => {
  const root = home();
  release(root, '0.43.98');
  release(root, '0.43.99');
  const newest = release(root, '0.43.121');
  fs.mkdirSync(path.join(root, '0.43.130', 'console'), { recursive: true }); // half unpacked: no manifest
  assert.deepStrictEqual(launcher.newestInstalled(path.join(root, '0.43.98')), { version: '0.43.121', dir: newest });
  assert.strictEqual(launcher.taskRelease(path.join(root, '0.43.98')), '0.43.121');
});

// #3434/#3459: a missing (or half-unpacked) newest release never leaves the builder with no listener at all.
test('a missing or half-unpacked release folder beside it falls back to the one that is still there', () => {
  const root = home();
  const only = release(root, '0.43.98');
  fs.mkdirSync(path.join(root, '0.43.130', 'console'), { recursive: true }); // half unpacked, never valid
  assert.deepStrictEqual(launcher.newestInstalled(only), { version: '0.43.98', dir: only });
});

test('nothing at all installed beside it, and it is not a release itself: no release to start', () => {
  const root = home();
  assert.strictEqual(launcher.newestInstalled(path.join(root, 'not-a-release')), undefined);
});

test('the launcher it writes is self-contained: it never requires any release\'s own code', () => {
  const root = home();
  const dir = release(root, '0.43.98');
  const env = { SIPNSHIP_HOME: home() };
  const file = launcher.writeLauncher({ env, dir });
  assert.strictEqual(file, path.join(env.SIPNSHIP_HOME, 'listen-launch.js'));
  const src = fs.readFileSync(file, 'utf8');
  assert.ok(!/require\([^)]*console[^)]*\)/.test(src), 'never requires a release\'s own copy of this or any file');
  assert.match(src, /newest\(path\.dirname\(fallback\)\)/);
});

test('the launcher actually starts the newest release\'s listener when it runs, even after the release that wrote it is gone', async () => {
  const root = home();
  const old = release(root, '0.43.98', { runnable: true });
  release(root, '0.43.121', { runnable: true });
  const env = { SIPNSHIP_HOME: home() };
  const file = launcher.writeLauncher({ env, dir: old });
  // The release that wrote the launcher is removed; the launcher's own scan must still find the newer one beside it.
  fs.rmSync(old, { recursive: true, force: true });
  const marker = path.join(root, 'started.json');
  spawnSync(process.execPath, [file], { env: { ...process.env, LAUNCH_MARKER: marker }, encoding: 'utf8', timeout: 10000 });
  await waitFor(marker);
  const started = JSON.parse(fs.readFileSync(marker, 'utf8'));
  assert.strictEqual(started.version, '0.43.121');
});
