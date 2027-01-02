'use strict';
require('./own-temp');
// What a computer restart leaves behind (#7283), on Maya's rooftop-garden app: process numbers kept on disk that the
// system has since given to other programs. A restart is stood in for by dating the marks before the computer started.
const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawn } = require('child_process');
const tokens = require('../tokens');
const older = require('../older-copy');
const wake = require('../wake');
const listen = require('../listen');
const stopped = require('../listen-stopped');
const { takeLock } = require('../wake-tick');
const { lockPath, takeOverLost } = require('../wake-lock');

const scratch = path.resolve(__dirname, '..', '..', '..', '.scratch');
const folder = () => { fs.mkdirSync(scratch, { recursive: true }); return fs.mkdtempSync(path.join(scratch, 'sns-restart-')); };
const sink = () => { const o = { text: '', write: (s) => { o.text += s; } }; return o; };
const REPO = 5150;
const OWN = require('../plugin-versions').versionOf(path.join(__dirname, '..', '..', '.claude-plugin', 'plugin.json'));
const other = () => spawn(process.execPath, ['-e', 'setTimeout(() => {}, 60000)'], { stdio: 'ignore' });
const beforeStart = () => new Date(Date.now() - os.uptime() * 1000 - 3600000);
const date = (f, t) => fs.utimesSync(f, t, t);

/** Maya's computer just after it started: the listener on, and the marks a restart left, naming `pid`. */
function restarted(pid, release = OWN) {
  const env = { SIPNSHIP_HOME: folder(), SIPNSHIP_URL: 'https://sipnship.test' };
  const root = folder();
  tokens.put({ repoId: REPO, fullName: 'maya/rooftop-garden', token: 'sns_repo_' + 'a'.repeat(43), machine: "Maya's desktop", connectedAt: '2026-11-04T18:00:00Z' }, env);
  listen.writeState({ on: true, roots: { [REPO]: root }, can: [] }, env);
  const mark = path.join(env.SIPNSHIP_HOME, 'wake', `${REPO}.pid`);
  fs.mkdirSync(path.dirname(mark), { recursive: true });
  fs.writeFileSync(mark, String(pid));
  fs.writeFileSync(path.join(path.dirname(mark), `${REPO}.release`), release);
  date(mark, beforeStart());
  const listener = path.join(env.SIPNSHIP_HOME, 'listener.pid');
  fs.writeFileSync(listener, JSON.stringify({ pid, release }));
  date(listener, beforeStart());
  return { env, root, mark };
}
const startAll = (env, launched) => wake.startAll({ env, out: sink(), launch: (x) => launched.push(x), Socket: function Socket() {} });

test('after a restart: the listener starts the project connection though another program holds its old number', () => {
  const child = other();
  try {
    const { env, root } = restarted(child.pid);
    const launched = [];
    assert.deepStrictEqual(startAll(env, launched), ['started']);
    assert.strictEqual(launched[0].repoId, REPO);
    assert.strictEqual(path.resolve(launched[0].root), path.resolve(wake.mainRoot(root)));
    assert.strictEqual(older.pidState(child.pid), 'running', 'the other program is left alone');
  } finally { child.kill(); }
});

test('after a restart: a newer release never ends the program that took an old number', async () => {
  const child = other();
  try {
    const { env } = restarted(child.pid, '0.1.0');
    const ended = [];
    await listen.listen({ env, out: sink(), once: true, io: { noJoin: true, noWake: true, noUpdate: true, selfCheck: () => undefined, endOlder: (p) => { ended.push(p); return 'ended'; } } });
    assert.deepStrictEqual(ended, []);
    assert.deepStrictEqual(startAll(env, []), ['started']);
    assert.strictEqual(older.pidState(child.pid), 'running');
  } finally { child.kill(); }
});

test('after a restart: a listener that did not start at sign-in is started again', () => {
  const child = other();
  try {
    const { env } = restarted(child.pid);
    const started = [];
    assert.strictEqual(stopped.heal({ env, start: (e) => { started.push(e); return true; }, fix: () => false }), true);
    assert.strictEqual(started.length, 1);
  } finally { child.kill(); }
});

test('after a restart: a look cut off by it holds no later look back, and is said as lost', () => {
  const root = folder();
  const lock = lockPath(root);
  const write = () => { fs.mkdirSync(path.dirname(lock), { recursive: true }); fs.writeFileSync(lock, JSON.stringify({ pid: 4242, at: new Date(Date.now() - 5 * 60000).toISOString() })); };
  const uptime = os.uptime;
  os.uptime = () => 60; // started a minute ago, after the lock was taken
  try {
    write();
    assert.strictEqual(takeLock(lock, Date.now(), () => true), true);
    write();
    assert.strictEqual(takeOverLost(root, () => 'running').fact.failed, true);
    assert.strictEqual(fs.existsSync(lock), false);
  } finally { os.uptime = uptime; }
});

test('after a restart: an older copy noted before it is not named as still running', () => {
  const env = { SIPNSHIP_HOME: folder() };
  older.remember({ kind: 'listener', pid: process.pid }, env, beforeStart().getTime());
  assert.deepStrictEqual(older.stuck(env), []);
});

test('after a restart: a mark gone quiet is trusted only while Node holds the number', () => {
  const { mark } = restarted(process.pid);
  const now = Date.now();
  date(mark, new Date(now - 20 * 60000));
  const ask = (name) => older.stillOurs(process.pid, mark, { now, uptime: 3600, image: () => name });
  assert.strictEqual(ask('node.exe'), true, 'a computer that slept keeps its connection');
  assert.strictEqual(ask(undefined), true);
  assert.strictEqual(ask('svchost.exe'), false);
  older.touchMark(mark);
  assert.strictEqual(older.stillOurs(process.pid, mark, { image: () => 'svchost.exe' }), true);
  assert.match(String(older.imageOf(process.pid)), /node/i);
});
