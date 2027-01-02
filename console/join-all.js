'use strict';
// sipnship join-all [on|off|status|join OWNER/NAME|undo OWNER/NAME]
//
// "Join all my projects" (spec 012, "Joining all of a builder's projects"): one
// setting per machine, off by default, turned on only in a window on this
// machine's own screen. With it on, the machine joins the projects the builder
// has already added to SipNShip that it finds in the folders the builder named,
// and fetches the ones it does not have yet into the one folder chosen for
// projects. It uses the builder's own gh sign-in and nothing else, runs nothing
// from a project it fetched, and never reaches past the folders named.
//
// The limit, first: only a project on SipNShip that the builder can see is ever
// joined, listed as joined or fetched. A repository in a folder that is not on
// SipNShip is left alone. Everything the service and the disk say is checked
// here as data; `io` is injected so tests touch neither.

const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawnSync } = require('./child');
const tokens = require('./tokens');
const { base } = require('./brief-send');
const { command } = require('./command');

const DAILY_LIMIT = 10;
const SAID_KEPT = 50;
const PASS_EVERY_MS = 10 * 60000;
const FULL_NAME = /^[A-Za-z0-9-]{1,39}\/[A-Za-z0-9._-]{1,100}$/;
const FOLDER_NAME = /^[A-Za-z0-9][A-Za-z0-9._-]{0,99}$/;

const FOLDER_WHY = { 'not-absolute': 'it is not a full path', 'whole-disk': 'that is the whole disk', home: 'that is your whole home folder', 'not-a-folder': 'it is not a folder' };
const SENTENCE = 'SipNShip wants to know: let this machine connect every project of yours that is on SipNShip, and fetch new ones, so you do not do it again for each? It only ever uses your own GitHub sign-in, and it runs nothing from a project until you or your agent opens it. Say No and nothing changes. You can turn it off later: ask your agent to turn join-all off.';
const titleFor = (machine) => `SipNShip: may ${machine || 'this machine'} join all your projects?`;

const stateFile = (env = process.env) => path.join(tokens.home(env), 'join-all.json');

function readState(env = process.env) {
  const none = { on: false, folders: [], projects: '', limit: DAILY_LIMIT, joins: {}, undone: [], offered: [], offeredIds: {}, offerShown: false, said: [], day: '', count: 0 };
  try {
    const s = JSON.parse(fs.readFileSync(stateFile(env), 'utf8'));
    const strings = (a) => (Array.isArray(a) ? a.filter((x) => typeof x === 'string') : []);
    const limit = Number.isInteger(s.limit) && s.limit >= 1 && s.limit <= 100 ? s.limit : DAILY_LIMIT;
    return { on: s.on === true, folders: strings(s.folders), projects: typeof s.projects === 'string' ? s.projects : '', limit, joins: s.joins && typeof s.joins === 'object' ? s.joins : {}, undone: strings(s.undone), offered: strings(s.offered), offeredIds: s.offeredIds && typeof s.offeredIds === 'object' ? s.offeredIds : {}, offerShown: s.offerShown === true, said: Array.isArray(s.said) ? s.said.slice(-SAID_KEPT) : [], day: typeof s.day === 'string' ? s.day : '', count: Number.isInteger(s.count) ? s.count : 0, ...(s.lastPass ? { lastPass: s.lastPass } : {}) };
  } catch {
    return none;
  }
}

function writeState(s, env = process.env) {
  fs.mkdirSync(tokens.home(env), { recursive: true, mode: 0o700 });
  fs.writeFileSync(stateFile(env), JSON.stringify(s, null, 2) + '\n');
}

const dayOf = (now) => { const d = new Date(now); return `${d.getFullYear()}-${d.getMonth() + 1}-${d.getDate()}`; };
const same = (a, b) => String(a).toLowerCase() === String(b).toLowerCase();

