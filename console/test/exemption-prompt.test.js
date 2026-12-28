'use strict';
require('./own-temp');
// The machine's half of allowing a changed copy behind Windows' prompt (spec 012). No administrator prompt and no
// window is ever raised here: the elevated run and the window are stand-ins, and the helper itself is run without
// administrator rights in a folder of its own.
const test = require('node:test');
const assert = require('node:assert');
const crypto = require('crypto');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawnSync } = require('child_process');
const prompt = require('../exemption-prompt');

const tmp = () => fs.mkdtempSync(path.join(os.tmpdir(), 'exemption-'));
const PRINT = 'b'.repeat(64);
const NONCE = 'n'.repeat(43);
const encode = (v) => Buffer.from(JSON.stringify(v)).toString('base64');
const header = (over = {}) => Buffer.from(JSON.stringify({ machine: "Maya's desktop", fingerprint: PRINT, until: '2026-12-28T14:00:00.000Z', nonce: NONCE, ...over })).toString('base64url');

function withKeyFile() {
  const env = { ProgramData: tmp(), SIPNSHIP_URL: 'http://localhost:1' };
  const dir = path.join(env.ProgramData, 'sipnship-machine-key');
  fs.mkdirSync(dir);
  fs.writeFileSync(path.join(dir, 'machine-key.pub'), 'PUBLIC');
  return { env, dir };
}

test('an ask with any part of the wrong shape is not heard', () => {
  assert.ok(prompt.readAsk(header()));
  for (const bad of [{ fingerprint: 'x' }, { nonce: 'short' }, { until: 'soon' }, { machine: 'a\nb' }, { machine: '' }]) assert.equal(prompt.readAsk(header(bad)), undefined);
  assert.equal(prompt.readAsk('not json'), undefined);
});

test('an administrator run makes the key first only while there is none, on Windows', () => {
  const calls = [];
  const elevated = (file, args) => { calls.push({ file, args }); return 0; };
  const env = { ProgramData: tmp() };
  prompt.withKey(elevated, { env, platform: 'win32' })('add-runner.ps1', ['-Count', '2'], 1000);
  assert.equal(calls[0].file, prompt.SCRIPT);
  assert.deepEqual(calls[0].args.slice(0, 2), ['-Action', 'wrap']);
  assert.deepEqual(JSON.parse(Buffer.from(calls[0].args[3], 'base64').toString()), { file: 'add-runner.ps1', args: ['-Count', '2'] });
  prompt.withKey(elevated, { env: withKeyFile().env, platform: 'win32' })('add-runner.ps1', [], 1000);
  prompt.withKey(elevated, { env, platform: 'linux' })('add-runner.ps1', [], 1000);
  assert.deepEqual(calls.slice(1).map((c) => c.file), ['add-runner.ps1', 'add-runner.ps1']);
});

