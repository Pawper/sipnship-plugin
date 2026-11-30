'use strict';
const test = require('node:test');
const assert = require('node:assert');
const { runSessions } = require('../run-sessions');

// A run's report: the drive in the project's checkout and the agent it started for the watering-schedule issue.
const drive = { session: 'drive-1', branch: 'main', issues: [31], worktree: { name: 'garden', path: '/work/garden' } };
const agent = { session: 'agent-1', parent: 'drive-1', branch: 'issue-31', issues: [31], worktree: { name: 'issue-31', path: '/work/issue-31' } };

test('a run agent with no note was started by the run, never by hand in a terminal', () => {
  const [, a] = runSessions([drive, agent]);
  assert.strictEqual(a.startedWith, 'round');
  assert.strictEqual(a.drive, undefined);
});

test('a note the drive left is kept', () => {
  assert.strictEqual(runSessions([{ ...agent, startedWith: 'next' }])[0].startedWith, 'next');
});

test("the run's own session in the main checkout is the drive, a timed run", () => {
  assert.strictEqual(runSessions([drive])[0].drive, 'timed');
  assert.strictEqual(runSessions([{ ...drive, parent: 'drive-0' }])[0].drive, undefined);
  assert.strictEqual(runSessions([{ ...drive, drive: 'open' }])[0].drive, 'open');
});

test('the sessions given are not changed, and none is no sessions', () => {
  const given = [agent];
  runSessions(given);
  assert.strictEqual(given[0].startedWith, undefined);
  assert.deepStrictEqual(runSessions(undefined), []);
});
