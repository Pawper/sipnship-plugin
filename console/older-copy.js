'use strict';
// An older copy of the listener or the wake connection that is still running (#3390). A program keeps running the
// release it was started from, and one older than the listener's self-move never moves, so the newer copy ends it
// where the machine allows, and where it does not, says so in plain words with the one step that ends it. What is
// running is read by asking the system about the process, never from "it could not be signalled": a process the
// account may not signal is named as one it cannot reach, not counted as fine.
const fs = require('fs');
const path = require('path');
const tokens = require('./tokens');

/** 'running' (it can be signalled), 'gone', or 'unreachable' (it exists, but this account may not signal it). */
function pidState(pid, kill = process.kill.bind(process)) {
  if (!Number.isInteger(pid) || pid <= 0) return 'gone';
  try { kill(pid, 0); return 'running'; } catch (e) { return e && e.code === 'EPERM' ? 'unreachable' : 'gone'; }
}

const parts = (v) => String(v).split('.').map(Number);
/** Whether release a is newer than b; one not named (a copy from before releases were written down) is the oldest. */
function newer(a, b) {
  if (!a) return false;
  if (!b) return true;
  const x = parts(a), y = parts(b);
  for (let i = 0; i < 3; i++) if (x[i] !== y[i]) return x[i] > y[i];
  return false;
}

/** Ends the older copy: 'ended', 'gone', or 'stuck' when this account is not allowed to. */
function endOlder(pid, kill = process.kill.bind(process)) {
  if (pidState(pid, kill) === 'gone') return 'gone';
  try { kill(pid); return 'ended'; } catch (e) { return e && e.code === 'ESRCH' ? 'gone' : 'stuck'; }
}

const file = (env = process.env) => path.join(tokens.home(env), 'older.json');
function read(env = process.env) {
  try { const a = JSON.parse(fs.readFileSync(file(env), 'utf8')); return Array.isArray(a) ? a : []; } catch { return []; }
}
function write(list, env = process.env) {
  try { fs.mkdirSync(tokens.home(env), { recursive: true, mode: 0o700 }); fs.writeFileSync(file(env), JSON.stringify(list, null, 2) + '\n'); } catch { /* said again at the next start */ }
}

/** Remembers a copy that could not be ended, with when it was first found; keeps the first time for the same process. */
function remember({ kind, pid, release, repoId }, env = process.env, now = Date.now(), live = pidState) {
  const list = read(env).filter((x) => live(x.pid) !== 'gone');
  if (!list.some((x) => x.pid === pid)) list.push({ kind, pid, ...(release ? { release } : {}), ...(repoId ? { repoId } : {}), since: new Date(now).toISOString() });
  write(list, env);
}

/** The copies still running that could not be ended; those that have gone are forgotten as they are read. */
function stuck(env = process.env, live = pidState) {
  const all = read(env);
  const still = all.filter((x) => live(x.pid) !== 'gone');
  if (still.length !== all.length) write(still, env);
  return still;
}

/** The one step that ends a process this account may not signal, as the machine's own system words it. */
function stepToEnd(pid, platform = process.platform) {
  return platform === 'win32'
    ? `Open Task Manager as administrator, find the process numbered ${pid} on the Details tab, and choose End task.`
    : `Run "sudo kill ${pid}" in a terminal.`;
}

/** What `listen status` and the machine's card say of one, in plain words. */
function words(x, platform = process.platform) {
  const what = x.kind === 'listener' ? 'An older copy of the listener' : 'An older copy of the connection for a project';
  return `${what} is still running here (process ${x.pid}, release ${x.release || 'from before releases were written down'}, noticed ${x.since}). This account is not allowed to end it. ${stepToEnd(x.pid, platform)}`;
}

module.exports = { pidState, newer, endOlder, remember, stuck, stepToEnd, words, read };
