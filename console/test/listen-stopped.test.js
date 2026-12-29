'use strict';
require('./own-temp');
// A listener that is on but not running is said so and started again (#6687), and a window that cannot be shown is
// said as that, never as a No.
const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const os = require('os');
const path = require('path');
const listen = require('../listen');
const stopped = require('../listen-stopped');
const tokens = require('../tokens');
const { askResult, noWindowWhy } = require('../ask-window');

const TOKEN = 'sns_repo_' + 'a'.repeat(43);
const NOW = Date.parse('2026-11-02T22:00:00Z');
const home = () => fs.mkdtempSync(path.join(os.tmpdir(), 'sipnship-stopped-'));
const env = () => {
  const e = { SIPNSHIP_HOME: home() };
  tokens.put({ repoId: 4242, fullName: 'maya/rooftop-garden', token: TOKEN, machine: 'maya-desktop' }, e);
  return e;
};
const sink = () => { const o = { text: '', write: (s) => { o.text += s; } }; return o; };
const ago = (ms) => new Date(NOW - ms).toISOString();
const oldLine = 'Task To Run: "C:\\node.exe" "C:\\cache\\sipnship\\0.43.112\\console\\cli.js" listen\r\n';
const run = () => ({ status: 0, stdout: oldLine });

test('the brief says on but not running, never that nothing was asked', () => {
  const e = env();
  listen.writeState({ on: true, roots: { 4242: 'x' }, can: ['deploy'], aliveAt: ago(3600000) }, e);
  const said = listen.briefAsk('maya/rooftop-garden', e, NOW);
  assert.strictEqual(said.window, 'stopped');
  assert.ok(said.why);
  listen.writeState({ on: true, roots: { 4242: 'x' }, can: ['deploy'], aliveAt: ago(1000) }, e);
  assert.strictEqual(listen.briefAsk('maya/rooftop-garden', e, NOW), undefined);
});

test('a stopped listener is put right and started once, not at every brief, and never beside one that runs', () => {
  const e = env();
  listen.writeState({ on: true, roots: { 4242: 'x' }, can: [], aliveAt: ago(3600000) }, e);
  let fixed = 0;
  let started = 0;
  const go = (over) => stopped.heal({ env: e, now: NOW, fix: () => { fixed += 1; }, start: () => { started += 1; return true; }, runs: () => false, ...over });
  assert.strictEqual(go({ runs: () => true }), false);
  assert.strictEqual(go(), true);
  assert.strictEqual(go({ now: NOW + 60000 }), false);
  assert.deepStrictEqual([fixed, started], [1, 1]);
  listen.writeState({ on: false, roots: { 4242: 'x' }, can: [] }, e);
  assert.strictEqual(go({ now: NOW + 3600000 }), false);
});

test('a test run never starts a real listener', () => {
  const e = env();
  listen.writeState({ on: true, roots: { 4242: 'x' }, can: [], aliveAt: ago(3600000) }, e);
  assert.strictEqual(stopped.heal({ env: e, now: NOW, runs: () => false }), false);
});

test('the status line reads the task\'s own action, and says when its release is gone', () => {
  assert.strictEqual(stopped.taskLine({ dir: __dirname, run, platform: 'win32' }), 'The sign-in task starts release 0.43.112, which is no longer on this computer.');
  assert.match(stopped.why({ run, platform: 'win32' }), /no longer there/);
});

test('a session says why it cannot show a window', () => {
  const at = (e, cwd = '/maya/rooftop-garden', platform = 'win32') => noWindowWhy(e, cwd, platform, '/plugin');
  const quiet = (f) => {
    const kept = ['NODE_TEST_CONTEXT', 'NODE_ENV', 'VITEST'].map((k) => [k, process.env[k]]);
    for (const [k] of kept) delete process.env[k];
    try { return f(); } finally { for (const [k, v] of kept) if (v !== undefined) process.env[k] = v; }
  };
  quiet(() => {
    assert.strictEqual(at({}), null);
    assert.match(at({ CI: 'true' }), /build run/);
    assert.match(at({ SSH_TTY: '1' }), /another computer/);
    assert.match(at({}, '/maya/.claude/worktrees/a'), /side copy/);
    assert.match(at({}, '/maya', 'linux'), /no screen/);
  });
});

test('a window that cannot be drawn is failed, one nobody answers is closed, and neither is a No', async () => {
  const shown = (r) => askResult({ screen: true, platform: 'win32', env: {}, run: () => r });
  assert.strictEqual(shown({ status: 0, stdout: 'Yes\n' }), 'yes');
  assert.strictEqual(shown({ status: 0, stdout: 'No\n' }), 'no');
  assert.strictEqual(shown({ status: -1, stdout: '', code: 'ETIMEDOUT' }), 'closed');
  assert.ok(shown({ status: 1, stdout: '' }).failed);
  const e = env();
  assert.strictEqual(await listen.offerOn({ env: e, out: sink(), repo: 'maya/rooftop-garden', now: () => NOW, window: () => ({ failed: 'this computer could not draw the window' }) }), false);
  assert.deepStrictEqual(listen.askOf(4242, e, NOW), { window: 'failed', at: new Date(NOW).toISOString(), why: 'this computer could not draw the window' });
});
