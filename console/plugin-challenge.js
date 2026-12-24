'use strict';
/**
 * The machine's half of the plugin check's challenge (spec 012, "The machine
 * reports its own, and is challenged each time"): the answer to a brief may
 * carry a one-time challenge, and the next brief proves the fingerprint of the
 * files on disk with it, so a stored answer cannot be replayed. The challenge
 * is only ever hashed: nothing it says is read, run or shown.
 */
const crypto = require('crypto');
const fs = require('fs');
const path = require('path');
const tokens = require('./tokens');

const CHALLENGE = /^[A-Za-z0-9_-]{16,128}$/;
const fileOf = (env, repoId) => path.join(tokens.home(env), 'brief-send', `${repoId}.challenge`);

/** What proves a fingerprint against one challenge. */
const proofOf = (challenge, fingerprint) => crypto.createHash('sha256').update(`sipnship-plugin-challenge ${challenge} ${fingerprint}`).digest('hex');

/** Keeps the challenge a brief's reply carried; a reply with none, or one of another shape, drops the old one. */
function keep(env, repoId, reply) {
  const c = reply && reply.challenge;
  try {
    if (typeof c === 'string' && CHALLENGE.test(c)) {
      fs.mkdirSync(path.dirname(fileOf(env, repoId)), { recursive: true });
      fs.writeFileSync(fileOf(env, repoId), c);
    } else if (fs.existsSync(fileOf(env, repoId))) fs.writeFileSync(fileOf(env, repoId), '');
  } catch { /* never stops the session */ }
}

/** The brief's plugin field with the proof of its fingerprint added; unchanged with no challenge kept or no fingerprint. */
function answer(env, repoId, versions) {
  if (!versions || !versions.fingerprint) return versions;
  let c = '';
  try { c = fs.readFileSync(fileOf(env, repoId), 'utf8').trim(); } catch { return versions; }
  return CHALLENGE.test(c) ? { ...versions, proof: proofOf(c, versions.fingerprint) } : versions;
}

module.exports = { keep, answer, proofOf };
