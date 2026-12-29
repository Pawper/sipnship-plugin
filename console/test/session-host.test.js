'use strict';
require('./own-temp');
const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { hostSessions, markHost } = require('../session-host');

test('hostSessions reads SESSION-ID, APP-SESSION-ID and SCHEDULED, blank rows and a missing file left out', () => {
  const home = fs.mkdtempSync(path.join(os.tmpdir(), 'sns-hostfn-'));
  const file = path.join(home, 'host-sessions.tsv');
  fs.writeFileSync(file, 'sess-1\tlocal_abc\t0\n\nsess-2\tlocal_def\t1\n');
  const got = hostSessions(file);
  assert.deepStrictEqual(got.get('sess-1'), { appSession: 'local_abc', scheduled: false });
  assert.deepStrictEqual(got.get('sess-2'), { appSession: 'local_def', scheduled: true });
  assert.deepStrictEqual(hostSessions(path.join(home, 'none.tsv')), new Map());
});

test('markHost sends the app id and marks a timed run, but never for an agent a session started', () => {
  const hosts = new Map([['sess-1', { appSession: 'local_9a1c', scheduled: true }]]);
  const s = { session: 'sess-1' };
  markHost(s, hosts, false);
  assert.strictEqual(s.appSession, 'local_9a1c');
  assert.strictEqual(s.drive, 'timed');

  const agent = { session: 'sess-1' };
  markHost(agent, hosts, true);
  assert.strictEqual(agent.appSession, undefined, 'an agent a session started has no app id of its own');
  assert.strictEqual(agent.drive, undefined);
});

test('markHost never marks an agent a round started as the coordinator', () => {
  const s = { session: 'sess-2', startedWith: 'round' };
  markHost(s, new Map(), false);
  assert.strictEqual(s.drive, undefined, 'the round note names the agent a round started, not the session that planned it');

  const timed = { session: 'sess-3', startedWith: 'round' };
  markHost(timed, new Map([['sess-3', { appSession: '', scheduled: true }]]), false);
  assert.strictEqual(timed.drive, 'timed', 'a scheduled run is still the timed drive');
});
