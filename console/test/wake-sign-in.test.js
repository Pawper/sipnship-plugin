'use strict';
require('./own-temp');
// The agent's sign-in is read before a look starts (#7378, specs/030-plugin-wake), on Maya's laptop.
const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { runTick } = require('../wake-tick');
const { signInState } = require('../claude-code');

const NOW = Date.parse('2027-01-01T20:00:00Z');
const home = () => fs.mkdtempSync(path.join(os.tmpdir(), 'sns-signin-'));
const said = (o) => JSON.stringify({ email: 'maya@example.com', ...o });

test('signed out is read from the status, and a login past its time limit counts as signed out', () => {
  assert.strictEqual(signInState(said({ loggedIn: false }), NOW), 'out');
  assert.strictEqual(signInState(said({ loggedIn: true, loginExpiresAt: '2026-12-29T00:00:00Z' }), NOW), 'out');
  assert.strictEqual(signInState(said({ loggedIn: true, loginExpiresAt: '2027-02-01T00:00:00Z' }), NOW), 'in');
  assert.strictEqual(signInState(said({ loggedIn: true }), NOW), 'in');
  assert.strictEqual(signInState("error: unknown command 'auth'", NOW), undefined);
});

const look = async (auth, check) => {
  const calls = [];
  const run = async (cmd, args) => {
    calls.push([cmd, ...args].join(' '));
    if (cmd === 'claude') return args[0] === 'auth' ? { status: auth.loggedIn ? 0 : 1, stdout: said(auth) } : { status: 0, stdout: 'done\n' };
    return { status: 0, stdout: cmd === 'sh' ? check : '' };
  };
  const result = await runTick({ root: home(), plugin: '/plugin', run, checkSignIn: true, press: true });
  return { result, calls };
};

test('signed out starts no agent, says so by name, and keeps no account detail', async () => {
  const { result, calls } = await look({ loggedIn: false }, 'start: 1 goal\n');
  assert.deepStrictEqual([result.signedOut, result.failed, result.model], [true, true, false]);
  assert.ok(!calls.some((c) => c.startsWith('claude -p')));
  assert.ok(calls.some((c) => c.includes('wake-passed.sh signed-out')));
  assert.ok(!JSON.stringify(result).includes('maya@example.com'));
});

test('signed out with nothing to start still says signed out, so the row stays', async () => {
  const { result } = await look({ loggedIn: false }, 'nothing: nothing is approved\n');
  assert.strictEqual(result.signedOut, true);
});

test('signed in again, a look is an ordinary one, which clears the row', async () => {
  const quiet = await look({ loggedIn: true }, 'nothing: nothing is approved\n');
  assert.ok(!quiet.result.failed);
  const busy = await look({ loggedIn: true }, 'start: 1 request\n');
  assert.ok(!busy.result.failed);
  assert.ok(busy.calls.some((c) => c.startsWith('claude -p')));
});