// A folder the builder may name: a real directory that is not the whole disk and not the home folder itself.
function folderRefusal(p, { env = process.env, io = {} } = {}) {
  const isDir = io.isDir || ((x) => { try { return fs.statSync(x).isDirectory(); } catch { return false; } });
  if (typeof p !== 'string' || !path.isAbsolute(p)) return 'not-absolute';
  const norm = (x) => path.resolve(x).replace(/[\\/]+$/, '').toLowerCase();
  if (path.parse(path.resolve(p)).root.replace(/[\\/]+$/, '').toLowerCase() === norm(p) || norm(p) === '') return 'whole-disk';
  const home = env.HOME || env.USERPROFILE || os.homedir();
  if (norm(p) === norm(home)) return 'home';
  return isDir(p) ? null : 'not-a-folder';
}

function findGh(run) {
  const who = run('gh', ['api', 'user', '--jq', '.login']);
  const login = who.status === 0 ? String(who.stdout).trim() : '';
  if (!/^[A-Za-z0-9-]{1,39}$/.test(login)) return undefined;
  const tok = run('gh', ['auth', 'token']);
  const token = tok.status === 0 ? String(tok.stdout).trim() : '';
  if (!token) return undefined;
  const orgs = run('gh', ['api', 'user/orgs', '--paginate', '--jq', '.[].login']);
  return { login, token, orgs: orgs.status === 0 ? String(orgs.stdout).split(/\r?\n/).map((x) => x.trim()).filter(Boolean) : [] };
}

// The projects the builder has added to SipNShip and can see: the service answers only with those, for this sign-in.
async function onSipnship(io, env, gh) {
  const res = await io.fetch(`${base(env)}/v1/me/repos`, { headers: { authorization: `Bearer ${gh.token}` }, signal: AbortSignal.timeout(15000) });
  if (res.status !== 200) return undefined;
  const body = await res.json().catch(() => ({}));
  return Array.isArray(body.repos) ? body.repos.map((r) => r && r.fullName).filter((n) => typeof n === 'string' && FULL_NAME.test(n)) : undefined;
}

// A project's GitHub id and the name an id stands for, from the builder's own gh sign-in, never from what a request says.
function idOf(run, fullName) {
  const r = run('gh', ['api', `repos/${fullName}`, '--jq', '.id']);
  const id = r.status === 0 ? Number(String(r.stdout).trim()) : NaN;
  return Number.isInteger(id) && id > 0 ? id : undefined;
}
function nameOf(run, id) {
  const r = run('gh', ['api', `repositories/${id}`, '--jq', '.full_name']);
  const name = r.status === 0 ? String(r.stdout).trim() : '';
  return FULL_NAME.test(name) ? name : undefined;
}

// Git folders directly inside each named folder, with the repository each one's origin names.
function foldersHolding(named, io) {
  const found = [];
  const unreadable = [];
  for (const dir of named) {
    let names;
    try { names = io.readdir(dir); } catch { unreadable.push(dir); continue; }
    for (const n of names) {
      const at = path.join(dir, n);
      if (!io.exists(path.join(at, '.git'))) continue;
      const full = io.remote(at);
      if (full) found.push({ folder: at, fullName: full });
    }
  }
  return { found, unreadable };
}

// The connect step for one project, by the builder's own sign-in: no code to approve, since the answer at this screen stands for it.
async function joinOne(fullName, folder, io, env, gh, machine) {
  const res = await io.fetch(`${base(env)}/v1/repos/${fullName}/connect`, { method: 'POST', headers: { 'content-type': 'application/json', authorization: `Bearer ${gh.token}` }, body: JSON.stringify({ machine }), signal: AbortSignal.timeout(15000) }).catch(() => undefined);
  const body = res && res.status === 200 ? await res.json().catch(() => ({})) : {};
  if (!tokens.looksLikeToken(body.token) || !Number.isInteger(body.repoId)) return undefined;
  tokens.put({ repoId: body.repoId, fullName: body.fullName || fullName, token: body.token, machine: body.machine || machine }, env);
  return { repoId: body.repoId, fullName: body.fullName || fullName, folder };
}

