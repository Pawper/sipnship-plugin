'use strict';
require('./own-temp');
// An older copy of the listener or the wake connection that cannot move itself (#3390), on Maya's rooftop-garden app.
const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const path = require('path');
const { spawn } = require('child_process');
const tokens = require('../tokens');
const older = require('../older-copy');
const wake = require('../wake');
const listen = require('../listen');

const scratch = path.resolve(__dirname, '..', '..', '..', '.scratch');
const home = () => { fs.mkdirSync(scratch, { recursive: true }); return fs.mkdtempSync(path.join(scratch, 'sns-older-')); };
const sink = () => { const o = { text: '', write: (s) => { o.text += s; } }; return o; };
const TOKEN = 'sns_repo_' + 'a'.repeat(43);
const REPO = 5150;
const OWN = require('../plugin-versions').versionOf(path.join(__dirname, '..', '..', '.claude-plugin', 'plugin.json'));

function connected() {
  const env = { SIPNSHIP_HOME: home(), SIPNSHIP_URL: 'https://sipnship.test' };
  tokens.put({ repoId: REPO, fullName: 'maya/rooftop-garden', token: TOKEN, machine: "Maya's desktop", connectedAt: '2026-11-04T18:00:00Z' }, env);
  return env;
}
const waitFile = (env, name) => path.join(env.SIPNSHIP_HOME, 'wake', name);
const sleeper = () => spawn(process.execPath, ['-e', 'setTimeout(() => {}, 60000)'], { stdio: 'ignore' });
const gone = (pid) => new Promise((resolve) => { const t = setInterval(() => { if (older.pidState(pid) === 'gone') { clearInterval(t); resolve(true); } }, 25); setTimeout(() => { clearInterval(t); resolve(false); }, 5000); });
const eperm = () => { const e = new Error('operation not permitted'); e.code = 'EPERM'; throw e; };
const esrch = () => { const e = new Error('no such process'); e.code = 'ESRCH'; throw e; };

test('older copy: a process this account may not signal is unreachable, never counted as running', () => {
  assert.strictEqual(older.pidState(4242, () => true), 'running');
  assert.strictEqual(older.pidState(4242, eperm), 'unreachable');
  assert.strictEqual(older.pidState(4242, esrch), 'gone');
  assert.strictEqual(older.pidState(undefined), 'gone');
  assert.strictEqual(older.endOlder(4242, eperm), 'stuck');
  assert.strictEqual(older.endOlder(4242, esrch), 'gone');
});

test('older copy: releases compare by their numbers, and one never written down is the oldest', () => {
  assert.strictEqual(older.newer('0.43.187', '0.43.98'), true);
  assert.strictEqual(older.newer('0.43.98', '0.43.187'), false);
  assert.strictEqual(older.newer('0.43.187', '0.43.187'), false);
  assert.strictEqual(older.newer('0.43.1', undefined), true);
});

test('older copy: a connection of an older release is ended by the newer copy, which then starts', async () => {
  const env = connected();
  const child = sleeper();
  try {
    fs.mkdirSync(path.dirname(waitFile(env, 'x')), { recursive: true });
    fs.writeFileSync(waitFile(env, `${REPO}.pid`), String(child.pid));
    fs.writeFileSync(waitFile(env, `${REPO}.release`), '0.1.0');
    const launched = [];
    const r = wake.start({ env, out: sink(), repoOf: () => 'maya/rooftop-garden', rootOf: (d) => d, launch: (x) => launched.push(x), Socket: function Socket() {} });
    assert.strictEqual(r, 'started');
    assert.strictEqual(launched.length, 1);
    assert.strictEqual(await gone(child.pid), true);
  } finally { try { child.kill(); } catch { /* ended */ } }
});

test('older copy: one that never wrote its release down counts as older, and a copy of the same release is left running', async () => {
  const env = connected();
  const child = sleeper();
  try {
    fs.mkdirSync(path.dirname(waitFile(env, 'x')), { recursive: true });
    fs.writeFileSync(waitFile(env, `${REPO}.pid`), String(child.pid));
    fs.writeFileSync(waitFile(env, `${REPO}.release`), OWN);
    const launched = [];
    const args = { env, out: sink(), repoOf: () => 'maya/rooftop-garden', rootOf: (d) => d, launch: (x) => launched.push(x), Socket: function Socket() {} };
    assert.strictEqual(wake.start(args), 'running');
    assert.strictEqual(launched.length, 0);
    assert.strictEqual(older.pidState(child.pid), 'running');
    fs.writeFileSync(waitFile(env, `${REPO}.release`), '');
    assert.strictEqual(wake.start(args), 'started');
  } finally { try { child.kill(); } catch { /* ended */ } }
});

