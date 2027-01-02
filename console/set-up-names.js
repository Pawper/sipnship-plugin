'use strict';
// sipnship project-names [on --folder PATH ...|off|status]
//
// The names of the builder's projects that are set up with the plugin and not
// added to SipNShip, so their repositories page can name them (spec 005). Its
// own setting, off until a Yes in a window on this machine's own screen, No the
// default. A project counts when its folder sits directly inside a folder the
// builder named, holds the plugin's rules file and names a GitHub repository
// under the builder's own account. Nothing else in it is read and nothing is
// run from it. Only the names are sent, by the builder's own gh sign-in.

const fs = require('fs');
const os = require('os');
const path = require('path');
const tokens = require('./tokens');
const joinAll = require('./join-all');
const { base } = require('./brief-send');
const { command } = require('./command');

const EVERY_MS = 60 * 60000;
const MAX_NAMES = 100;
const SENTENCE = 'SipNShip wants to know: may this computer tell it the names of your projects that are set up with the plugin but not added to SipNShip? Only the names are sent, and only you see them. Say No and nothing is sent.';
const titleFor = (machine) => `SipNShip: may ${machine || 'this machine'} send those project names?`;

const stateFile = (env) => path.join(tokens.home(env), 'project-names.json');

function readState(env = process.env) {
  try {
    const s = JSON.parse(fs.readFileSync(stateFile(env), 'utf8'));
    return { on: s.on === true, folders: Array.isArray(s.folders) ? s.folders.filter((x) => typeof x === 'string') : [], asked: s.asked === true, sent: s.sent === true, tried: Number.isFinite(s.tried) ? s.tried : 0 };
  } catch {
    return { on: false, folders: [], asked: false, sent: false, tried: 0 };
  }
}

function writeState(s, env = process.env) {
  fs.mkdirSync(tokens.home(env), { recursive: true, mode: 0o700 });
  fs.writeFileSync(stateFile(env), JSON.stringify(s, null, 2) + '\n');
}

/** The names found in the named folders that belong to `login` and are not among `added`. */
function namesIn(folders, login, added, io) {
  const names = new Map();
  for (const dir of folders) {
    let children;
    try { children = io.readdir(dir); } catch { continue; }
    for (const child of children) {
      const at = path.join(dir, child);
      if (!io.exists(path.join(at, '.claude', 'rules.txt')) || !io.exists(path.join(at, '.git'))) continue;
      const full = io.remote(at);
      if (!full || !joinAll.FULL_NAME.test(full) || full.split('/')[0].toLowerCase() !== login.toLowerCase()) continue;
      if (!added.has(full.toLowerCase())) names.set(full.toLowerCase(), full);
    }
  }
  return [...names.values()].sort().slice(0, MAX_NAMES);
}

/**
 * pass(): tells the service the current list, or an empty one once the setting is off. Sends nothing from a
 * machine that is connected to no project, and nothing when it cannot tell which projects are already added.
 * Returns true when a list reached the service.
 */
async function pass({ env = process.env, io = realIo(), machine = os.hostname(), now = Date.now() } = {}) {
  const state = readState(env);
  if (!state.on && !state.sent) return false;
  const held = Object.values(tokens.read(env).repos || {});
  if (!held.length) return false;
  writeState({ ...state, tried: now }, env);
  const gh = joinAll.findGh(io.exec);
  if (!gh) return false;
  let names = [];
  if (state.on) {
    let added;
    try { added = await joinAll.onSipnship(io, env, gh); } catch { added = undefined; }
    if (!added) return false;
    const mine = new Set([...added, ...held.map((h) => h.fullName)].map((n) => String(n).toLowerCase()));
    names = namesIn(state.folders, gh.login, mine, io);
  }
  const res = await io.fetch(`${base(env)}/v1/me/set-up`, { method: 'PUT', headers: { 'content-type': 'application/json', authorization: `Bearer ${gh.token}` }, body: JSON.stringify({ machine: held[0].machine || machine, names }), signal: AbortSignal.timeout(15000) }).catch(() => undefined);
  if (!res || res.status !== 200) return false;
  writeState({ ...readState(env), sent: state.on && names.length > 0, tried: now }, env);
  return true;
}

/** pass(), at most once an hour; never throws. */
async function maybePass({ env = process.env, now = Date.now(), io, every = EVERY_MS } = {}) {
  const s = readState(env);
  if ((!s.on && !s.sent) || now - s.tried < every) return false;
  try { return await pass({ env, now, ...(io ? { io } : {}) }); } catch { return false; }
}

/** Turn it on: only a Yes pressed in the window on this machine's own screen, for folders the builder named. */
function turnOn({ env = process.env, out = process.stdout, folders = [], machine = os.hostname(), window, io = {} } = {}) {
  const named = [...new Set(folders.map((f) => path.resolve(f)))];
  if (!named.length) { out.write(`Name the folders that hold your projects: ${command('project-names on --folder PATH')}\n`); return false; }
  for (const f of named) {
    if (joinAll.folderRefusal(f, { env, io })) { out.write(`${f} cannot be used. Name a folder that holds projects.\n`); return false; }
  }
  const show = window || require('./ask-window').askWindow;
  const yes = show({ machine, env, sentence: `${SENTENCE}\n\nIt would look in: ${named.join(', ')}.`, title: titleFor(machine) }) === true;
  writeState({ ...readState(env), asked: true, ...(yes ? { on: true, folders: named, tried: 0 } : {}) }, env);
  out.write(yes ? `This computer will send those project names. It looks in ${named.join(', ')}. To stop: ${command('project-names off')}\n` : 'Nothing was turned on. This computer sends no project names.\n');
  return yes;
}

/** Turn it off, and take the list off the service now; a send that fails is tried again by the next pass. */
async function turnOff({ env = process.env, out = process.stdout, io } = {}) {
  writeState({ ...readState(env), on: false, tried: 0 }, env);
  try { await pass({ env, ...(io ? { io } : {}) }); } catch { /* the next pass sends the empty list */ }
  out.write('This computer sends no project names.\n');
  return 0;
}

/** The question at a connect, asked once, with the folder the connected project sits in. */
function offerAtConnect({ env = process.env, out = process.stdout, cwd = process.cwd(), machine = os.hostname(), window, io = {} } = {}) {
  const s = readState(env);
  if (s.on || s.asked) return false;
  const folder = path.dirname(path.resolve(cwd));
  if (joinAll.folderRefusal(folder, { env, io })) return false;
  return turnOn({ env, out, folders: [folder], machine, window, io });
}

function status({ env = process.env, out = process.stdout } = {}) {
  const s = readState(env);
  out.write(s.on ? `This computer sends the names of projects set up but not added. It looks in ${s.folders.join(', ')}.\n` : 'This computer sends no project names.\n');
  return 0;
}

function realIo() {
  const shared = joinAll.realIo();
  return { fetch: shared.fetch, readdir: shared.readdir, exists: shared.exists, remote: shared.remote, exec: shared.exec };
}

module.exports = { pass, maybePass, turnOn, turnOff, offerAtConnect, status, readState, writeState, namesIn, SENTENCE };
