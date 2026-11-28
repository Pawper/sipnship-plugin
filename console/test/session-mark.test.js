'use strict';
const test = require('node:test');
const assert = require('node:assert');
const send = require('../brief-send');
const report = require('../refusal-report');
const { markOf, markSessions } = require('../session-mark');
const { project, envFor, fake, NOW } = require('./refusal-helpers');

// The rooftop-garden app's machine: two sessions, the first of which started an agent of its own.
const STARTED = '2026-11-02T16:00:00.000Z';
const tree = (name) => ({ name, path: `/work/rooftop-garden/${name}` });
const SESSIONS = [
  { session: 'sess-maya-1', started: STARTED, issues: [208], worktree: tree('frost-alerts') },
  { session: 'agent-b7c2d1', parent: 'sess-maya-1', started: STARTED, issues: [214], worktree: tree('issue-214') },
  { session: 'sess-maya-2', started: STARTED, issues: [220], worktree: tree('watering-log') },
];

test('a session is marked with the key its own refusal reports carry', () => {
  assert.strictEqual(markOf(SESSIONS[0], 42), report.sessionKey('sess-maya-1', 42));
  assert.match(markOf(SESSIONS[0], 42), /^[0-9a-f]{16}$/);
});

test('an agent started inside a session carries its own mark, the id its refusals are logged under', () => {
  assert.strictEqual(markOf(SESSIONS[1], 42), report.sessionKey('sess-maya-1/b7c2d1', 42));
  assert.notStrictEqual(markOf(SESSIONS[1], 42), markOf(SESSIONS[0], 42));
});

test('a refusal logged under SESSION/AGENT carries the agent mark, one under the session the session mark, an old line the session mark', () => {
  const ids = ['sess-maya-1/b7c2d1', 'sess-maya-1', 'sess-maya-2'];
  const at = ['2026-11-02T16:01:00Z', '2026-11-02T16:02:00Z', '2026-11-02T16:03:00Z'];
  const hooks = ids.map((s, i) => `${at[i]}\tnever-delete\t${s}\t${at[i]}-${i + 1}`).join('\n');
  const resolved = ids.map((s, i) => `${at[i]}\t${at[i]}-${i + 1}\tnever-delete\t${s}\tfollowed\t5\t1`).join('\n');
  const out = report.reportsFrom(hooks, resolved, { repoId: 42, now: Date.parse('2026-11-02T17:00:00Z') });
  assert.deepStrictEqual(out.map((r) => r.session), [markOf(SESSIONS[1], 42), markOf(SESSIONS[0], 42), markOf(SESSIONS[2], 42)]);
});

test('the mark is never the session id, and differs by repository', () => {
  const body = markSessions({ sessions: SESSIONS.map((s) => ({ ...s })) }, 42, {});
  assert.ok(!JSON.stringify(body.sessions.map((s) => s.mark)).includes('sess-maya'));
  assert.notStrictEqual(markOf(SESSIONS[0], 42), markOf(SESSIONS[0], 43));
});

test('nothing is marked while the reports are off, or with no session or repository', () => {
  assert.strictEqual(markSessions({ sessions: [{ ...SESSIONS[0] }] }, 42, { HOOK_LOG: '0' }).sessions[0].mark, undefined);
  assert.strictEqual(markOf({ started: STARTED }, 42), undefined);
  assert.strictEqual(markOf(SESSIONS[0], undefined), undefined);
  assert.deepStrictEqual(markSessions({ cards: [] }, 42, {}), { cards: [] });
});

test('the brief carries each agent\'s mark beside the reports, so the two match by equality', async () => {
  const f = await fake([{ status: 204 }]);
  try {
    const root = project();
    const env = envFor(f.url);
    await send.sendBrief({ text: 'Session brief.\nMain: ok\n', session: 'next', repo: 'acme/garden', env, now: new Date(NOW), root, sessions: SESSIONS });
    const body = JSON.parse(f.seen[0].body);
    const marks = body.sessions.map((s) => s.mark);
    assert.deepStrictEqual(marks, [report.sessionKey('sess-maya-1', 42), report.sessionKey('sess-maya-1/b7c2d1', 42), report.sessionKey('sess-maya-2', 42)]);
    const keys = new Set(body.refusals.map((r) => r.session));
    assert.ok(keys.has(marks[0]) && keys.has(marks[2]));
    // what the service already saw of each session is unchanged
    assert.deepStrictEqual(body.sessions.map((s) => s.session), SESSIONS.map((s) => s.session));
  } finally { f.server.close(); }
});
