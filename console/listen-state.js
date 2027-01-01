'use strict';
// What the listener keeps about itself on this machine (spec 012, "The listener"), and what a brief says of it:
// whether it is on, the folders it serves, when it was last seen alive, and where its own question stands.

const fs = require('fs');
const path = require('path');
const tokens = require('./tokens');

// The brief carries `can` only while the listener has been seen alive this recently.
const ALIVE_MS = 6 * 60000;

const stateFile = (env = process.env) => path.join(tokens.home(env), 'listen.json');

function readState(env = process.env) {
  try {
    const s = JSON.parse(fs.readFileSync(stateFile(env), 'utf8'));
    return { on: s.on === true, roots: s.roots && typeof s.roots === 'object' ? s.roots : {}, can: Array.isArray(s.can) ? s.can : [], aliveAt: s.aliveAt, asks: s.asks && typeof s.asks === 'object' ? s.asks : {}, release: s.release, since: s.since, behindSince: s.behindSince, healAt: s.healAt };
  } catch {
    return { on: false, roots: {}, can: [], asks: {} };
  }
}

function writeState(s, env = process.env) {
  fs.mkdirSync(tokens.home(env), { recursive: true, mode: 0o700 });
  fs.writeFileSync(stateFile(env), JSON.stringify(s, null, 2) + '\n');
}

// The question's own window waits this long for an answer (ask-window.js); one left unanswered that long is closed,
// never still asking. The states are the dashboard's own (core setup-types.ts).
const ASK_WAIT_MS = 10 * 60000;
const ASK_WINDOWS = ['never', 'open', 'no', 'closed', 'on', 'failed'];

/**
 * Where the listener's own question stands on this machine's screen for one
 * project (#2753), kept per project since a machine joins several: never
 * raised, raised and waiting for the person here, answered No, closed with no
 * answer, or not shown and why. The dashboard says what this reports and
 * nothing more, so it never tells a builder to answer a window that is not there.
 */
function askOf(repoId, env = process.env, now = Date.now()) {
  const a = readState(env).asks[String(repoId)];
  if (!a || !ASK_WINDOWS.includes(a.window)) return undefined;
  const at = Date.parse(a.at || '');
  const stale = Number.isNaN(at) || now - at >= ASK_WAIT_MS;
  if (a.window === 'on' && stale) return undefined;
  const window = a.window === 'open' && stale ? 'closed' : a.window;
  return { window, ...(a.at ? { at: a.at } : {}), ...(a.why ? { why: a.why } : {}) };
}

/** What the brief carries of that question, for the one project the brief is about. A listener that is on for it and not running says that first. */
function briefAsk(repo, env = process.env, now = Date.now()) {
  const entry = repo ? tokens.find(repo, env) : undefined;
  if (!entry) return undefined;
  const asked = askOf(entry.repoId, env, now);
  if (asked && asked.window === 'on') return asked;
  const s = readState(env);
  const alive = Date.parse(s.aliveAt || '');
  if (s.on && s.roots[String(entry.repoId)] && !(now - alive < ALIVE_MS)) {
    return { window: 'stopped', ...(s.aliveAt ? { at: s.aliveAt } : {}), why: require('./listen-stopped').why({ env }) };
  }
  return asked;
}

/** Keeps where the window stands for one project; `null` forgets it, as a Yes does, since the listener then says it itself. */
function markAsk(repoId, window, env = process.env, now = Date.now(), why) {
  const s = readState(env);
  const asks = { ...s.asks };
  if (window === null) delete asks[String(repoId)];
  else asks[String(repoId)] = { window, at: new Date(now).toISOString(), ...(why ? { why } : {}) };
  writeState({ ...s, asks }, env);
}

// What the brief says of the listener: the kinds it carries out while it is on and seen alive, otherwise nothing.
function briefCan(env = process.env, now = Date.now()) {
  const s = readState(env);
  const t = Date.parse(s.aliveAt || '');
  return s.on && !Number.isNaN(t) && now - t < ALIVE_MS && s.can.length ? s.can : undefined;
}

module.exports = { readState, writeState, askOf, briefAsk, markAsk, briefCan, ALIVE_MS, ASK_WAIT_MS };
