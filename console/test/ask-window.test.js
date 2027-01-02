'use strict';
require('./own-temp');
const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { askWindow, rawRaiseRefusal, hasScreen, windowCommand, titleFor, SENTENCE } = require('../ask-window');
const tokens = require('../tokens');
const listen = require('../listen');

const T = 'sns_repo_' + 'Q'.repeat(43);
const sink = () => { const s = { text: '', write: (t) => { s.text += t; } }; return s; };

test('the window asks the listener question with Yes and No, and No is the default button', () => {
  const win = windowCommand(titleFor("Maya's desktop"), SENTENCE, 'win32');
  const script = win.args[win.args.length - 1];
  assert.match(script, /YesNo/);
  assert.match(script, /Button2/);
  assert.match(script, /SipNShip: may Maya''s desktop carry out what you ask\?/);
  assert.match(script, /It only does what you approve there, one thing at a time/);
  const mac = windowCommand('t', 's', 'darwin');
  assert.match(mac.args[1], /default button "No"/);
  assert.strictEqual(windowCommand('t', 's', 'linux'), null);
});

test('only a Yes pressed in the window is a yes', () => {
  const answer = (stdout, status = 0) => askWindow({ machine: 'x', screen: true, platform: 'win32', run: () => ({ status, stdout }) });
  assert.strictEqual(answer('Yes\n'), true);
  assert.strictEqual(answer('No\n'), false);
  assert.strictEqual(answer(''), false);
  assert.strictEqual(answer('Yes', 1), false);
  assert.strictEqual(askWindow({ screen: true, platform: 'win32', run: () => { throw new Error('no window tool'); } }), false);
});

test('with no screen nothing is asked and the answer is No', () => {
  let asked = false;
  const run = () => { asked = true; return { status: 0, stdout: 'Yes' }; };
  assert.strictEqual(askWindow({ env: { SSH_CONNECTION: '1 2 3 4' }, platform: 'win32', run }), false);
  assert.strictEqual(askWindow({ env: {}, platform: 'linux', run }), false);
  assert.strictEqual(asked, false);
  assert.strictEqual(hasScreen({ SSH_TTY: '/dev/pts/0' }, 'darwin'), false);
  assert.strictEqual(hasScreen({}, 'win32'), true);
});

test('the connect question and listen on turn the listener on only after a Yes in the window', async () => {
  const scratch = path.resolve(__dirname, '..', '..', '..', '.scratch');
  fs.mkdirSync(scratch, { recursive: true });
  const env = { SIPNSHIP_HOME: fs.mkdtempSync(path.join(scratch, 'sns-window-')) };
  try {
    tokens.put({ repoId: 42, fullName: 'maya/rooftop-garden', token: T, machine: "Maya's desktop" }, env);
    const out = sink();
    let seen;
    // A folder with no remote of its own, where the named repository is taken to be the one that is meant (#7093).
    const cwd = fs.mkdtempSync(path.join(os.tmpdir(), 'sns-garden-'));
    assert.strictEqual(await listen.offerOn({ env, out, cwd, repo: 'maya/rooftop-garden', window: (o) => { seen = o.machine; return false; } }), false);
    assert.strictEqual(seen, "Maya's desktop");
    assert.strictEqual(listen.readState(env).on, false);
    assert.strictEqual(await listen.offerOn({ env, out, repo: 'maya/rooftop-garden', cwd, register: () => false, window: () => true }), true);
    assert.strictEqual(listen.readState(env).on, true);
  } finally {
    fs.rmSync(env.SIPNSHIP_HOME, { recursive: true, force: true });
  }
});

test('the sentence says SipNShip is asking, where the dashboard is, and how to change the answer', () => {
  assert.match(SENTENCE, /^SipNShip wants to know:/);
  assert.match(SENTENCE, /sipnship\.dev/);
  assert.match(SENTENCE, /listener off/);
  assert.doesNotMatch(SENTENCE, /npx/);
  assert.match(titleFor('desk'), /^SipNShip: may desk carry out what you ask\?$/);
});

test('the real window is never raised from a test run or a worktree', () => {
  // This very run is a test run: the real raise must refuse, with no stand-in, even with a screen.
  assert.strictEqual(rawRaiseRefusal({}, '/home/maya/rooftop-garden', '/home/maya/plugin'), 'test');
  assert.strictEqual(askWindow({ machine: 'desk', screen: true, platform: 'win32', env: {} }), false);
  const clean = { NODE_TEST_CONTEXT: '', VITEST: '', JEST_WORKER_ID: '', NODE_ENV: '' };
  const saved = {};
  for (const k of Object.keys(clean)) { saved[k] = process.env[k]; delete process.env[k]; }
  try {
    assert.strictEqual(rawRaiseRefusal({}, 'C:\\Users\\Maya\\Documents\\GitHub\\worktrees\\garden\\x', 'C:\\plugin'), 'worktree');
    assert.strictEqual(rawRaiseRefusal({}, 'C:/repo/.claude/worktrees/agent-1', 'C:/plugin'), 'worktree');
    assert.strictEqual(rawRaiseRefusal({}, 'C:/Users/Maya/garden', 'C:/Users/Maya/plugin'), null);
  } finally {
    for (const [k, v] of Object.entries(saved)) if (v !== undefined) process.env[k] = v;
  }
});
