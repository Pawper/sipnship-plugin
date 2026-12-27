'use strict';
require('./own-temp');
const test = require('node:test');
const assert = require('node:assert');
const crypto = require('crypto');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { hashFiles, fingerprint, buildManifest, verifyManifest, compareToManifest } = require('../plugin-manifest');

const keys = () => crypto.generateKeyPairSync('ed25519', {
  publicKeyEncoding: { type: 'spki', format: 'pem' }, privateKeyEncoding: { type: 'pkcs8', format: 'pem' },
});
function copy() {
  const dir = fs.mkdtempSync(path.join(process.env.TMPDIR || os.tmpdir(), 'pm-'));
  fs.mkdirSync(path.join(dir, 'hooks'));
  fs.mkdirSync(path.join(dir, 'console', 'test'), { recursive: true });
  fs.writeFileSync(path.join(dir, 'hooks', 'a.sh'), 'echo water the herbs\n');
  fs.writeFileSync(path.join(dir, 'README.md'), 'Rooftop garden helper\n');
  fs.writeFileSync(path.join(dir, 'console', 'test', 'own.test.js'), 'not shipped\n');
  return dir;
}

test('the manifest lists shipped files only, and the fingerprint follows them', () => {
  const dir = copy();
  const files = hashFiles(dir);
  assert.deepEqual(Object.keys(files), ['README.md', 'hooks/a.sh']);
  const first = fingerprint(files);
  fs.writeFileSync(path.join(dir, 'hooks', 'a.sh'), 'echo water the ferns\n');
  assert.notEqual(fingerprint(hashFiles(dir)), first);
});

test('a signed manifest verifies, and any change to it does not', () => {
  const { publicKey, privateKey } = keys();
  const m = buildManifest(copy(), '1.2.3', privateKey);
  assert.equal(verifyManifest(m, publicKey), true);
  assert.equal(verifyManifest({ ...m, version: '1.2.4' }, publicKey), false);
  assert.equal(verifyManifest({ ...m, files: { ...m.files, 'hooks/a.sh': '0'.repeat(64) } }, publicKey), false);
  assert.equal(verifyManifest(m, keys().publicKey), false);
  assert.equal(verifyManifest(null, publicKey), false);
});

test('a folder is compared with the manifest: same, changed, missing, extra', () => {
  const { privateKey } = keys();
  const dir = copy();
  const m = buildManifest(dir, '1.2.3', privateKey);
  assert.equal(compareToManifest(dir, m).same, true);
  fs.writeFileSync(path.join(dir, 'hooks', 'a.sh'), 'changed\n');
  fs.writeFileSync(path.join(dir, 'hooks', 'b.sh'), 'new\n');
  fs.unlinkSync(path.join(dir, 'README.md'));
  const r = compareToManifest(dir, m);
  assert.deepEqual([r.same, r.changed, r.missing, r.extra], [false, ['hooks/a.sh'], ['README.md'], ['hooks/b.sh']]);
});
