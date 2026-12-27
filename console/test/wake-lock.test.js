'use strict';
require('./own-temp');
// The project's own lock, read by a process that did not take it (#3492, specs/030-plugin-wake): whether a
// look it names is still in progress, and whether it names a process that has gone, taking the look with it.
const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const path = require('path');
const { lockPath, readLock, lockedBy, takeOverLost } = require('../wake-lock');

const scratch = path.resolve(__dirname, '..', '..', '..', '.scratch');
const home = () => { fs.mkdirSync(scratch, { recursive: true }); return fs.mkdtempSync(path.join(scratch, 'sns-wakelock-')); };
const write = (root, body) => { const f = lockPath(root); fs.mkdirSync(path.dirname(f), { recursive: true }); fs.writeFileSync(f, JSON.stringify(body)); return f; };

test('readLock: the lock\'s own body, or nothing when there is none or it cannot be read', () => {
  const root = home();
  assert.strictEqual(readLock(root), undefined);
  write(root, { pid: 4242, at: '2026-11-30T17:24:06.000Z' });
  assert.deepStrictEqual(readLock(root), { pid: 4242, at: '2026-11-30T17:24:06.000Z' });
});

test('lockedBy: only a live, fresh lock naming that very pid counts as held', () => {
  const root = home();
  assert.strictEqual(lockedBy(root, 4242), false, 'no lock at all');
  const now = Date.parse('2026-11-30T17:30:00.000Z');
  write(root, { pid: 4242, at: new Date(now - 60000).toISOString() });
  assert.strictEqual(lockedBy(root, 4242, now), true);
  assert.strictEqual(lockedBy(root, 9999, now), false, 'a different pid holds nothing of this one\'s');
  write(root, { pid: 4242, at: 'not a date' });
  assert.strictEqual(lockedBy(root, 4242, now), false, 'an unreadable time is never counted as held');
  write(root, { pid: 4242, at: new Date(now - 2 * 60 * 60000).toISOString() });
  assert.strictEqual(lockedBy(root, 4242, now), false, 'a lock past the stale window is left behind, not held');
});

test('takeOverLost: nothing to recover with no lock, this very process\'s own, or a process still there', () => {
  const root = home();
  assert.strictEqual(takeOverLost(root, () => 'running'), undefined, 'no lock at all');
  write(root, { pid: process.pid, at: new Date().toISOString() });
  assert.strictEqual(takeOverLost(root, () => 'gone'), undefined, 'never its own process, even if asked');
  write(root, { pid: 4242, at: new Date().toISOString() });
  assert.strictEqual(takeOverLost(root, () => 'running'), undefined, 'the process is still there: nothing lost');
  assert.strictEqual(takeOverLost(root, () => 'unreachable'), undefined, 'unreachable is never read as gone (#3390)');
  assert.strictEqual(fs.existsSync(lockPath(root)), true, 'a lock that is fine is left alone');
});

test('takeOverLost: a lock naming a gone process is cleared, with the log line and the fact to tell the service', () => {
  const root = home();
  write(root, { pid: 4242, at: '2026-11-30T17:24:06.000Z' });
  const now = Date.parse('2026-11-30T17:26:00.000Z');
  const found = takeOverLost(root, () => 'gone', now);
  assert.strictEqual(fs.existsSync(lockPath(root)), false, 'the stale lock is cleared');
  assert.strictEqual(found.note, `look ended: lost, the process that held it ended at about ${new Date(now).toISOString()}`);
  assert.deepStrictEqual(found.fact, { failed: true, why: 'the process running it ended without finishing' });
});
