'use strict';
// Feedback about SipNShip that did not arrive (no connection, the service away,
// a day's limit): kept on this computer, one file each, beside the connection
// file and outside every repository, and sent later. What is kept is what would
// have been sent, already cleaned of keys and paths, and the repository it is
// from, which stays here.

const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const { home } = require('./tokens');

const MOST = 20;
// A send that was cut off leaves its file claimed; after this long it is tried again.
const CLAIM_MS = 10 * 60 * 1000;

const folder = (env = process.env) => path.join(home(env), 'feedback-waiting');

function names(dir) {
  try { return fs.readdirSync(dir).sort(); } catch { return []; }
}

/** Keeps one report; the same words for the same project are kept once. True when it is kept. */
function keep(repo, feedback, env = process.env) {
  try {
    const dir = folder(env);
    fs.mkdirSync(dir, { recursive: true, mode: 0o700 });
    const key = crypto.createHash('sha256').update(JSON.stringify([repo.toLowerCase(), feedback.words])).digest('hex').slice(0, 24);
    const file = `${key}.json`;
    const here = names(dir);
    if (here.some((n) => n.startsWith(file))) return true;
    if (here.length >= MOST) return false;
    fs.writeFileSync(path.join(dir, file), JSON.stringify({ repo, feedback }) + '\n', { mode: 0o600 });
    return true;
  } catch {
    return false;
  }
}

/**
 * Sends what is kept, one at a time. Each is claimed by renaming it first, so two sessions never send the same one.
 * One that arrives is removed; one the service says it can never take is set aside; anything else stays for later.
 * Resolves to how many arrived.
 */
async function send({ fetchFn, base, tokenFor, env = process.env, now = Date.now() }) {
  const dir = folder(env);
  let sent = 0;
  for (const name of names(dir)) {
    const claim = name.match(/^(.+\.json)\.(\d+)\.sending$/);
    if (claim && now - Number(claim[2]) > CLAIM_MS) {
      try { fs.renameSync(path.join(dir, name), path.join(dir, claim[1])); } catch { /* another session has it */ }
      continue;
    }
    if (!name.endsWith('.json')) continue;
    const file = path.join(dir, name);
    const claimed = `${file}.${now}.sending`;
    let kept;
    let token;
    try {
      kept = JSON.parse(fs.readFileSync(file, 'utf8'));
      token = tokenFor(kept.repo);
      if (!token) continue;
      fs.renameSync(file, claimed);
    } catch {
      continue;
    }
    let status;
    try {
      const res = await fetchFn(`${base.replace(/\/$/, '')}/v1/repos/${kept.repo}/feedback`, { method: 'POST', headers: { accept: 'application/json', 'content-type': 'application/json', authorization: `Bearer ${token}` }, body: JSON.stringify(kept.feedback) });
      status = res.status;
    } catch { /* not reached: it stays */ }
    try {
      if (status >= 200 && status < 300) { fs.unlinkSync(claimed); sent += 1; }
      else fs.renameSync(claimed, status === 400 || status === 413 ? `${file}.refused` : file);
    } catch { /* tried again once the claim is old */ }
  }
  return sent;
}

module.exports = { keep, send, folder };
