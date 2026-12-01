'use strict';
// The signed manifest of one plugin release: every shipped file with its
// SHA-256, one fingerprint for the whole, and a signature over that
// fingerprint. The release workflow builds and signs it; the service and the
// `sipnship` command verify it with the public half of the key.
const crypto = require('crypto');
const fs = require('fs');
const path = require('path');

// What the plugin ships (package.json "files"), minus the plugin's own tests.
const SHIPPED = ['.mcp.json', 'console', 'hooks', 'skills', 'scripts', 'workflows', 'templates',
  'assets/icon.png', 'README.md', 'PRIVACY.md', 'TERMS.md', 'LICENSE', 'package.json', '.claude-plugin'];
const SKIP = (rel) => rel.startsWith('console/test/') || rel.endsWith('.log') || rel.split('/').includes('node_modules');

const sha = (buf) => crypto.createHash('sha256').update(buf).digest('hex');

function walk(root, rel, out) {
  const full = path.join(root, rel);
  let st;
  try { st = fs.statSync(full); } catch { return; }
  if (st.isDirectory()) {
    for (const name of fs.readdirSync(full).sort()) walk(root, `${rel}/${name}`, out);
  } else if (st.isFile() && !SKIP(rel)) out.push(rel);
}

// The files as they sit under `root`, as { "path/with/slashes": sha256 }, sorted.
function hashFiles(root) {
  const list = [];
  for (const item of SHIPPED) walk(root, item, list);
  const files = {};
  for (const rel of list.sort()) files[rel] = sha(fs.readFileSync(path.join(root, rel)));
  return files;
}

// One fingerprint for the whole set of files.
function fingerprint(files) {
  return sha(Object.keys(files).sort().map((p) => `${files[p]}  ${p}\n`).join(''));
}

const signedText = (version, fp) => `sipnship-plugin ${version} ${fp}`;

function buildManifest(root, version, privateKeyPem) {
  const files = hashFiles(root);
  const fp = fingerprint(files);
  const signature = crypto.sign(null, Buffer.from(signedText(version, fp)), privateKeyPem).toString('base64');
  return { version, fingerprint: fp, files, signature };
}

// True only for a manifest whose signature matches its own version and
// fingerprint and whose files add up to that fingerprint.
function verifyManifest(manifest, publicKeyPem) {
  try {
    if (!manifest || fingerprint(manifest.files) !== manifest.fingerprint) return false;
    return crypto.verify(null, Buffer.from(signedText(manifest.version, manifest.fingerprint)), publicKeyPem, Buffer.from(manifest.signature, 'base64'));
  } catch { return false; }
}

// How a folder on disk compares with a verified manifest: which files differ, are missing or are extra.
function compareToManifest(root, manifest) {
  const have = hashFiles(root);
  const changed = [], missing = [], extra = [];
  for (const p of Object.keys(manifest.files)) {
    if (!(p in have)) missing.push(p); else if (have[p] !== manifest.files[p]) changed.push(p);
  }
  for (const p of Object.keys(have)) if (!(p in manifest.files)) extra.push(p);
  return { same: !changed.length && !missing.length && !extra.length, changed, missing, extra };
}

module.exports = { hashFiles, fingerprint, buildManifest, verifyManifest, compareToManifest };

// Release workflow: PLUGIN_RELEASE_KEY (a PEM private key) in the environment.
//   node plugin-manifest.js sign OUT.json
if (require.main === module) {
  const [cmd, out] = process.argv.slice(2);
  const key = process.env.PLUGIN_RELEASE_KEY;
  if (cmd !== 'sign' || !out) { console.error('Usage: node plugin-manifest.js sign OUT.json'); process.exit(2); }
  if (!key) { console.error('PLUGIN_RELEASE_KEY is not set.'); process.exit(1); }
  const root = path.resolve(__dirname, '..');
  const version = JSON.parse(fs.readFileSync(path.join(root, '.claude-plugin', 'plugin.json'), 'utf8')).version;
  fs.writeFileSync(out, JSON.stringify(buildManifest(root, version, key), null, 2) + '\n');
  console.log(`Signed manifest for ${version} written to ${out}.`);
}
