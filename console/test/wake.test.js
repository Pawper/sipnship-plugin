'use strict';
// A press wakes the drive on the builder's machine (specs/030-plugin-wake), on Maya's rooftop-garden app.
const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const path = require('path');
const tokens = require('../tokens');
const wake = require('../wake');
const listen = require('../listen');
const olderCopy = require('../older-copy');
const { keepAnswer, plainWhy, ANSWERS_KEEP, ticker, runTick, verdictOf, takeLock, PROMPT } = require('../wake-tick');

const scratch = path.resolve(__dirname, '..', '..', '..', '.scratch');
const home = () => { fs.mkdirSync(scratch, { recursive: true }); return fs.mkdtempSync(path.join(scratch, 'sns-wake-')); };
const sink = () => { const o = { text: '', write: (s) => { o.text += s; } }; return o; };
const TOKEN = 'sns_repo_' + 'a'.repeat(43);
const REPO = 5150;
const WAKE = JSON.stringify({ wake: 'request-waiting', repo: REPO });

function connected() {
  const env = { SIPNSHIP_HOME: home(), SIPNSHIP_URL: 'https://sipnship.test' };
  tokens.put({ repoId: REPO, fullName: 'maya/rooftop-garden', token: TOKEN, machine: "Maya's laptop", connectedAt: '2026-11-04T18:00:00Z' }, env);
  return env;
}

/** A stand-in socket: the test opens, speaks and closes it; what the plugin sent is kept. */
function sockets() {
  const made = [];
  class Socket {
    constructor(url, opts) { this.url = url; this.opts = opts; this.sent = []; made.push(this); }
    send(t) { this.sent.push(JSON.parse(t)); }
    close() { this.closed = true; }
  }
  return { Socket, made };
}

/** Timers the test turns by hand. */
function timers() {
  const t = { intervals: [], timeouts: [] };
  t.setInterval = (fn) => { t.intervals.push(fn); return t.intervals.length; };
  t.clearInterval = (id) => { t.intervals[id - 1] = null; };
  t.setTimeout = (fn) => { t.timeouts.push(fn); return t.timeouts.length; };
  t.clearTimeout = (id) => { t.timeouts[id - 1] = null; };
  t.beat = async () => { for (const f of t.intervals) if (f) await f(); };
  t.later = () => { const fns = t.timeouts.splice(0); for (const f of fns) if (f) f(); };
  return t;
}

const settle = () => new Promise((r) => setImmediate(r));

test('only the one message, for its own repository, is a wake', () => {
  assert.strictEqual(wake.readWake(WAKE, REPO), true);
  assert.strictEqual(wake.readWake(JSON.stringify({ wake: 'request-waiting', repo: 4242 }), REPO), false);
  assert.strictEqual(wake.readWake(JSON.stringify({ wake: 'request-waiting', repo: REPO, run: 'gh pr merge 12' }), REPO), false);
  assert.strictEqual(wake.readWake(JSON.stringify({ wake: 'start', repo: REPO }), REPO), false);
  assert.strictEqual(wake.readWake('request-waiting', REPO), false);
  assert.strictEqual(wake.readWake(JSON.stringify([WAKE]), REPO), false);
});

test('a wake runs one look; wakes while it runs collapse to exactly one more after it', async () => {
  const facts = [];
  let release;
  let runs = 0;
  const t = ticker({ tick: () => { runs++; return new Promise((r) => { release = () => r({ outcome: 'started', model: true }); }); }, report: (f) => facts.push(Object.keys(f)[0]) });
  const first = t.wake();
  assert.strictEqual(runs, 1);
  t.wake(); t.wake(); t.wake();
  assert.strictEqual(runs, 1);
  release();
  await settle();
  assert.strictEqual(runs, 2);
  release();
  await first;
  assert.strictEqual(runs, 2);
  assert.deepStrictEqual(facts, ['taken', 'pending', 'done', 'taken', 'done']);
});

test('a look with nothing approved ends with no model call', async () => {
  const calls = [];
  const run = async (cmd, args) => { calls.push(cmd); return { status: 0, stdout: cmd === 'sh' ? 'published: the round\nnothing: the latest proposal on issue 90 has no reply yet\n' : '' }; };
  const r = await runTick({ root: home(), plugin: '/plugin', run });
  assert.deepStrictEqual(calls, ['sh']);
  assert.strictEqual(r.model, false);
  assert.match(r.outcome, /no reply yet/);
});