// A clone with nothing run: hooks off, no templates, no submodules; the new folder is joined, never opened.
function cloneEnv(env) {
  return { ...env, GIT_TERMINAL_PROMPT: '0', GIT_CONFIG_COUNT: '2', GIT_CONFIG_KEY_0: 'core.hooksPath', GIT_CONFIG_VALUE_0: os.devNull, GIT_CONFIG_KEY_1: 'core.fsmonitor', GIT_CONFIG_VALUE_1: 'false' };
}

/**
 * fetchOne: the folder for a project that is not on this machine. Never writes over a folder that exists: the same
 * project is joined where it is, a different one is refused. Answers { how, folder } or { refused, why }.
 */
function fetchOne(fullName, state, io, env) {
  const name = fullName.split('/')[1];
  if (!state.projects || !FOLDER_NAME.test(name)) return { refused: true, why: 'no-folder' };
  const target = path.join(state.projects, name);
  if (io.exists(target)) {
    const there = io.exists(path.join(target, '.git')) ? io.remote(target) : undefined;
    return there && same(there, fullName) ? { how: 'joined', folder: target } : { refused: true, why: 'folder-other' };
  }
  const r = io.exec('gh', ['repo', 'clone', fullName, target, '--', '--template=', '--no-recurse-submodules'], { env: cloneEnv(env), timeoutMs: 10 * 60000 });
  return r.status === 0 ? { how: 'fetched', folder: target } : { refused: true, why: 'clone-failed' };
}

function say(state, now, e, added) {
  const line = { at: new Date(now).toISOString(), ...e };
  state.said = [...state.said, line].slice(-SAID_KEPT);
  if (added) added.push(line);
}

/**
 * pass(): one round with the setting on. Joins what is already on this machine, fetches what is not, offers what the
 * builder was added to by someone else, and stops at the day's limit. Returns the lines it added, in plain facts.
 */
async function pass({ env = process.env, io = realIo(), machine = os.hostname(), now = Date.now(), only } = {}) {
  const state = readState(env);
  if (!only && (!state.on || !state.folders.length)) return [];
  const added = [];
  const gh = findGh(io.exec);
  if (!gh) return [];
  let listed;
  try { listed = await onSipnship(io, env, gh); } catch { listed = undefined; }
  if (!listed) return [];
  if (state.day !== dayOf(now)) { state.day = dayOf(now); state.count = 0; }
  const { found, unreadable } = foldersHolding(state.folders, io);
  for (const dir of unreadable) say(state, now, { kind: 'unreadable', folder: dir }, added);
  const mine = (full) => same(full.split('/')[0], gh.login) || gh.orgs.some((o) => same(o, full.split('/')[0]));
  let waited = false;
  // What the builder undid is not joined again by itself, and what someone else added them to is offered, not joined;
  // `only` is the builder's own press on one project, which stands for both.
  for (const name of listed) {
    if (only && !same(only, name)) continue;
    if (tokens.find(name, env)) continue;
    if (!only && state.undone.some((u) => same(u, name))) continue;
    if (!only && !mine(name)) {
      if (!state.offered.some((o) => same(o, name))) { state.offered.push(name); const oid = idOf(io.exec, name); if (oid) state.offeredIds[name] = oid; say(state, now, { kind: 'offered', fullName: name }, added); }
      continue;
    }
    if (!only && state.count >= state.limit) {
      if (!waited) { waited = true; say(state, now, { kind: 'waiting' }, added); }
      continue;
    }
    const there = found.find((f) => same(f.fullName, name));
    const target = there ? { how: 'joined', folder: there.folder } : fetchOne(name, state, io, env);
    if (target.refused) { say(state, now, { kind: 'refused', fullName: name, why: target.why }, added); continue; }
    const j = await joinOne(name, target.folder, io, env, gh, machine);
    if (!j) { say(state, now, { kind: 'refused', fullName: name, why: 'not-joined' }, added); continue; }
    state.count += 1;
    state.joins[String(j.repoId)] = { fullName: j.fullName, folder: target.folder, at: new Date(now).toISOString(), how: target.how };
    state.offered = state.offered.filter((o) => !same(o, name));
    state.undone = state.undone.filter((u) => !same(u, name));
    say(state, now, { kind: target.how, fullName: j.fullName, folder: target.folder }, added);
  }
  state.lastPass = new Date(now).toISOString();
  writeState(state, env);
  return added;
}

