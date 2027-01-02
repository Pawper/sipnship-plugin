'use strict';
// A project this computer is connected to joins the listener by itself when its folder sits beside one the listener
// already serves, or in a folder named for "Join all my projects" (spec 012, #7361). A session opening in a folder
// already adds it (wake.js); this covers a project no session has opened since. Only a project with a token here,
// only while the listener is on, and only a main checkout, never a side copy. Nothing in those folders is run.

const fs = require('fs');
const path = require('path');
const tokens = require('./tokens');
const { readState, writeState } = require('./listen-state');

const EVERY_MS = 10 * 60000;

const mainCheckout = (dir) => { try { return fs.statSync(path.join(dir, '.git')).isDirectory(); } catch { return false; } };

/** Adds what it finds to the listener's list; returns the names added. */
function joinNeighbours({ env = process.env, remote = (d) => require('./connect').remoteRepo(d), named = (e) => require('./join-all').readState(e).folders } = {}) {
  const s = readState(env);
  if (!s.on) return [];
  const missing = new Map(Object.entries(tokens.read(env).repos).filter(([id, e]) => !s.roots[id] && e && e.fullName).map(([id, e]) => [e.fullName.toLowerCase(), { id, name: e.fullName }]));
  if (!missing.size) return [];
  const found = [];
  for (const dir of new Set([...Object.values(s.roots).map((r) => path.dirname(r)), ...named(env)])) {
    let names;
    try { names = fs.readdirSync(dir).sort(); } catch { continue; }
    for (const n of names) {
      const at = path.join(dir, n);
      if (!mainCheckout(at)) continue;
      const hit = missing.get(String(remote(at) || '').toLowerCase());
      if (!hit) continue;
      missing.delete(hit.name.toLowerCase());
      found.push({ ...hit, root: at });
    }
    if (!missing.size) break;
  }
  if (!found.length) return [];
  // Read again before writing: reading the folders takes a while, and the person may have turned the listener off.
  const now = readState(env);
  if (!now.on) return [];
  for (const f of found) if (!now.roots[f.id]) now.roots[f.id] = f.root;
  writeState(now, env);
  return found.map((f) => f.name);
}

/** The listener's own call at each poll: the folders are read at most every ten minutes. */
function joiner({ now = Date.now, join = joinNeighbours } = {}) {
  let last = -Infinity;
  return (opts) => {
    if (now() - last < EVERY_MS) return [];
    last = now();
    return join(opts);
  };
}

module.exports = { joinNeighbours, joiner, EVERY_MS };
