'use strict';
require('./own-temp');
const test = require('node:test');
const assert = require('node:assert');
const crypto = require('crypto');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { buildManifest } = require('../plugin-manifest');
const selfCheck = require('../plugin-self-check');
const listen = require('../listen');
const http = require('http');
const tokens = require('../tokens');

const keys = () => crypto.generateKeyPairSync('ed25519', {
  publicKeyEncoding: { type: 'spki', format: 'pem' }, privateKeyEncoding: { type: 'pkcs8', format: 'pem' },
});
const tmp = () => fs.mkdtempSync(path.join(process.env.TMPDIR || os.tmpdir(), 'psc-'));
function copy() {
  const dir = tmp();
  fs.mkdirSync(path.join(dir, 'hooks'));
  fs.writeFileSync(path.join(dir, 'hooks', 'a.sh'), 'echo water the herbs\n');
  fs.writeFileSync(path.join(dir, 'README.md'), 'Rooftop garden helper\n');
  return dir;
}
const sink = () => { const o = { text: '', write: (s) => { o.text += s; } }; return o; };

test('a copy that matches its signed manifest is ok', () => {
  const { publicKey, privateKey } = keys();
  const root = copy();
  const text = JSON.stringify(buildManifest(root, '1.2.3', privateKey));
  assert.deepEqual(selfCheck.check({ root, manifestText: text, publicKeyPem: publicKey }), { state: 'ok' });
});

test('an edited, missing or extra file is changed, with one plain line', () => {
  const { publicKey, privateKey } = keys();
  const root = copy();
  const text = JSON.stringify(buildManifest(root, '1.2.3', privateKey));
  fs.writeFileSync(path.join(root, 'hooks', 'a.sh'), 'echo water the ferns\n');
  const r = selfCheck.check({ root, manifestText: text, publicKeyPem: publicKey });
  assert.equal(r.state, 'changed');
  assert.equal(r.line, selfCheck.REFUSAL);
  assert.doesNotMatch(r.line, /\n/);
});

test('a manifest signed by another key, or not JSON, is changed', () => {
  const { privateKey } = keys();
  const root = copy();
  const text = JSON.stringify(buildManifest(root, '1.2.3', privateKey));
  assert.equal(selfCheck.check({ root, manifestText: text, publicKeyPem: keys().publicKey }).state, 'changed');
  assert.equal(selfCheck.check({ root, manifestText: 'nope', publicKeyPem: keys().publicKey }).state, 'changed');
});

test('with no key or no manifest nothing is known and nothing is refused', () => {
  const root = copy();
  assert.equal(selfCheck.check({ root, manifestText: '{}', publicKeyPem: '' }).state, 'unchecked');
  assert.equal(selfCheck.check({ root, manifestText: undefined, publicKeyPem: keys().publicKey }).state, 'unchecked');
  assert.equal(selfCheck.run({ env: { SIPNSHIP_HOME: tmp() } }).state, 'unchecked');
});

test('run reads the manifest kept for this release', () => {
  const { publicKey, privateKey } = keys();
  const root = copy();
  fs.mkdirSync(path.join(root, '.claude-plugin'));
  const env = { SIPNSHIP_HOME: tmp() };
  fs.mkdirSync(path.join(env.SIPNSHIP_HOME, 'plugin-manifest'), { recursive: true });
  fs.writeFileSync(path.join(root, '.claude-plugin', 'plugin.json'), JSON.stringify({ version: '1.2.3' }));
  fs.writeFileSync(path.join(env.SIPNSHIP_HOME, 'plugin-manifest', '1.2.3.json'), JSON.stringify(buildManifest(root, '1.2.3', privateKey)));
  assert.equal(selfCheck.run({ env, root, publicKeyPem: publicKey }).state, 'ok');
  fs.writeFileSync(path.join(root, 'README.md'), 'changed\n');
  assert.equal(selfCheck.run({ env, root, publicKeyPem: publicKey }).state, 'changed');
});

test('the listener says one line and does not start on a changed copy', async () => {
  const env = { SIPNSHIP_HOME: tmp() };
  listen.writeState({ on: true, roots: {} }, env);
  const out = sink();
  const code = await listen.listen({ env, out, once: true, io: { selfCheck: () => ({ state: 'changed', line: selfCheck.REFUSAL }) } });
  assert.equal(code, 1);
  assert.equal(out.text, `${selfCheck.REFUSAL}\n`);
});

// A stand-in for the service's open-requests read, saying when an exemption ends (or nothing).
async function startChanged(exemptionUntil) {
  const server = http.createServer((req, res) => {
    if (exemptionUntil) res.setHeader('x-sipnship-exemption-until', exemptionUntil);
    res.end('');
  });
  await new Promise((r) => server.unref().listen(0, '127.0.0.1', r));
  const env = { SIPNSHIP_HOME: tmp(), SIPNSHIP_URL: `http://127.0.0.1:${server.address().port}` };
  listen.writeState({ on: true, roots: { 4242: tmp() } }, env);
  tokens.write({ version: 1, repos: { 4242: { fullName: 'maya/rooftop-garden', token: 'garden-token', machine: 'maya-desktop' } } }, env);
  const out = sink();
  const io = { selfCheck: () => ({ state: 'changed', line: selfCheck.REFUSAL }), facts: () => ({}), noUpdate: true };
  try { return { code: await listen.listen({ env, out, once: true, io }), lines: out.text.split('\n') }; } finally { server.close(); }
}

test('a changed copy under a standing exemption starts and says so on its first line', async () => {
  const until = new Date(Date.now() + 3600000).toISOString();
  const r = await startChanged(until);
  assert.equal(r.code, 0);
  assert.equal(r.lines[0], selfCheck.underExemption(until));
});

test('a changed copy with no exemption, or one that has ended, does not start', async () => {
  for (const until of [undefined, new Date(Date.now() - 1000).toISOString()]) {
    const r = await startChanged(until);
    assert.equal(r.code, 1);
    assert.equal(r.lines[0], selfCheck.REFUSAL);
  }
});