test('older copy: one this account may not end does not keep the newer copy out, and is named with the step that ends it', () => {
  const env = connected();
  const child = sleeper();
  const real = { pidState: older.pidState, endOlder: older.endOlder };
  older.pidState = () => 'unreachable';
  older.endOlder = () => 'stuck';
  try {
    fs.mkdirSync(path.dirname(waitFile(env, 'x')), { recursive: true });
    fs.writeFileSync(waitFile(env, `${REPO}.pid`), String(child.pid));
    const launched = [];
    assert.strictEqual(wake.start({ env, out: sink(), repoOf: () => 'maya/rooftop-garden', rootOf: (d) => d, launch: (x) => launched.push(x), Socket: function Socket() {} }), 'started');
    assert.strictEqual(launched.length, 1);
    const o = sink();
    wake.status({ env, cwd: '.', out: o, repoOf: () => String(REPO) });
    assert.match(o.text, new RegExp(`process ${child.pid}`));
    assert.match(o.text, /cannot read or end/);
    assert.match(o.text, /This account is not allowed to end it/);
    assert.match(o.text, /Task Manager|sudo kill/);
    assert.ok(!/is listening for/.test(o.text), 'a process it cannot reach is not said to be listening');
  } finally { Object.assign(older, real); try { child.kill(); } catch { /* ended */ } }
});

test('older copy: the connection says which release it runs, and keeps it beside its process number', () => {
  const env = connected();
  const plugin = home();
  fs.mkdirSync(path.join(plugin, '.claude-plugin'), { recursive: true });
  fs.writeFileSync(path.join(plugin, '.claude-plugin', 'plugin.json'), JSON.stringify({ version: '0.43.187' }));
  const made = [];
  class Socket { constructor(url, opts) { this.opts = opts; made.push(this); } send() {} close() {} }
  const conn = wake.run({ env, repoId: REPO, root: home(), plugin, Socket, timers: { setTimeout: () => 1, clearTimeout() {}, setInterval: () => 1, clearInterval() {} }, alive: () => true });
  assert.strictEqual(made[0].opts.headers['x-sipnship-release'], '0.43.187');
  assert.strictEqual(fs.readFileSync(waitFile(env, `${REPO}.release`), 'utf8'), '0.43.187');
  conn.stop();
});

test('older copy: a newer listener ends the older one, and names one it may not end on the brief and in status', async () => {
  const env = { SIPNSHIP_HOME: home() };
  listen.writeState({ on: true, roots: {}, can: [] }, env);
  const child = sleeper();
  try {
    fs.writeFileSync(path.join(env.SIPNSHIP_HOME, 'listener.pid'), JSON.stringify({ pid: child.pid, release: '0.1.0' }));
    const out = sink();
    await listen.listen({ env, out, once: true, io: { noJoin: true, noWake: true, noUpdate: true } });
    assert.match(out.text, /Ended the older listener/);
    assert.strictEqual(await gone(child.pid), true);
  } finally { try { child.kill(); } catch { /* ended */ } }

  const other = sleeper();
  try {
    fs.writeFileSync(path.join(env.SIPNSHIP_HOME, 'listener.pid'), JSON.stringify({ pid: other.pid, release: '0.1.0' }));
    const out = sink();
    await listen.listen({ env, out, once: true, io: { noJoin: true, noWake: true, noUpdate: true, endOlder: () => 'stuck' } });
    assert.match(out.text, /still running here \(process \d+, release 0\.1\.0/);
    assert.match(out.text, /not allowed to end it/);
    const b = listen.briefListener(env);
    assert.strictEqual(b.older.pid, other.pid);
    assert.strictEqual(b.older.release, '0.1.0');
    const s = sink();
    listen.status({ env, out: s });
    assert.match(s.text, new RegExp(`process ${other.pid}`));
  } finally { try { other.kill(); } catch { /* ended */ } }
});

test('older copy: started from an elevated window, the listener starts through its own sign-in task at the ordinary level', () => {
  const calls = [];
  const run = (cmd, args) => { calls.push([cmd, ...args].join(' ')); return { status: 0, stdout: '' }; };
  assert.strictEqual(listen.startApart({}, 'cli.js', { elevated: () => true, run, platform: 'win32' }), true);
  assert.deepStrictEqual(calls, ['schtasks /Run /TN SipNShip listener']);
  const made = [];
  const env = { SIPNSHIP_HOME: home() };
  assert.strictEqual(listen.registerTask(true, { cli: 'cli.js', run: (c, a) => { made.push(a.join(' ')); return { status: 0 }; }, platform: 'win32', env }), true);
  assert.match(made[0], /\/RL LIMITED/);
  // The task's own line never names a release (#3459): it starts the launcher, kept outside every release folder.
  assert.ok(!/\d{1,4}\.\d{1,5}\.\d{1,6}/.test(made[0]), 'the registered line holds no release number');
  assert.match(made[0], /listen-launch\.js/);
});