test('the ask raises the window, then the prompt, and sends what the helper signed', async (t) => {
  const { env, dir } = withKeyFile();
  const posts = [];
  t.mock.method(global, 'fetch', async (url, init) => { posts.push({ url, body: JSON.parse(init.body) }); return { status: 200, text: async () => '' }; });
  const said = [];
  const order = [];
  const io = {
    env,
    say: (s) => said.push(s),
    current: () => PRINT,
    askWindow: (w) => { order.push('window'); assert.match(w.sentence, /If you did not ask, say No/); return true; },
    elevated: (file, args) => { order.push(args[1]); assert.equal(file, prompt.SCRIPT); fs.writeFileSync(path.join(dir, 'signature.txt'), 'SIGNED'); return 0; },
  };
  const entry = { repoId: 7, token: 't' };
  assert.equal(await prompt.heard(entry, { ask: header() }, io), 'allowed');
  assert.deepEqual(order, ['window', 'sign']);
  assert.deepEqual(posts.map((p) => [p.url.replace(/^.*\/machine\//, ''), p.body]), [['exemption-key', { publicKey: 'PUBLIC' }], ['exemption', { nonce: NONCE, signature: 'SIGNED' }]]);
  // The same ask is not asked twice.
  assert.equal(await prompt.heard(entry, { ask: header() }, io), 'already');
  assert.equal(order.length, 2);
});

test('a No, a refused prompt and files changed since the ask send no answer', async (t) => {
  const { env } = withKeyFile();
  const posts = [];
  t.mock.method(global, 'fetch', async (url) => { posts.push(url); return { status: 200, text: async () => '' }; });
  let raised = 0;
  const base = { env, say: () => {}, current: () => PRINT, askWindow: () => true, elevated: () => { raised += 1; return 87; } };
  const entry = { repoId: 8, token: 't' };
  assert.equal(await prompt.heard(entry, { ask: header({ nonce: 'a'.repeat(43) }) }, { ...base, askWindow: () => false }), 'no');
  assert.equal(await prompt.heard(entry, { ask: header({ nonce: 'c'.repeat(43) }) }, { ...base, current: () => 'd'.repeat(64) }), 'changed-since');
  assert.equal(raised, 0);
  assert.equal(await prompt.heard(entry, { ask: header({ nonce: 'e'.repeat(43) }) }, base), 'not-signed');
  assert.ok(posts.every((u) => u.endsWith('/exemption-key')));
});

test('a machine with no key, or not Windows, does not wait to be allowed', async () => {
  const none = { env: { ProgramData: tmp() }, say: () => {}, stillOn: () => true, platform: 'win32' };
  assert.equal(await prompt.waitForAllow(none), undefined);
  assert.equal(await prompt.waitForAllow({ ...none, env: withKeyFile().env, platform: 'linux' }), undefined);
});

test('the helper signs the sentence the service checks, with the key it made', { skip: process.platform !== 'win32' }, () => {
  const dir = path.join(tmp(), 'key');
  const run = (...args) => spawnSync('powershell', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', prompt.SCRIPT, ...args, '-Folder', dir], { encoding: 'utf8', timeout: 120000 });
  assert.equal(run('-Action', 'make').status, 0);
  const spki = fs.readFileSync(path.join(dir, 'machine-key.pub'), 'utf8');
  const until = new Date(Date.now() + 3600000).toISOString();
  const ask = { machine: "Maya's desktop", fingerprint: PRINT, until, nonce: NONCE };
  assert.equal(run('-Action', 'sign', '-Payload', encode(ask)).status, 0);
  const signature = Buffer.from(fs.readFileSync(path.join(dir, 'signature.txt'), 'utf8'), 'base64url');
  const key = crypto.createPublicKey({ key: Buffer.from(spki, 'base64url'), format: 'der', type: 'spki' });
  const text = `sipnship-exemption\n${ask.machine}\n${PRINT}\n${until}\n${NONCE}`;
  assert.ok(crypto.verify('sha256', Buffer.from(text), { key, dsaEncoding: 'ieee-p1363' }, signature));
  // A second make keeps the same key; a time past seven days is not signed.
  assert.equal(run('-Action', 'make').status, 0);
  assert.equal(fs.readFileSync(path.join(dir, 'machine-key.pub'), 'utf8'), spki);
  assert.equal(run('-Action', 'sign', '-Payload', encode({ ...ask, until: new Date(Date.now() + 30 * 86400000).toISOString() })).status, 1);
});

test('the wrap makes the key, runs the job with its own arguments and passes its exit code on', { skip: process.platform !== 'win32' }, () => {
  const root = tmp();
  const job = path.join(root, 'a job.ps1');
  const out = path.join(root, 'out.txt');
  fs.writeFileSync(job, 'param([string]$Name, [string]$Out)\nSet-Content -LiteralPath $Out -Value $Name\nexit 3\n');
  const dir = path.join(root, 'key');
  const r = spawnSync('powershell', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', prompt.SCRIPT, '-Action', 'wrap', '-Payload', encode({ file: job, args: ['-Name', 'garden two', '-Out', out] }), '-Folder', dir], { encoding: 'utf8', timeout: 120000 });
  assert.equal(r.status, 3);
  assert.equal(fs.readFileSync(out, 'utf8').trim(), 'garden two');
  assert.ok(fs.existsSync(path.join(dir, 'machine-key.pub')));
});