/** Undo one join: this machine stops using the project and forgets its token; the folder and every other project stay as they are. */
async function undo({ repo, env = process.env, out = process.stdout, now = Date.now(), disconnect = require('./connect').disconnect } = {}) {
  const state = readState(env);
  const entry = Object.entries(state.joins).find(([, j]) => same(j.fullName, repo || ''));
  if (!entry) { out.write(`${repo || 'That project'} was not joined by this machine's join-all setting.\n`); return 1; }
  await disconnect({ repo: entry[1].fullName, env, out });
  delete state.joins[entry[0]];
  if (!state.undone.some((u) => same(u, entry[1].fullName))) state.undone.push(entry[1].fullName);
  say(state, now, { kind: 'undone', fullName: entry[1].fullName });
  writeState(state, env);
  return 0;
}

/** Turn it on: only a Yes pressed in the window on this machine's own screen, with folders the builder named. */
function turnOn({ env = process.env, out = process.stdout, folders = [], projects, machine = os.hostname(), window, io = {} } = {}) {
  const named = [...new Set(folders.map((f) => path.resolve(f)))];
  if (!named.length) { out.write(`Name the folders that hold your projects: ${command('join-all on --folder PATH')}\n`); return false; }
  for (const f of named) {
    const why = folderRefusal(f, { env, io });
    if (why) { out.write(`${f} cannot be used: ${{ 'not-absolute': 'it is not a full path', 'whole-disk': 'that is the whole disk', home: 'that is your whole home folder', 'not-a-folder': 'it is not a folder' }[why]}. Name a folder that holds projects.\n`); return false; }
  }
  const chosen = projects ? path.resolve(projects) : named[0];
  if (!named.some((f) => same(f, chosen))) { out.write('The folder for new projects has to be one of the folders you named.\n'); return false; }
  const show = window || require('./ask-window').askWindow;
  // The window is the person's alone; a test run, a worktree or a missing screen answers No.
  const yes = show({ machine, env, sentence: `${SENTENCE}\n\nIt would look in: ${named.join(', ')}. New projects would go into ${chosen}.`, title: titleFor(machine) }) === true;
  if (!yes) { out.write('Nothing was turned on. This machine joins nothing by itself.\n'); return false; }
  writeState({ ...readState(env), on: true, folders: named, projects: chosen }, env);
  out.write(`Join all my projects is on. It looks in ${named.join(', ')} for projects you have already added to SipNShip, and fetches new ones into ${chosen}.\n`);
  return true;
}

function turnOff({ env = process.env, out = process.stdout } = {}) {
  writeState({ ...readState(env), on: false }, env);
  out.write('Join all my projects is off. Projects already joined stay as they are.\n');
  return 0;
}

// A folder as the dashboard says it: from the home folder ("Documents/Projects"), never a whole path.
function shortPath(p, env = process.env) {
  const home = env.HOME || env.USERPROFILE || os.homedir();
  const rel = path.relative(home, p);
  return rel && !rel.startsWith('..') && !path.isAbsolute(rel) ? rel.split(path.sep).join('/') : path.basename(p);
}

