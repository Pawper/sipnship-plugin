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
