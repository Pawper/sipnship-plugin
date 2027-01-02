'use strict';
require('./own-temp');
// A coding agent signed out on the builder's computer (#3466, specs/030-plugin-wake).
const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const path = require('path');
const { runTick, ticker, signedOutOf, SIGNED_OUT_RETRY_MS } = require('../wake-tick');

const scratch = path.resolve(__dirname, '..', '..', '..', '.scratch');
const home = () => { fs.mkdirSync(scratch, { recursive: true }); return fs.mkdtempSync(path.join(scratch, 'sns-signedout-')); };
const settle = () => new Promise((r) => setImmediate(r));
const EXPIRED = 'API Error: 401 OAuth session expired. Please run /login\n';

test('signed out is told apart from every other failure, by the agent words and a failing exit', () => {
  assert.strictEqual(signedOutOf(EXPIRED, 1), true);
  assert.strictEqual(signedOutOf('Not logged in. Please run /login', 1), true);
  assert.strictEqual(signedOutOf('Failed to authenticate: this login reached its time limit and cannot be renewed. Run `claude auth login` to sign in again', 1), true);
  assert.strictEqual(signedOutOf(EXPIRED, 0), false);
  assert.strictEqual(signedOutOf('the drive ran out of time', 1), false);
  assert.strictEqual(signedOutOf('', -1), false);
});

test('signed out look says so in the agent name and keeps the answer', async () => {
  const run = async (cmd) => (cmd === 'sh' ? { status: 0, stdout: 'start: 1 goal\n' } : cmd === 'claude' ? { status: 1, stdout: EXPIRED } : { status: 0, stdout: '' });
  const root = home();
  const r = await runTick({ root, plugin: '/plugin', run });
  assert.strictEqual(r.failed, true);
  assert.strictEqual(r.signedOut, true);
  assert.strictEqual(r.agent, 'Claude Code');
  assert.ok(fs.readdirSync(path.join(root, '.scratch', 'drive', 'look-answers')).length === 1);
});

test('signed out look is reported once as a signed out failure and is not run again at once', async () => {
  const facts = [];
  let looks = 0;
  let at = 1000;
  const t = ticker({ tick: async () => { looks += 1; return { failed: true, signedOut: true, agent: 'Claude Code', outcome: 'signed out' }; }, report: (f) => facts.push(f), now: () => at });
  await t.wake();
  assert.deepStrictEqual(facts.filter((f) => f.failed), [{ failed: true, signedOut: true, agent: 'Claude Code' }]);
  // A wake that came during the look waits; the heartbeat does not run it again until the retry gap has passed.
  t.pending = true;
  await t.retry();
  await settle();
  assert.strictEqual(looks, 1);
  at += SIGNED_OUT_RETRY_MS + 1;
  await t.retry();
  assert.strictEqual(looks, 2);
});

test('signed out clears on the next look that ends well', async () => {
  const facts = [];
  let signedOut = true;
  const t = ticker({ tick: async () => (signedOut ? { failed: true, signedOut: true, agent: 'Claude Code' } : { outcome: 'started', model: true }), report: (f) => facts.push(f) });
  await t.wake();
  signedOut = false;
  await t.wake();
  assert.deepStrictEqual(facts.filter((f) => f.failed || f.done), [{ failed: true, signedOut: true, agent: 'Claude Code' }, { done: true }]);
});