/** What the brief may carry of this: whether it is on, the joins with their ids, what was offered and what was said, so the dashboard shows it and cannot turn it on. */
function briefJoinAll(env = process.env) {
  const s = readState(env);
  const sh = (p) => shortPath(p, env);
  const said = s.said.slice(-10).map((x) => ({ kind: x.kind, at: x.at, ...(x.fullName ? { fullName: x.fullName } : {}), ...(x.why ? { why: x.why } : {}), ...(x.folder ? { folder: sh(x.kind === 'joined' || x.kind === 'fetched' ? path.dirname(x.folder) : x.folder) } : {}) }));
  return {
    on: s.on,
    folders: s.folders.map(sh),
    ...(s.projects ? { projects: sh(s.projects) } : {}),
    limit: s.limit,
    count: s.day === dayOf(Date.now()) ? s.count : 0,
    joins: Object.entries(s.joins).map(([id, j]) => ({ repoId: Number(id), fullName: j.fullName, folder: sh(path.dirname(j.folder)), how: j.how, at: j.at })),
    offered: s.offered.filter((n) => s.offeredIds[n] && !tokens.find(n, env)).map((n) => ({ repoId: s.offeredIds[n], fullName: n })),
    said,
  };
}

/** What this machine can say of itself to the listener's `can`: it holds joins to take back, and a folder to fetch new projects into. */
function canFacts(env = process.env) {
  const s = readState(env);
  return { joins: s.on || Object.keys(s.joins).length > 0, fetch: !!s.projects };
}

/**
 * request(kind, param): what a fetch-project, join-project or undo-join the builder pressed on the dashboard does here.
 * The parameter is a repository's id and is checked again as data: it must be a project the builder has on SipNShip
 * and can see, and the machine uses the same rules as its own rounds (the one folder, a clone with hooks off, never
 * written over a folder that exists). Answers { outcome, facts } with a core outcome word and the fixed facts only.
 */
async function request(kind, param, { env = process.env, io = realIo(), machine = os.hostname(), now = Date.now() } = {}) {
  const id = Number(param);
  if (!['fetch-project', 'join-project', 'undo-join'].includes(kind) || !/^[1-9]\d{0,14}$/.test(String(param))) return { outcome: 'refused', facts: {} };
  if (kind === 'undo-join') {
    const hit = readState(env).joins[String(id)];
    if (!hit) return { outcome: 'done', facts: {} };
    const sink = { write: () => {} };
    return { outcome: (await undo({ repo: hit.fullName, env, out: sink, now })) === 0 ? 'done' : 'failed', facts: { project: hit.fullName } };
  }
  const gh = findGh(io.exec);
  if (!gh) return { outcome: 'failed', facts: {} };
  let listed;
  try { listed = await onSipnship(io, env, gh); } catch { listed = undefined; }
  if (!listed) return { outcome: 'failed', facts: {} };
  const asked = nameOf(io.exec, id);
  const name = asked && listed.find((n) => same(n, asked));
  if (!name) return { outcome: 'refused', facts: { why: 'not-visible' } };
  if (tokens.find(name, env)) return { outcome: 'done', facts: { project: name } };
  const added = await pass({ env, io, machine, now, only: name });
  const line = [...added].reverse().find((l) => l.fullName && same(l.fullName, name));
  if (line && (line.kind === 'joined' || line.kind === 'fetched')) return { outcome: 'done', facts: { project: name } };
  if (line && line.kind === 'refused') return { outcome: 'refused', facts: { project: name, ...(line.why ? { why: line.why } : {}) } };
  return { outcome: 'failed', facts: { project: name } };
}

/**
 * The machine's settings, changed at its own screen: the folders it looks in and the one folder new projects go into.
 * A window on this screen asks, as turning it on does, No by default; this never turns the setting on or off.
 */
