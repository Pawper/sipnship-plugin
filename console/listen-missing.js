'use strict';
// A project this computer holds a sign-in for whose folder the listener does not know, or no longer finds (spec 012,
// #7361): it is said to SipNShip with that project's own token, so the System tab can name it. No path is sent, and
// only while the listener is on. Looked at every ten minutes at most.

const fs = require('fs');
const tokens = require('./tokens');
const { readState } = require('./listen-state');

const EVERY_MS = 10 * 60000;

/** The projects with a sign-in here and no folder to serve them from. */
function missing({ env = process.env, exists = fs.existsSync } = {}) {
  const s = readState(env);
  if (!s.on) return [];
  return Object.entries(tokens.read(env).repos)
    .filter(([id, e]) => e && e.token && !(s.roots[id] && exists(s.roots[id])))
    .map(([id, e]) => ({ repoId: Number(id), token: e.token }));
}

/** The listener's own call at each poll. A service that cannot be reached, or does not know the call yet, is tried again later. */
function reporter({ now = Date.now, send = fetch } = {}) {
  let last = -Infinity;
  return async ({ env = process.env, url } = {}) => {
    if (now() - last < EVERY_MS) return 0;
    last = now();
    const list = missing({ env });
    for (const p of list) {
      try { await send(`${url}/v1/repos/${p.repoId}/folder-missing`, { method: 'POST', headers: { authorization: `Bearer ${p.token}` }, signal: AbortSignal.timeout(15000) }); } catch { /* the next look says it again */ }
    }
    return list.length;
  };
}

module.exports = { missing, reporter, EVERY_MS };
