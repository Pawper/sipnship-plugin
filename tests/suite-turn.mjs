// suite-turn.mjs: the machine's turn for a whole part of the suite (tests/run.mjs takes it; specs/046, step 3, #6838).
// A whole part is run one at a time on a machine, and never beside a runner's job. The machine starts about ninety
// shells a second however many ask, so every run beside another slows all of them: a part that takes five minutes
// alone took forty with others running. CI's own runs (GITHUB_ACTIONS set) never take a turn.
//
// The turn is a lock file every checkout and worktree on the machine shares (SUITE_TURN_DIR, by default under the home
// folder), in the form hooks/scripts/lock-lib.sh writes: the holder's pid, then the epoch second it was taken. A
// runner that takes it adds a third line, "node", so that a holder that was stopped before it could give the turn back
// is seen to be gone at once. Any turn older than the part's own bound (SUITE_TURN_BOUND, seconds, by default 1200)
// is taken over.
//   node suite-turn.mjs take PID | give PID | stale STARTED NOW BOUND
import { spawnSync } from 'node:child_process';
import { readFileSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { homedir } from 'node:os';
import { join } from 'node:path';
import { pathToFileURL } from 'node:url';

const turnDir = (env) => env.SUITE_TURN_DIR || join(env.HOME || homedir(), '.sipnship-suite-turn');
const now = () => Math.floor(Date.now() / 1000);

// "yes" when a turn taken at `started` (epoch seconds) is older than `bound`, or its start cannot be read.
export const turnStale = (started, at, bound) =>
  !/^\d+$/.test(String(started ?? '')) || at - Number(started) > Number(bound) ? 'yes' : 'no';

const lines = (file) => {
  try {
    return readFileSync(file, 'utf8').replaceAll('\r', '').split('\n');
  } catch {
    return null;
  }
};

const busyLine = (pid, at) =>
  `Another whole part of the suite is running on this machine (pid ${pid}, started ${at}); two side by side slow both. Wait for it, push and read the checks, or run the one block that covers your change: sh plugin/tests/run.sh --block NAME.\n`;

const RUNNER_LINE =
  'A runner job is working on this machine, and a whole part beside it slows both. Push and read the checks, or run the one block that covers your change: sh plugin/tests/run.sh --block NAME.\n';

// Whether a runner job works on this machine (SUITE_RUNNER_BUSY=yes or no stands in for the look, for tests).
const runnerBusy = (env) => {
  if (env.SUITE_RUNNER_BUSY === 'yes') return true;
  if (env.SUITE_RUNNER_BUSY === 'no') return false;
  if (process.platform === 'win32') {
    const list = spawnSync('tasklist', [], { encoding: 'utf8', maxBuffer: 1 << 26 });
    return /runner\.worker/i.test(list.stdout || '');
  }
  return spawnSync('pgrep', ['-f', 'Runner\\.Worker'], { stdio: 'ignore' }).status === 0;
};

const make = (file, text) => {
  try {
    writeFileSync(file, text, { flag: 'wx' });
    return true;
  } catch {
    return false;
  }
};

// Older than `bound` seconds. A stamp that cannot be read counts as old once a second has passed.
const old = (file, bound) => {
  let held = lines(file);
  if (held && !held[1]) {
    Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, 1000);
    held = lines(file);
  }
  if (!held) return false;
  return now() - (/^\d+$/.test(held[1] || '') ? Number(held[1]) : 0) > bound;
};

// A runner that held the turn and is no longer running. A shell holder's number is not one Node can look up.
const gone = (file) => {
  const held = lines(file);
  if (!held || held[2] !== 'node' || !/^\d+$/.test(held[0])) return false;
  try {
    process.kill(Number(held[0]), 0);
    return false;
  } catch (error) {
    return error.code !== 'EPERM';
  }
};

// Of several that find a turn left behind, exactly one removes it, under a guard file of its own.
const lockTake = (file, text, bound) => {
  if (make(file, text)) return true;
  const left = () => old(file, bound) || gone(file);
  if (!left()) return false;
  const guard = `${file}.brk`;
  if (!make(guard, `${process.pid}\n${now()}\n`)) {
    if (old(guard, 60)) rmSync(guard, { force: true }); // a guard left by a process that died
    return false;
  }
  let took = false;
  if (left()) {
    rmSync(file, { force: true });
    took = make(file, text);
  }
  rmSync(guard, { force: true });
  return took;
};

const clock = (at) => {
  const date = new Date(Number(at || 0) * 1000);
  return `${String(date.getHours()).padStart(2, '0')}:${String(date.getMinutes()).padStart(2, '0')}`;
};

// Let go, only when `pid` holds it.
const give = (file, pid) => {
  if (lines(file)?.[0] === String(pid)) rmSync(file, { force: true });
};

// Take the machine's turn for `pid`. { ok, said, give }: `said` is the one line a refused run prints.
export const turnTake = (env, pid, isNode = false) => {
  const taken = { ok: true, said: '', give: () => {} };
  if (env.GITHUB_ACTIONS || env.SUITE_TURN === 'off') return taken;
  if (runnerBusy(env)) return { ...taken, ok: false, said: RUNNER_LINE };
  const file = turnDir(env);
  const bound = Number(env.SUITE_TURN_BOUND || 1200);
  // A folder left by the older way of taking the turn: read as a lock once, then gone when stale.
  if (statSync(file, { throwIfNoEntry: false })?.isDirectory()) {
    const held = lines(join(file, 'holder')) || [];
    if (turnStale(held[1], now(), bound) !== 'yes') return { ...taken, ok: false, said: busyLine(held[0], held[1]) };
    rmSync(file, { recursive: true, force: true });
  }
  if (!lockTake(file, `${pid}\n${now()}\n${isNode ? 'node\n' : ''}`, bound)) {
    const held = lines(file) || [];
    return { ...taken, ok: false, said: busyLine(held[0] || '?', clock(held[1])) };
  }
  return { ...taken, give: () => give(file, pid) };
};

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const [mode, ...args] = process.argv.slice(2);
  if (mode === 'take') {
    const took = turnTake(process.env, args[0]);
    process.stdout.write(took.said);
    process.exitCode = took.ok ? 0 : 1;
  } else if (mode === 'give') {
    give(turnDir(process.env), args[0]);
  } else if (mode === 'stale') {
    process.stdout.write(`${turnStale(args[0], Number(args[1]), args[2])}\n`);
  } else {
    process.stderr.write('suite-turn.mjs: take PID | give PID | stale STARTED NOW BOUND\n');
    process.exitCode = 2;
  }
}