function setFolders({ env = process.env, out = process.stdout, folders = [], projects, machine = os.hostname(), window, io = {} } = {}) {
  const named = [...new Set(folders.map((f) => path.resolve(f)))];
  if (!named.length) { out.write(`Name the folders that hold your projects: ${command('join-all folders --folder PATH')}\n`); return false; }
  for (const f of named) {
    const why = folderRefusal(f, { env, io });
    if (why) { out.write(`${f} cannot be used: ${FOLDER_WHY[why]}. Name a folder that holds projects.\n`); return false; }
  }
  const chosen = projects ? path.resolve(projects) : named[0];
  if (!named.some((f) => same(f, chosen))) { out.write('The folder for new projects has to be one of the folders you named.\n'); return false; }
  const show = window || require('./ask-window').askWindow;
  const sentence = `SipNShip wants to know: change the folders this machine uses for your projects? It would look in ${named.join(', ')} for projects you have already added to SipNShip, and new projects would go into ${chosen}. Say No and nothing changes.`;
  if (show({ machine, env, sentence, title: `SipNShip: change the folders on ${machine || 'this machine'}?` }) !== true) { out.write('Nothing was changed.\n'); return false; }
  writeState({ ...readState(env), folders: named, projects: chosen }, env);
  out.write(`Join all my projects now looks in ${named.join(', ')}, and new projects go into ${chosen}.\n`);
  return true;
}

/**
 * The offer at the first connect: the window on this machine's own screen, once, with the folder the project that was
 * just connected sits in (or the folders the builder named), No the default. An unanswered window is No, and a test
 * run or a worktree raises none. Later it is in the machine's settings.
 */
function offerAtConnect({ env = process.env, out = process.stdout, cwd = process.cwd(), folders, machine = os.hostname(), window, io = {} } = {}) {
  const s = readState(env);
  if (s.on || s.offerShown) return false;
  const named = folders && folders.length ? folders : [path.dirname(path.resolve(cwd))];
  if (named.some((f) => folderRefusal(path.resolve(f), { env, io }))) return false;
  writeState({ ...s, offerShown: true }, env);
  return turnOn({ env, out, folders: named, machine, window, io });
}

function status({ env = process.env, out = process.stdout } = {}) {
  const s = readState(env);
  out.write(`Join all my projects is ${s.on ? 'on' : 'off'}.\n`);
  if (s.on) out.write(`It looks in ${s.folders.join(', ')} and fetches new projects into ${s.projects}. At most ${s.limit} a day; ${s.count} so far today.\n`);
  for (const j of Object.values(s.joins)) out.write(`  ${j.fullName}: ${j.how} in ${j.folder}\n`);
  for (const o of s.offered) out.write(`  ${o}: not yet joined; join it with: ${command(`join-all join ${o}`)}\n`);
  return 0;
}

function realIo() {
  return {
    fetch: (u, i) => fetch(u, i),
    readdir: (d) => fs.readdirSync(d, { withFileTypes: true }).filter((e) => e.isDirectory()).map((e) => e.name),
    exists: (p) => fs.existsSync(p),
    remote: (dir) => { const r = spawnSync('git', ['remote', 'get-url', 'origin'], { cwd: dir, encoding: 'utf8', timeout: 15000, stdio: ['ignore', 'pipe', 'ignore'], windowsHide: true }); return r.status === 0 ? tokens.repoFromRemote(r.stdout) : undefined; },
    exec: (cmd, args, { cwd, env, timeoutMs = 60000 } = {}) => { const r = spawnSync(cmd, args, { cwd, env, encoding: 'utf8', timeout: timeoutMs, stdio: ['ignore', 'pipe', 'ignore'], windowsHide: true }); return { status: r.status === null ? -1 : r.status, stdout: r.stdout || '' }; },
  };
}

// The listener asks for a round now and then, not at every poll: the folders and the service are read once in a while.
async function maybePass({ env = process.env, now = Date.now(), io, every = PASS_EVERY_MS } = {}) {
  const s = readState(env);
  if (!s.on) return [];
  const last = Date.parse(s.lastPass || '');
  if (!Number.isNaN(last) && now - last < every) return [];
  try { return await pass({ env, now, ...(io ? { io } : {}) }); } catch { return []; }
}

module.exports = { pass, maybePass, undo, turnOn, turnOff, status, briefJoinAll, canFacts, request, setFolders, offerAtConnect, shortPath, readState, writeState, folderRefusal, findGh, onSipnship, realIo, fetchOne, cloneEnv, SENTENCE, titleFor, DAILY_LIMIT, FULL_NAME };