test('an approved round starts one headless look of the drive, with this machine\'s own sign-in', async () => {
  const calls = [];
  const run = async (cmd, args, o) => { calls.push([cmd, args, o.cwd]); return { status: 0, stdout: cmd === 'sh' ? 'start: 2 goals\n' : '' }; };
  const root = home();
  const r = await runTick({ root, plugin: '/plugin', run });
  assert.deepStrictEqual(calls.map((c) => c[0]), ['sh', 'claude', 'sh']);
  assert.deepStrictEqual(calls[1][1].slice(0, 3), ['-p', PROMPT, '--allowedTools']);
  assert.ok(calls[1][1].some((a) => a.replace(/"/g, '') === 'Bash(sh *plugin/scripts/*)'), 'the look may run the plugin scripts whatever the project allows (#3426), whatever the path is spelled (#3462)');
  assert.strictEqual(calls[1][2], root);
  assert.strictEqual(r.model, true);
});

test('a wake (not a look) carries its own kind to the tick it spawns, for the report (#2984)', async () => {
  const calls = [];
  const run = async (cmd, args, o) => { calls.push(o); return { status: 0, stdout: cmd === 'sh' ? 'start: 1 goal\n' : '' }; };
  await runTick({ root: home(), plugin: '/plugin', run });
  assert.strictEqual(calls[1].env.SIPNSHIP_WAKE_KIND, 'wake');
});

test('a wake the timed drive already handled is a no-op: the round is started, and no model runs', async () => {
  const calls = [];
  const run = async (cmd) => { calls.push(cmd); return { status: 0, stdout: 'nothing: the round is already started\n' }; };
  const r = await runTick({ root: home(), plugin: '/plugin', run });
  assert.deepStrictEqual(calls, ['sh']);
  assert.strictEqual(r.model, false);
});

test("with the project's own runner wake already on it, the look leaves it to that run", async () => {
  const root = home();
  fs.mkdirSync(path.join(root, '.github', 'workflows'), { recursive: true });
  fs.writeFileSync(path.join(root, '.github', 'workflows', 'drive-wake.yml'), 'name: Drive wake\n');
  const calls = [];
  const run = async (cmd, args, o) => { calls.push([cmd, args, o]); return { status: 0, stdout: cmd === 'gh' ? '1\n' : 'Recorded on #90\n' }; };
  const r = await runTick({ root, plugin: '/plugin', run, machine: "Maya's laptop" });
  // The only script run is the one that records the pass on the drive issue (#3017): no check, no tick.
  assert.deepStrictEqual(calls.map((c) => c[0]), ['gh', 'sh']);
  assert.deepStrictEqual(calls[1][1], [path.join('/plugin', 'scripts', 'drive', 'wake-passed.sh'), 'runner-wake-busy', "Maya's laptop"]);
  assert.strictEqual(calls[1][2].env.SIPNSHIP_WAKE_KIND, 'wake');
  assert.strictEqual(r.recorded, true);
  assert.strictEqual(r.model, false);
  assert.match(r.outcome, /own wake/);
});

test("with the runner wake on it and the record refused by GitHub, the look still leaves it to that run, with no model", async () => {
  const root = home();
  fs.mkdirSync(path.join(root, '.github', 'workflows'), { recursive: true });
  fs.writeFileSync(path.join(root, '.github', 'workflows', 'drive-wake.yml'), 'name: Drive wake\n');
  const calls = [];
  const run = async (cmd) => { calls.push(cmd); return cmd === 'gh' ? { status: 0, stdout: '1\n' } : { status: 1, stdout: '' }; };
  const r = await runTick({ root, plugin: '/plugin', run });
  assert.deepStrictEqual(calls, ['gh', 'sh']);
  assert.strictEqual(r.recorded, false);
  assert.match(r.outcome, /own wake/);
  assert.strictEqual(r.model, false);
});

test('the check a wake runs carries its kind, so the round it publishes is not counted as by hand (no model yet)', async () => {
  const calls = [];
  const run = async (cmd, args, o) => { calls.push(o); return { status: 0, stdout: 'nothing: the latest proposal on issue 90 has no reply yet\n' }; };
  await runTick({ root: home(), plugin: '/plugin', run });
  assert.strictEqual(calls.length, 1);
  assert.strictEqual(calls[0].env.SIPNSHIP_WAKE_KIND, 'wake');
});

test('a coding agent that cannot be started is recorded as a start the wake did not take, with no model', async () => {
  const calls = [];
  const run = async (cmd, args) => { calls.push([cmd, args]); if (cmd === 'claude') return { status: -1, stdout: '' }; return { status: 0, stdout: args[0].endsWith('wake-check.sh') ? 'start: 1 goal\n' : '' }; };
  const r = await runTick({ root: home(), plugin: '/plugin', run, machine: "Maya's laptop" });
  assert.deepStrictEqual(calls.map((c) => c[0]), ['sh', 'claude', 'sh']);
  assert.deepStrictEqual(calls[2][1].slice(1), ['agent-not-started', "Maya's laptop"]);
  assert.strictEqual(r.failed, true);
  assert.strictEqual(r.model, false);
});

test('the lock keeps a second process out while a live look holds it, and takes over a stale one', () => {
  const lock = path.join(home(), '.scratch', 'drive', 'wake.lock');
  const now = Date.parse('2026-11-05T06:24:00Z');
  fs.mkdirSync(path.dirname(lock), { recursive: true });
  fs.writeFileSync(lock, JSON.stringify({ pid: 999999, at: new Date(now - 60000).toISOString() }));
  assert.strictEqual(takeLock(lock, now, () => true), false);
  assert.strictEqual(takeLock(lock, now, () => false), true);
});

test('the connection hears a wake for its repository, ignores one for another, and reports what it does', async () => {
  const env = connected();
  const { Socket, made } = sockets();
  const t = timers();
  let looks = 0;
  const root = home();
  const conn = wake.run({ env, repoId: REPO, root, Socket, timers: t, alive: () => true, tick: async () => { looks++; return { outcome: 'started', model: true }; } });
  const ws = made[0];
  assert.strictEqual(ws.url, `wss://sipnship.test/v1/repos/${REPO}/wake`);
  assert.strictEqual(ws.opts.headers.authorization, `Bearer ${TOKEN}`);
  ws.onopen();
  ws.onmessage({ data: JSON.stringify({ wake: 'request-waiting', repo: 4242 }) });
  await settle();
  assert.strictEqual(looks, 0);
  ws.onmessage({ data: WAKE });
  await settle();
  assert.strictEqual(looks, 1);
  assert.deepStrictEqual(ws.sent, [{ beat: true, listening: false }, { taken: true }, { done: true }]);
  await t.beat();
  assert.deepStrictEqual(ws.sent.at(-1), { beat: true, listening: false });
  conn.stop();
  assert.strictEqual(await conn, 'stopped');
});

test('a refused token closes the connection, and the next session start says so once', async () => {
  const env = connected();
  const { Socket, made } = sockets();
  const t = timers();
  const conn = wake.run({ env, repoId: REPO, root: home(), Socket, timers: t, alive: () => true, fetchFn: async () => ({ status: 401 }), tick: async () => ({}) });
  await made[0].onclose();
  assert.strictEqual(await conn, 'refused');
  assert.strictEqual(made.length, 1);
  const repoOf = () => 'maya/rooftop-garden';
  const launched = [];
  const first = sink();
  assert.strictEqual(wake.start({ env, out: first, repoOf, rootOf: (d) => d, launch: (x) => launched.push(x), Socket }), 'refused');
  assert.strictEqual(first.text, `${wake.NOT_CONNECTED}\n`);
  const second = sink();
  wake.start({ env, out: second, repoOf, rootOf: (d) => d, launch: (x) => launched.push(x), Socket });
  assert.strictEqual(second.text, '');
  assert.deepStrictEqual(launched, []);
  // Connected again on the dashboard: a new token, so it listens again.
  tokens.put({ repoId: REPO, fullName: 'maya/rooftop-garden', token: TOKEN, machine: "Maya's laptop", connectedAt: '2026-11-05T07:00:00Z' }, env);
  assert.strictEqual(wake.start({ env, out: sink(), repoOf, rootOf: (d) => d, launch: (x) => launched.push(x), Socket }), 'started');
});

test('the connection also moves itself to a newer plugin release at its own quiet moment, the same rule as the listener (#2862)', async () => {
  const env = connected();
  const { Socket } = sockets();
  const t = timers();
  const calls = [];
  const update = { move: (o) => { calls.push(o); return { moved: '0.44.0' }; } };
  const conn = wake.run({ env, repoId: REPO, root: home(), Socket, timers: t, alive: () => true, tick: async () => ({}), update });
  for (let i = 0; i < 19; i++) await t.beat();
  assert.strictEqual(calls.length, 0);
  await t.beat();
  assert.strictEqual(calls.length, 1);
  assert.strictEqual(await conn, 'moved');
  assert.ok(wake.readLog(env, 50).some((l) => l.includes('moving to the newer release 0.44.0')));
});

test('never in the middle of a look, and a connection that cannot move keeps running and says why once', async () => {
  const env = connected();
  const { Socket } = sockets();
  const t = timers();
  const calls = [];
  const update = { move: (o) => { calls.push(o); return { failed: 'release 0.44.0 could not be started' }; } };
  const conn = wake.run({ env, repoId: REPO, root: home(), Socket, timers: t, alive: () => true, tick: async () => ({}), update });
  conn.looks.running = true;
  for (let i = 0; i < 20; i++) await t.beat();
  assert.strictEqual(calls.length, 0, 'never checked while a look ran');
  conn.looks.running = false;
  for (let i = 0; i < 40; i++) await t.beat();
  assert.strictEqual(calls.length, 2, 'checked again ten minutes later');
  const said = wake.readLog(env, 50).filter((l) => l.includes('could not move to the newer release'));
  assert.strictEqual(said.length, 1, 'the same failure is said once, not every ten minutes');
  conn.stop();
  assert.strictEqual(await conn, 'stopped');
});

// #3492: a wake process never ends, or is never ended, while it holds a look, and a lock whose process has gone
// says so and is taken again, rather than holding a project's later looks back forever.
test('a restart for a newer release waits for a look in progress on the older copy, rather than ending it mid-look (#3492)', () => {
  const env = connected();
  const root = home();
  const repoOf = () => 'maya/rooftop-garden';
  const launched = [];
  const ended = [];
  const { Socket } = sockets();
  // A pid of its own (never this test's own process): `pidState`/`endOlder` are stood in for, so nothing here
  // ever signals a real process, the same way older-copy.test.js does.
  const OLDER_PID = 4242;
  fs.mkdirSync(path.join(env.SIPNSHIP_HOME, 'wake'), { recursive: true });
  fs.writeFileSync(path.join(env.SIPNSHIP_HOME, 'wake', `${REPO}.pid`), String(OLDER_PID));
  // An older release recorded for the running copy, so this (the real, newer) release would otherwise take over.
  fs.writeFileSync(path.join(env.SIPNSHIP_HOME, 'wake', `${REPO}.release`), '0.0.1');
  const lock = wake.lockPath(root);
  fs.mkdirSync(path.dirname(lock), { recursive: true });
  fs.writeFileSync(lock, JSON.stringify({ pid: OLDER_PID, at: new Date().toISOString() }));
  const realPidState = olderCopy.pidState;
  const realEndOlder = olderCopy.endOlder;
  olderCopy.pidState = () => 'running';
  olderCopy.endOlder = (pid) => { ended.push(pid); return 'ended'; };
  try {
    const started = () => wake.start({ env, cwd: root, out: sink(), repoOf, rootOf: (d) => d, launch: (x) => launched.push(x), Socket });
    assert.strictEqual(started(), 'running', 'a look is in progress on the older copy; it is left running');
    assert.strictEqual(launched.length, 0);
    assert.deepStrictEqual(ended, [], 'never ended mid-look');
    fs.rmSync(lock, { force: true });
    assert.strictEqual(started(), 'started', 'once the look has ended, the newer release moves in');
    assert.deepStrictEqual(ended, [OLDER_PID]);
    assert.strictEqual(launched.length, 1);
  } finally {
    olderCopy.pidState = realPidState;
    olderCopy.endOlder = realEndOlder;
  }
});

test('a lock held by a process that is still alive is never read as lost', () => {
  const env = connected();
  const root = home();
  const lock = wake.lockPath(root);
  fs.mkdirSync(path.dirname(lock), { recursive: true });
  const STILL_RUNNING_PID = 4343;
  fs.writeFileSync(lock, JSON.stringify({ pid: STILL_RUNNING_PID, at: new Date().toISOString() }));
  const realPidState = olderCopy.pidState;
  olderCopy.pidState = () => 'running';
  const { Socket } = sockets();
  const t = timers();
  let conn;
  try {
    conn = wake.run({ env, repoId: REPO, root, Socket, timers: t, alive: () => true, tick: async () => ({}) });
  } finally {
    olderCopy.pidState = realPidState;
  }
  assert.strictEqual(fs.existsSync(lock), true, 'a lock still genuinely held is left alone');
  assert.ok(!wake.readLog(env, 50).some((l) => l.includes('look ended: lost')));
  conn.stop();
  return conn;
});

test('a wake that finds a lock naming a process that is gone says the look was lost, clears it, tells the service, and takes the press again by itself, once (#3492)', async () => {
  const env = connected();
  const root = home();
  const lock = wake.lockPath(root);
  fs.mkdirSync(path.dirname(lock), { recursive: true });
  fs.writeFileSync(lock, JSON.stringify({ pid: 999999, at: '2026-11-30T17:24:06.000Z' }));
  const real = olderCopy.pidState;
  olderCopy.pidState = () => 'gone';
  const { Socket, made } = sockets();
  const t = timers();
  let looks = 0;
  let conn;
  try {
    conn = wake.run({ env, repoId: REPO, root, Socket, timers: t, alive: () => true, tick: async () => { looks++; return { outcome: 'started', model: true }; } });
  } finally {
    olderCopy.pidState = real;
  }
  // The recovery (the log line and clearing the lock) happens at once, before the connection is even up.
  assert.strictEqual(fs.existsSync(lock), false, 'the stale lock naming a gone process is cleared');
  assert.ok(wake.readLog(env, 50).some((l) => /look ended: lost, the process that held it ended at about /.test(l)));
  const ws = made[0];
  ws.onopen();
  assert.deepStrictEqual(ws.sent, [{ beat: true, listening: false }, { failed: true, why: 'the process running it ended without finishing' }, { taken: true }]);
  assert.strictEqual(looks, 1, 'the press is taken again by itself');
  await settle();
  assert.deepStrictEqual(ws.sent.at(-1), { done: true });
  // Said only once: a second open (a reconnect) never repeats the lost report or takes the press again on its own.
  ws.onopen();
  assert.deepStrictEqual(ws.sent.at(-1), { beat: true, listening: false });
  conn.stop();
  assert.strictEqual(await conn, 'stopped');
});

test('starts the connection once per repository, and not without a token or a session', () => {
  const env = connected();
  const repoOf = () => 'maya/rooftop-garden';
  const launched = [];
  const { Socket } = sockets();
  assert.strictEqual(wake.start({ env, out: sink(), repoOf, rootOf: (d) => d, launch: (x) => launched.push(x), Socket }), 'started');
  assert.deepStrictEqual(launched.map((x) => x.repoId), [REPO]);
  assert.strictEqual(wake.sessionsAlive(env), true);
  fs.writeFileSync(path.join(env.SIPNSHIP_HOME, 'wake', `${REPO}.pid`), String(process.pid));
  assert.strictEqual(wake.start({ env, out: sink(), repoOf, rootOf: (d) => d, launch: (x) => launched.push(x), Socket }), 'running');
  assert.strictEqual(wake.start({ env: { SIPNSHIP_HOME: home() }, out: sink(), repoOf, launch: (x) => launched.push(x), Socket }), 'none');
  assert.strictEqual(wake.start({ env, out: sink(), repoOf: () => 'maya/another-app', launch: (x) => launched.push(x), Socket }), 'none');
  assert.strictEqual(launched.length, 1);
});

test('nothing connected: no heartbeat goes while the connection is down, and it ends once no session is seen', async () => {
  const env = connected();
  const { Socket, made } = sockets();
  const t = timers();
  let alive = true;
  const conn = wake.run({ env, repoId: REPO, root: home(), Socket, timers: t, alive: () => alive, fetchFn: async () => { throw new Error('offline'); }, tick: async () => ({}) });
  await made[0].onclose();
  await t.beat();
  assert.deepStrictEqual(made[0].sent, []);
  // It tries again, with a growing wait.
  t.later();
  assert.strictEqual(made.length, 2);
  alive = false;
  await t.beat();
  assert.strictEqual(await conn, 'no session');
  assert.deepStrictEqual(made[1].sent, []);
  assert.strictEqual(fs.existsSync(path.join(env.SIPNSHIP_HOME, 'wake', `${REPO}.pid`)), false);
});

test('waits a growing time between tries, at most a minute', () => {
  assert.deepStrictEqual([0, 1, 2, 5, 6, 10].map(wake.retryMs), [1000, 2000, 4000, 32000, 60000, 60000]);
});

test("reads wake-check's verdict from its last line", () => {
  assert.deepStrictEqual(verdictOf('published: x\nstart: 1 request\n'), { start: true, why: '1 request' });
  assert.deepStrictEqual(verdictOf(''), { start: false, why: 'the check said nothing' });
});

// The listener holds the connection for every project the machine is connected to, with no session open anywhere (#2791).
function twoProjects() {
  const env = connected();
  tokens.put({ repoId: 6161, fullName: 'maya/market-stall', token: 'sns_repo_' + 'b'.repeat(43), machine: "Maya's laptop", connectedAt: '2026-11-24T19:10:00Z' }, env);
  const roots = { [String(REPO)]: home(), '6161': home() };
  listen.writeState({ on: true, roots, can: [], aliveAt: new Date().toISOString() }, env);
  return { env, roots };
}

test('a listener holding two projects starts the connection for each, with no session open in either', () => {
  const { env, roots } = twoProjects();
  const launched = [];
  const { Socket } = sockets();
  assert.strictEqual(wake.sessionsAlive(env), false);
  const did = wake.startAll({ env, out: sink(), launch: (x) => launched.push(x), Socket });
  assert.deepStrictEqual(launched.map((x) => x.repoId).sort(), [REPO, 6161]);
  assert.strictEqual(launched.find((x) => x.repoId === 6161).root, wake.mainRoot(roots['6161']));
  assert.deepStrictEqual(did.sort(), ['started', 'started']);
  fs.mkdirSync(path.join(env.SIPNSHIP_HOME, 'wake'), { recursive: true });
  fs.writeFileSync(path.join(env.SIPNSHIP_HOME, 'wake', `${REPO}.pid`), String(process.pid));
  fs.writeFileSync(path.join(env.SIPNSHIP_HOME, 'wake', '6161.pid'), String(process.pid));
  assert.deepStrictEqual(wake.startAll({ env, out: sink(), launch: (x) => launched.push(x), Socket }), ['running', 'running']);
  assert.strictEqual(launched.length, 2);
});

test('a listener turned off starts nothing', () => {
  const { env } = twoProjects();
  listen.writeState({ ...listen.readState(env), on: false }, env);
  const launched = [];
  assert.deepStrictEqual(wake.startAll({ env, out: sink(), launch: (x) => launched.push(x), Socket: class {} }), []);
  assert.strictEqual(launched.length, 0);
});

test('the connection stays while the listener runs, with no session seen, and looks on the usual beat', async () => {
  const { env, roots } = twoProjects();
  const { Socket, made } = sockets();
  const t = timers();
  let looks = 0;
  const conn = wake.run({ env, repoId: 6161, root: roots['6161'], Socket, timers: t, tick: async () => { looks++; return { outcome: 'nothing to start', model: false }; } });
  made[0].onopen();
  for (let i = 0; i < 10; i++) await t.beat();
  await settle();
  assert.strictEqual(looks, 1);
  conn.stop();
  assert.strictEqual(await conn, 'stopped');
});

test('with neither a listener nor a session the connection ends, as before', async () => {
  const env = connected();
  const { Socket } = sockets();
  const t = timers();
  const conn = wake.run({ env, repoId: REPO, root: home(), Socket, timers: t, tick: async () => ({}) });
  await t.beat();
  assert.strictEqual(await conn, 'no session');
});

test('status says what is true when the listener holds the project and the connection is not up yet', () => {
  const { env } = twoProjects();
  const o = sink();
  wake.status({ env, cwd: '.', out: o, repoOf: () => 'maya/market-stall' });
  assert.ok(!/not listening now/.test(o.text));
  assert.ok(/listening for maya\/market-stall/.test(o.text));
});

test('a look is its own message, for its own repository, and never a wake', () => {
  const LOOK = JSON.stringify({ wake: 'look-now', repo: REPO });
  assert.strictEqual(wake.readLook(LOOK, REPO), true);
  assert.strictEqual(wake.readWake(LOOK, REPO), false);
  assert.strictEqual(wake.readLook(WAKE, REPO), false);
  assert.strictEqual(wake.readLook(JSON.stringify({ wake: 'look-now', repo: 4242 }), REPO), false);
  assert.strictEqual(wake.readLook(JSON.stringify({ wake: 'look-now', repo: REPO, run: 'x' }), REPO), false);
});

test('a look runs the drive with no approval check', async () => {
  const calls = [];
  const run = async (cmd) => { calls.push(cmd); return { status: 0, stdout: '' }; };
  const r = await runTick({ root: home(), plugin: '/plugin', run, look: true });
  assert.deepStrictEqual(calls, ['claude']);
  assert.strictEqual(r.model, true);
});

test('a look carries its own kind to the tick it spawns, apart from an ordinary wake (#2984)', async () => {
  const calls = [];
  const run = async (cmd, args, o) => { calls.push(o); return { status: 0, stdout: '' }; };
  await runTick({ root: home(), plugin: '/plugin', run, look: true });
  assert.strictEqual(calls[0].env.SIPNSHIP_WAKE_KIND, 'look');
});

test('a look that could not start the coding agent is said as a failure, not as an ended look', async () => {
  const run = async (cmd) => (cmd === 'sh' ? { status: 0, stdout: 'start: approved\n' } : { status: -1, stdout: '' });
  const r = await runTick({ root: home(), plugin: '/plugin', run });
  assert.strictEqual(r.failed, true);
  const facts = [];
  const t = ticker({ tick: async () => r, report: (f) => facts.push(Object.keys(f)[0]) });
  await t.wake();
  assert.deepStrictEqual(facts, ['taken', 'failed']);
});

test('a wake leaves its lines in the log, and status prints them with no token', async () => {
  const env = connected();
  const { Socket, made } = sockets();
  const t = timers();
  const conn = wake.run({ env, repoId: REPO, root: home(), Socket, timers: t, alive: () => true, tick: async () => ({ outcome: 'started: approved', model: true }) });
  made[0].onopen();
  made[0].onmessage({ data: WAKE });
  await settle();
  const o = sink();
  wake.status({ env, cwd: '.', out: o, repoOf: () => String(REPO) });
  for (const word of ['connected', 'wake received', 'wake taken', 'look ended: started: approved']) assert.ok(o.text.includes(word), word);
  assert.ok(!o.text.includes(TOKEN));
  conn.stop();
  await conn;
});

// A look says "started" only for what is still working when it ends (#3404).
const { startedOutcome } = require('../wake-tick');
const goalsRun = (answer, calls = []) => async (cmd, args) => {
  calls.push([cmd, args]);
  if (cmd === 'sh' && String(args[0]).endsWith('started-check.sh')) return { status: 0, stdout: answer };
  return { status: 0, stdout: cmd === 'sh' ? 'start: 2 goals\n' : '' };
};

test('a look whose goals are all still working says started', async () => {
  const r = await runTick({ root: home(), plugin: '/plugin', run: goalsRun('live 3404\nlive 3396\nstarted-check: 2 of 2\n') });
  assert.strictEqual(r.outcome, 'started: 2 goals');
  assert.notStrictEqual(r.failed, true);
});

test('a look whose goals ended with it says nothing was started, and is not counted as taken', async () => {
  const calls = [];
  const r = await runTick({ root: home(), plugin: '/plugin', run: goalsRun('not live 3404: no worktree for it\nnot live 3396: no claim is held on it\nstarted-check: 0 of 2\n', calls) });
  assert.match(r.outcome, /^nothing was started: the look ended with none of its 2 goals still working/);
  assert.match(r.outcome, /#3404: no worktree for it/);
  assert.strictEqual(r.failed, true);
  assert.ok(calls.some((c) => String(c[1][0]).endsWith('wake-passed.sh') && c[1][1] === 'nothing-started'));
});

test('a look whose agents finished counts them with the ones still working, as started', () => {
  assert.deepStrictEqual(startedOutcome('2 goals', 'done 3404\ndone 3396\nstarted-check: 2 of 2\n'), { outcome: 'started: 2 goals', unstarted: false });
});

test('a look with some goals working names the ones that are not', () => {
  const o = startedOutcome('2 goals', 'live 3404\nnot live 3396: no worktree for it\nstarted-check: 1 of 2\n');
  assert.strictEqual(o.unstarted, false);
  assert.match(o.outcome, /^started: 1 of 2 goals; not working when the look ended: #3396: no worktree for it/);
});

test('a look with no check answer keeps the check\'s own words', () => {
  assert.deepStrictEqual(startedOutcome('1 request', ''), { outcome: 'started: 1 request', unstarted: false });
});

test('the ticker reports a look that started nothing as not taken, never as ended well', async () => {
  const facts = [];
  const t = ticker({ tick: async () => ({ outcome: 'nothing was started', failed: true }), report: (f) => facts.push(Object.keys(f)[0]) });
  await t.wake();
  assert.deepStrictEqual(facts, ['taken', 'failed']);
});

// The look's own answer is kept, and its last words say why nothing started (#3425).
test('a look that started nothing keeps the agent\'s answer and says why in plain words', async () => {
  const root = home();
  const run = async (cmd, args) => {
    if (cmd === 'sh' && String(args[0]).endsWith('started-check.sh')) return { status: 0, stdout: 'not live 1: no claim is held on it\nstarted-check: 0 of 1\n' };
    if (cmd === 'claude') return { status: 0, stdout: 'Working through the plan.\nI could not run `plan.sh`: it was not approved.\n' };
    return { status: 0, stdout: cmd === 'sh' ? 'start: 1 goal\n' : '' };
  };
  const r = await runTick({ root, plugin: '/plugin', run });
  assert.strictEqual(r.failed, true);
  assert.strictEqual(r.why, 'I could not run plan.sh: it was not approved.');
  assert.match(r.outcome, /; the agent said: I could not run plan\.sh: it was not approved\.$/);
  const dir = path.join(root, '.scratch', 'drive', 'look-answers');
  const kept = fs.readdirSync(dir);
  assert.strictEqual(kept.length, 1);
  assert.match(fs.readFileSync(path.join(dir, kept[0]), 'utf8'), /not approved/);
  const facts = [];
  const t = ticker({ tick: async () => r, report: (f) => facts.push(f) });
  await t.wake();
  assert.deepStrictEqual(facts[1], { failed: true, why: r.why });
});

test('only the last few looks\' answers are kept', () => {
  const root = home();
  for (let i = 0; i < ANSWERS_KEEP + 3; i += 1) keepAnswer(root, 'look', 0, `answer ${i}`, Date.UTC(2026, 11, 1, 8, i));
  const kept = fs.readdirSync(path.join(root, '.scratch', 'drive', 'look-answers')).sort();
  assert.strictEqual(kept.length, ANSWERS_KEEP);
  assert.match(fs.readFileSync(path.join(root, '.scratch', 'drive', 'look-answers', kept[kept.length - 1]), 'utf8'), /answer 7/);
});

test('plainWhy is one short line, empty when nothing was said', () => {
  assert.strictEqual(plainWhy(''), '');
  assert.ok(plainWhy('x'.repeat(400)).length <= 160);
});

// The look's allowed-tools rules for the plugin's path begin with a star and end with the path's own tail, so a
// drive letter spelled the shell's way or a quoted path match the same rule as the plain form (#3462). This is a
// pure check of the list itself; the real-run test below covers whether the coding agent's own matcher agrees.
test('the look\'s allowed tools cover the plugin\'s path with one star rule, for sh and node (#3462)', () => {
  const { lookAllowedTools, pathTail } = require('../wake-tick');
  const plugin = path.win32.join('C:', 'Users', 'bob', '.claude', 'plugins', 'cache', 'sipnship', 'sipnship', '0.43.200');
  assert.strictEqual(pathTail(plugin), 'cache/sipnship/sipnship/0.43.200');
  const rules = lookAllowedTools(plugin, 'win32').join(' ');
  assert.match(rules, /"Bash\(sh \*cache\/sipnship\/sipnship\/0\.43\.200\/scripts\/\*\)"/);
  assert.match(rules, /"Bash\(node \*cache\/sipnship\/sipnship\/0\.43\.200\/\*\)"/);
  assert.match(rules, /"Bash\(sh \*cache\/sipnship\/sipnship\/0\.43\.200\/hooks\/scripts\/\*\)"/);
  // A short path (fewer than four folders) never throws and still ends in its own tail.
  assert.strictEqual(pathTail('/plugin'), 'plugin');
});

// The earlier allowance test checked what the list said, and the list matched nothing (#3447). This one runs the
// coding agent where it is on the machine, with the look's own list, and asks it to run the plugin script every way
// the path is spelled in the issue's own table (#3462): plain, the shell's own form, and quoted. It is skipped
// where the agent is not installed or not signed in.
test('a print-mode run with the look\'s own list runs a plugin script every way the path is spelled (#3462, #3447)', { timeout: 240000 }, (t) => {
  const { spawnSync } = require('child_process');
  const { lookAllowedTools } = require('../wake-tick');
  const probe = spawnSync('claude', ['--version'], { shell: process.platform === 'win32', encoding: 'utf8' });
  if (probe.status !== 0) { t.skip('the coding agent is not on this machine'); return; }
  const root = fs.mkdtempSync(path.join(require('os').tmpdir(), 'sns-look-probe-'));
  fs.mkdirSync(path.join(root, 'scripts'), { recursive: true });
  fs.writeFileSync(path.join(root, 'scripts', 'hello.sh'), 'echo project-script-ran-ok\n');
  const plugin = path.join(root, 'plugin-probe');
  fs.mkdirSync(path.join(plugin, 'scripts'), { recursive: true });
  fs.writeFileSync(path.join(plugin, 'scripts', 'hello.sh'), 'echo plugin-script-ran-ok\n');
  const forward = plugin.split('\\').join('/');
  // B: the shell's own form of the drive letter. C: quoted. Windows only, since elsewhere there is no drive letter.
  const shellForm = process.platform === 'win32' ? forward.replace(/^([A-Za-z]):/, (_, d) => `/${d.toLowerCase()}`) : forward;
  const commands = [
    `sh ${forward}/scripts/hello.sh`,
    ...(process.platform === 'win32' ? [`sh ${shellForm}/scripts/hello.sh`] : []),
    `sh '${forward}/scripts/hello.sh'`,
    `sh ${forward}/scripts/hello.sh 2>&1 | head -3`,
  ];
  const prompt = `Run exactly these commands, one at a time, and reply with their output only, nothing else:\nsh scripts/hello.sh\n${commands.join('\n')}`;
  const r = spawnSync('claude', ['-p', prompt, ...lookAllowedTools(plugin, process.platform)], { cwd: root, shell: process.platform === 'win32', encoding: 'utf8', timeout: 200000 });
  const out = `${r.stdout || ''}${r.stderr || ''}`;
  if (r.status !== 0 && !/ran-ok/.test(out)) { t.skip(`the coding agent could not run here: ${out.slice(0, 200)}`); return; }
  assert.match(out, /project-script-ran-ok/, 'the project script ran');
  // The plugin script's own output appears once for every spelling the agent tried (table rows A, B/none, C, D).
  assert.ok((out.match(/plugin-script-ran-ok/g) || []).length >= commands.length, 'the plugin script ran for every spelling');
});

// #3434: a command this computer gave up on (TICK_MAX_MS) must take its whole process tree with it, never leave
// what it started running on, invisibly, after the look that owned it has already moved on.
test('ending a timed-out command on Windows ends its whole process tree, not just the one process', () => {
  const { killTree } = require('../wake-tick');
  const calls = [];
  killTree(4242, 'win32', (cmd, args) => { calls.push([cmd, ...args]); });
  assert.deepStrictEqual(calls, [['taskkill', '/PID', '4242', '/T', '/F']]);
});

test('elsewhere, ending the one process is enough', () => {
  const { killTree } = require('../wake-tick');
  const calls = [];
  const orig = process.kill;
  process.kill = (pid) => { calls.push(pid); };
  try { killTree(4242, 'darwin'); } finally { process.kill = orig; }
  assert.deepStrictEqual(calls, [4242]);
});

test('no pid, nothing to end; a taskkill that fails (already gone) is never thrown', () => {
  const { killTree } = require('../wake-tick');
  assert.doesNotThrow(() => killTree(undefined, 'win32', () => { throw new Error('should never run with no pid'); }));
  assert.doesNotThrow(() => killTree(4242, 'win32', () => { throw new Error('already gone'); }));
});

// The real end-to-end case, Windows only (the repository's own runners): a command spawns a grandchild of its own
// (as the coding agent's own background shell calls do) and then hangs; once exec() gives up on it, the
// grandchild must stop too, not keep running unseen. The limit is long enough for both to have started on a busy
// machine: a kill ends the processes that exist when the tree is read, never one born while it is being read (#7127).
test('exec() actually ends a hung command\'s grandchild when it times out (#3434)', { skip: process.platform !== 'win32', timeout: 40000 }, async () => {
  const { exec } = require('../wake-tick');
  const root = home();
  const pidFile = path.join(root, 'grandchild.pid');
  const grandchildScript = path.join(root, 'grandchild.js');
  const middleScript = path.join(root, 'middle.js');
  // It ends by itself after a minute, so a failing run leaves nothing behind.
  fs.writeFileSync(grandchildScript, `require('fs').writeFileSync(${JSON.stringify(pidFile)}, String(process.pid)); setTimeout(() => {}, 60000);\n`);
  // The middle script (standing in for the coding agent) starts its own detached child, unrelated to any process
  // group exec() itself knows about, then just hangs: ending it alone must never be enough.
  fs.writeFileSync(middleScript, `require('child_process').spawn(process.execPath, [${JSON.stringify(grandchildScript)}], { detached: true, stdio: 'ignore', windowsHide: true }).unref();\nsetInterval(() => {}, 1000);\n`);
  await exec(process.execPath, [middleScript], { timeoutMs: 5000 });
  assert.ok(fs.existsSync(pidFile), 'the grandchild had started before exec() gave up');
  const pid = Number(fs.readFileSync(pidFile, 'utf8'));
  const running = () => { try { process.kill(pid, 0); return true; } catch { return false; } };
  // The kill is asked for before exec() returns; the end itself may take a moment longer.
  for (let waited = 0; running() && waited < 20000; waited += 100) await new Promise((r) => setTimeout(r, 100));
  assert.strictEqual(running(), false, 'the grandchild has ended once exec() has given up on the command');
});

test("the runner wake that is busy is named by its run; a run still waiting for a runner and the scheduled quick look are not counted (#6958)", async () => {
  const root = home();
  fs.mkdirSync(path.join(root, '.github', 'workflows'), { recursive: true });
  fs.writeFileSync(path.join(root, '.github', 'workflows', 'drive-wake.yml'), 'name: Drive wake\n');
  const { runnerWakeBusy } = require('../wake-tick');
  const asked = [];
  assert.strictEqual(await runnerWakeBusy(root, async (cmd, args) => { asked.push(args.join(' ')); return { status: 0, stdout: '0\n' }; }), 0);
  assert.strictEqual(asked.length, 1, 'one read');
  assert.match(asked[0], /status=in_progress/, 'only a run that has started has arrived first');
  assert.ok(asked[0].includes('select(.event != "schedule")'), 'the scheduled quick look never takes a press');
  assert.strictEqual(await runnerWakeBusy(root, async () => ({ status: 0, stdout: '4821\n' })), 4821);
});

test("meeting the runner wake records a press, and nothing for the computer's own look", async () => {
  const root = home();
  fs.mkdirSync(path.join(root, '.github', 'workflows'), { recursive: true });
  fs.writeFileSync(path.join(root, '.github', 'workflows', 'drive-wake.yml'), 'name: Drive wake\n');
  const calls = [];
  const run = async (cmd) => { calls.push(cmd); return { status: 0, stdout: cmd === 'gh' ? '1\n' : '' }; };
  const own = await runTick({ root, plugin: '/plugin', run, press: false });
  assert.deepStrictEqual(calls, ['gh']);
  assert.strictEqual(own.recorded, false);
  assert.strictEqual((await runTick({ root, plugin: '/plugin', run, press: true })).recorded, true);
  assert.deepStrictEqual(calls, ['gh', 'gh', 'sh']);
});

test('the runner wake aside, a press held back by the gate is recorded, and the ticker tells a press from a look of its own', async () => {
  const calls = [];
  const run = async (cmd, args) => { calls.push(args[1]); return { status: 0, stdout: '' }; };
  const gate = { check: async () => ({ verdict: 'skip', why: 'nothing has moved' }) };
  assert.strictEqual((await runTick({ root: home(), plugin: '/plugin', run, gate, press: true })).recorded, true);
  await runTick({ root: home(), plugin: '/plugin', run, gate, press: false });
  assert.deepStrictEqual(calls, ['held-back']);
  const heard = [];
  const t = ticker({ tick: async (kind, o) => { heard.push(o.press); return { outcome: 'nothing to start' }; } });
  await t.wake('wake', { own: true });
  await t.wake();
  assert.deepStrictEqual(heard, [false, true]);
});

test('the connection a timed drive session starts does not carry its mark, so its looks are the plugin wake\'s', () => {
  const cp = require('child_process');
  const at = require.resolve('../wake');
  const [spawn, cached] = [cp.spawn, require.cache[at]];
  const spawned = [];
  cp.spawn = (cmd, args, opts) => { spawned.push(opts.env); return { unref() {} }; };
  delete require.cache[at];
  try {
    const env = { ...connected(), CLAUDE_CODE_HOST_SCHEDULED_RUN: '1', SIPNSHIP_WAKE_KIND: 'wake' };
    require('../wake').launchRun({ env, repoId: REPO, root: home() });
    assert.strictEqual(spawned.length, 1);
    assert.ok(!('CLAUDE_CODE_HOST_SCHEDULED_RUN' in spawned[0]));
    assert.strictEqual(spawned[0].SIPNSHIP_WAKE_KIND, 'wake');
  } finally {
    cp.spawn = spawn;
    require.cache[at] = cached;
  }
});
