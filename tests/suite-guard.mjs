// suite-guard.mjs: what a suite run must leave as it found it, read before the first block and after the last by
// guard_take and guard_check in tests/own-settings-lib.sh (#6520): the checkout's own queue state, and the
// repository's own git settings; and what the run's guard curl wrote down as sent to the service (#6752).
//   node suite-guard.mjs take ROOT FILE    write down both, in FILE
//   node suite-guard.mjs check ROOT FILE [SENT]
//                                          three lines: the queue's picture as written down, the picture now, and
//                                          the names of the settings that changed (space separated, or empty); with
//                                          SENT a fourth, the addresses that file holds (space separated, or empty
//                                          when there is none)
// ROOT and FILE are given plain, so that Git Bash turns them into paths Node can open. A setting is written down as
// its name and a hash of its line, never its value: a setting can hold a sign-in.
import { execFileSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { existsSync, lstatSync, readdirSync, readFileSync, writeFileSync } from 'node:fs';
import { pathToFileURL } from 'node:url';

const hash = (text) => createHash('sha1').update(text).digest('hex');

const git = (root, args) => {
  try {
    return execFileSync('git', ['-C', root, ...args], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] });
  } catch (error) {
    // git saying no (not a repository) is an answer; git not starting is not one.
    if (typeof error.status !== 'number') throw error;
    return '';
  }
};

// The queue state's names, sizes and times: "skipped" while a queue holds the checkout, whose own writes are not the
// test's, and "absent" where there is none. An entry gone between the listing and the look is left out.
export const queuePicture = (dir) => {
  if (existsSync(`${dir}/lock`)) return 'skipped';
  if (!existsSync(dir)) return 'absent';
  const rows = [];
  for (const name of readdirSync(dir).filter((entry) => !entry.startsWith('.')).sort()) {
    const stat = lstatSync(`${dir}/${name}`, { throwIfNoEntry: false });
    if (stat) rows.push(`${name} ${stat.size} ${Math.floor(stat.mtimeMs / 1000)}`);
  }
  return hash(rows.join('\n'));
};

// The repository's local settings, a line each as "NAME TAB hash". Branch entries are left out: other work on the
// same repository writes them while a suite runs.
export const settingLines = (listed) =>
  listed
    .split('\n')
    .map((line) => line.replace(/\r$/, ''))
    .filter((line) => line !== '' && !line.startsWith('branch.'))
    .map((line) => `${line.split('=', 1)[0]}\t${hash(line)}`);

// The names of the settings whose lines differ between two readings, each once, in order.
export const changedNames = (before, after) => {
  const count = new Map();
  for (const line of before) count.set(line, (count.get(line) ?? 0) + 1);
  for (const line of after) count.set(line, (count.get(line) ?? 0) - 1);
  return [...new Set([...count].filter(([, n]) => n !== 0).map(([line]) => line.split('\t', 1)[0]))].sort();
};

// The addresses the guard curl of tests/no-service-lib.sh refused, on one line; no file is none.
export const sentLine = (file) =>
  existsSync(file) ? readFileSync(file, 'utf8').split('\n').map((line) => line.trim()).filter(Boolean).join(' ') : '';

// The processes a run started and left running (the "nothing left running" check, #6838). FILE holds a line a process,
// "pid TAB start-and-name TAB run TAB the command it was started with", written by the suite's spawn_note. Only a process
// still the one written down is named, and ended as it is named: a line with no identity (its process had already ended
// when it was written), a line another run wrote (a suite started inside another shares its folder, #7136), a number now
// belonging to another process, to SELF (the shell running the check) or to PARENT (the shell that started it) is never
// ours. One on its way out is given a bounded moment
// (WAIT_STEPS of 500 ms, six: three seconds) before it is called left behind. `run` holds the four things asked of the
// machine, so a test can stand in for it.
const squeeze = (text) => text.replace(/\r?\n$/, '').replace(/[ \t]+/g, ' ').trim();
const WAIT_STEPS = 6;

const tried = (file, args) => {
  try {
    return { ok: true, out: execFileSync(file, args, { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] }) };
  } catch {
    return { ok: false, out: '' };
  }
};

export const machine = {
  isAlive: (pid) => tried('kill', ['-0', pid]).ok,
  // The start time and command as ps names them, one line, or nothing when the process is gone.
  idOf: (pid) => {
    let row = squeeze(tried('ps', ['-p', pid, '-o', 'lstart=', '-o', 'comm=']).out);
    if (row === '') {
      const lines = tried('ps', ['-p', pid]).out.split('\n');
      row = lines.length > 1 ? squeeze(lines[1].trim().split(/\s+/).slice(6, 8).join(' ')) : '';
    }
    return row;
  },
  end: (pid) => void tried('kill', ['-9', pid]),
  wait: () => Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, 500),
};

export const spawnedAlive = (text, self, parent, run = machine, suite = process.env.SUITE_RUN ?? '') => {
  const out = [];
  for (const line of text.split('\n')) {
    const [pid = '', written = '', owner = '', command = ''] = line.replace(/\r$/, '').split('\t');
    if (pid === '' || !/^[0-9]+$/.test(pid) || pid === self || pid === parent) continue;
    if (written === '' || owner !== suite || !run.isAlive(pid)) continue;
    const now = run.idOf(pid);
    if (now !== written) continue;
    for (let n = 0; n < WAIT_STEPS && run.isAlive(pid); n++) run.wait();
    if (!run.isAlive(pid)) continue;
    out.push(`${pid} ${now} (started as: ${command || 'unknown'})`);
    run.end(pid);
  }
  return out;
};

const queueDir = (root) => `${git(root, ['rev-parse', '--show-toplevel']).trim() || `${root}/..`}/.scratch/queue`;
const settingsOf = (root) => settingLines(git(root, ['config', '--local', '--list']));

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const [mode, root, file, sent, suite] = process.argv.slice(2);
  if (mode === 'take' && file) {
    writeFileSync(file, JSON.stringify({ queue: queuePicture(queueDir(root)), settings: settingsOf(root) }));
  } else if (mode === 'check' && file) {
    const before = JSON.parse(readFileSync(file, 'utf8'));
    const now = before.queue === 'skipped' ? 'skipped' : queuePicture(queueDir(root));
    process.stdout.write(`${before.queue}\n${now}\n${changedNames(before.settings, settingsOf(root)).join(' ')}\n${sent ? `${sentLine(sent)}\n` : ''}`);
  } else if (mode === 'alive' && file) {
    // alive FILE SELF PARENT RUN: here ROOT is the file of started processes, FILE the check's own shell, SENT its parent.
    const text = existsSync(root) ? readFileSync(root, 'utf8') : '';
    for (const row of spawnedAlive(text, file, sent, machine, suite)) process.stdout.write(`${row}\n`);
  } else {
    process.stderr.write('suite-guard.mjs: take|check ROOT FILE | alive SPAWNED SELF PARENT RUN\n');
    process.exit(2);
  }
}
