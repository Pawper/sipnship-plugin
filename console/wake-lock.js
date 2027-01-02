'use strict';
// The project's own lock (.scratch/drive/wake.lock, wake-tick.js's takeLock), read as data by a process that
// did not take it: so a restart for a newer release can tell a look in progress from one left behind, and a
// lost look (its own process gone, taking its bookkeeping with it) can be found and said (#3492). Kept apart
// from wake.js so neither file grows past its own limit for one change (the hotspots check).
const fs = require('fs');
const path = require('path');
const { LOCK_STALE_MS } = require('./wake-tick');
const { beforeBoot } = require('./older-copy');

/** Where the project's own lock lives. */
function lockPath(root) { return path.join(root, '.scratch', 'drive', 'wake.lock'); }

/** The lock's own body, or undefined when there is none or it cannot be read. */
function readLock(root) {
  try { return JSON.parse(fs.readFileSync(lockPath(root), 'utf8')); } catch { return undefined; }
}

/**
 * Whether a live look holds the project's lock right now, for the given pid: a restart for a newer release
 * must wait for that look to finish rather than ending the process mid-look, the same rule the connection's
 * own quiet-moment check (wake.js's checkRelease) already keeps for itself. A lock older than the stale
 * window is not counted as held, the same rule takeLock uses to take one over that was left behind.
 */
function lockedBy(root, pid, now = Date.now()) {
  const held = readLock(root);
  if (!held || held.pid !== pid) return false;
  const at = Date.parse(held.at || '');
  return !Number.isNaN(at) && now - at < LOCK_STALE_MS;
}

/**
 * A lock naming a process that no longer exists, or one taken before this computer last started: the look it held was lost when that process ended, with no
 * "look ended" line ever written and no answer kept for it. Clears the lock, so it never holds a project's
 * later looks back, and returns the wake log's own words and the fact to tell the service; undefined when
 * the lock is fine (there is none, it is this very process's own, or its process is still there).
 * `pidState` is handed in (wake-tick's `older.pidState`) so this file never reaches for the system itself.
 */
function takeOverLost(root, pidState, now = Date.now()) {
  const held = readLock(root);
  if (!held || !held.pid || held.pid === process.pid || (pidState(held.pid) !== 'gone' && !beforeBoot(Date.parse(held.at), now))) return undefined;
  try { fs.rmSync(lockPath(root), { force: true }); } catch { /* the next look's own takeLock clears it anyway */ }
  return {
    note: `look ended: lost, the process that held it ended at about ${new Date(now).toISOString()}`,
    fact: { failed: true, why: 'the process running it ended without finishing' },
  };
}

module.exports = { lockPath, readLock, lockedBy, takeOverLost };
