'use strict';
require('./own-temp');
// The listener is never a child of the agent app (#7361), on Maya's rooftop-garden app's machine.
const test = require('node:test');
const assert = require('node:assert');
const listen = require('../listen');

test('from an ordinary window on Windows, the listener starts through its own sign-in task, so restarting the app does not end it', () => {
  const calls = [];
  const run = (cmd, args) => { calls.push([cmd, ...args].join(' ')); return { status: 0, stdout: '' }; };
  assert.strictEqual(listen.startApart({ SIPNSHIP_HOME: 'no-such-home' }, 'cli.js', { elevated: () => false, run, platform: 'win32' }), true);
  assert.deepStrictEqual(calls, ['schtasks /Run /TN SipNShip listener']);
});
