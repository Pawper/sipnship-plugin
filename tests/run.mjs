// run.mjs: the suite runner's own program; tests/run.sh is a door to it, one mode at a time (specs/046, step 2, #6838).
//   node run.mjs block ROOT NAME FAIL_FAST(yes|no)
//     the one block called NAME, in the machine's Linux first where it has one (tests/suite-door.mjs), else as "usual".
//   node run.mjs usual ROOT NAME FAIL_FAST(yes|no)
//     the block the usual way, in this machine's own shell: its output and exit code are the block's own; 2 with
//     "unknown block" when no section line gives that name.
//   node run.mjs part ROOT PARTS_FILE PART FAIL_FAST(yes|no)
//     takes the machine's turn (tests/suite-turn.mjs; 3 with the reason when it cannot). Without SUITE_BLOCKS, the
//     Linux first where there is one. Else the part's blocks in the suite's order (with SUITE_BLOCKS and
//     SUITE_DEALT_PART, only the chosen ones), each in a shell of its own with a temporary folder of its own, then one
//     shell that makes the checks on the whole run and prints the total. A block that ends its shell fails by name and
//     the rest still run. 1 when anything failed.
//   node run.mjs touching ROOT PARTS_FILE FAIL_FAST(yes|no) FILE...
//     the parts with a block that names any of the files (what tests/parts-touching.mjs says), each run by
//     "sh tests/run.sh --part NAME" with its time printed, then the total; the exit code is 1 when any part failed.
// The run's own setup (the temporary folder, the settings every git gets) is the door's, done before this starts, so
// the parts it starts share it through the environment.
import { execFileSync, spawnSync } from 'node:child_process';
import { existsSync, mkdtempSync, readFileSync, renameSync, statSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { doorPlace, runBlocks } from './suite-door.mjs';
import { spawnedAlive } from './suite-guard.mjs';
import { blocksOfPart, blockScript, partChooses, partsOf, sharedBlockScript } from './suite-script.mjs';
import { blockNames, suiteText } from './suite-text.mjs';
import { turnTake } from './suite-turn.mjs';

const here = dirname(fileURLToPath(import.meta.url));
const seconds = (since) => Math.floor((Date.now() - since) / 1000);

// The parts a change touches, in the parts file's order, by the same program the suite's own block tests.
export const partsTouching = (root, partsFile, files, env = process.env) => {
  const text = suiteText(join(root, 'tests', 'run.sh')).lines.map((line) => `${line}\n`).join('');
  const out = execFileSync(process.execPath, [join(here, 'parts-touching.mjs'), partsFile, root, ...files], {
    input: text,
    env,
    encoding: 'utf8',
    maxBuffer: 1 << 28,
  });
  return out.split('\n').filter(Boolean);
};

// What a block that never reached its end left in its stderr file: given back on this process's stderr, then cleared.
const errLeft = (file) => {
  if (!existsSync(file) || statSync(file).size === 0) return;
  process.stderr.write(readFileSync(file));
  writeFileSync(file, '');
};

// A path in the shell's own form. Git Bash hands a Windows program every path in its own form (C:/x), and the shell
// started from here does not turn them back, so a path a block builds by joining with a colon (a PATH entry) would
// split at the drive.
const shellPath = (path) =>
  process.platform === 'win32'
    ? path.replace(/\\/g, '/').replace(/^([A-Za-z]):/, (_, d) => `/${d.toLowerCase()}`)
    : path;

// The folders the run named, given back in the shell's own form. Set on this process's own environment, never copied
// into a new object: a copy loses the case-blindness of the variable names on Windows.
const shellEnv = () => {
  if (process.platform !== 'win32') return;
  for (const [key, value] of Object.entries(process.env)) {
    if (key.toLowerCase() !== 'path' && /^[A-Za-z]:\//.test(value)) process.env[key] = shellPath(value);
  }
};

const script = (file, lines, name, make = blockScript) =>
  writeFileSync(file, make(lines, name).map((line) => `${line}\n`).join(''));

// One block the usual way: its script made from the suite's text, run by sh with the block's stderr kept in a file.
export const block = (root, name, failFast) => {
  const lines = suiteText(join(root, 'tests', 'run.sh')).lines;
  if (!blockNames(lines).includes(name)) {
    process.stdout.write(`unknown block: ${name} (the name its section line gives)\n`);
    return 2;
  }
  const file = join(mkdtempSync(join(process.env.TMPDIR || tmpdir(), 'block-')), 'block.sh');
  script(file, lines, name);
  // Set on this process's own environment, never copied into a new object: a copy loses the case-blindness of the
  // variable names on Windows.
  Object.assign(process.env, { SUITE_ERR_FILE: `${file}.err`, RUN_ROOT: root, RUN_PART: `block:${name}` });
  shellEnv();
  const ran = spawnSync('sh', [file, ...(failFast === 'yes' ? ['--fail-fast'] : [])], { stdio: 'inherit' });
  errLeft(`${file}.err`);
  try {
    renameSync(file, `${file}.done`);
  } catch {}
  return ran.status ?? 1;
};

// What a block's shell wrote at its end: pass, fail, block count, slow blocks, then its failing lines. Null when the
// shell ended before it got there.
const result = (file) => {
  if (!existsSync(file)) return null;
  const [pass, fail, count, slow, ...fails] = readFileSync(file, 'utf8').split('\n');
  return { pass: Number(pass), fail: Number(fail), count: Number(count), slow, fails: fails.join('\n') };
};

export const part = (root, partsFile, want, failFast) => {
  const lines = suiteText(join(root, 'tests', 'run.sh')).lines;
  const chooses = partChooses(new Map(partsOf(partsFile).map((d) => [d.name, d.part])), want, process.env);
  const names = [...new Set(blockNames(lines))].filter(chooses);
  // A change that chose none of this part's blocks has nothing to run here, and says so: never a bare pass.
  if (process.env.SUITE_BLOCKS !== undefined && !names.length) {
    process.stdout.write('nothing to run for this change\n');
    return 0;
  }
  // The chosen list is this program's alone: a block's fixtures answer the same whatever its job was told.
  delete process.env.SUITE_BLOCKS;
  delete process.env.SUITE_DEALT_PART;
  const temp = process.env.SUITE_TMP_ROOT || process.env.TMPDIR || tmpdir();
  const dir = mkdtempSync(join(temp, 'part-'));
  Object.assign(process.env, { RUN_ROOT: root, RUN_PART: want });
  shellEnv();
  const flags = failFast === 'yes' ? ['--fail-fast'] : [];
  const run = (file) => {
    process.env.SUITE_ERR_FILE = shellPath(`${file}.err`);
    const ran = spawnSync('sh', [file, ...flags], { stdio: 'inherit' });
    errLeft(`${file}.err`);
    return ran;
  };
  const sum = { pass: 0, fail: 0, count: 0, slow: [], last: '' };
  for (const [index, name] of names.entries()) {
    const file = join(dir, `${index}.sh`);
    script(file, lines, name, sharedBlockScript);
    process.env.SUITE_RESULT_FILE = shellPath(`${file}.result`);
    process.env.SUITE_BLOCK_TMP = shellPath(mkdtempSync(join(temp, 'b-')));
    const ran = run(file);
    let got = result(`${file}.result`);
    if (!got) {
      const said = `FAIL  the block "${name}" ended its shell (exit ${ran.status ?? ran.signal}) before it finished`;
      process.stdout.write(`${said}\n`);
      got = { pass: 0, fail: 1, count: 1, slow: '', fails: said };
    }
    sum.pass += got.pass;
    sum.fail += got.fail;
    sum.count += got.count;
    if (got.slow) sum.slow.push(got.slow);
    sum.last = name;
    if (failFast === 'yes' && got.fails) {
      process.stdout.write(`\nStopped at the first failing block: ${name}\n${got.fails}\n`);
      process.stdout.write(`\n${sum.pass} passed, ${sum.fail} failed (stopped early)\n`);
      return 1;
    }
  }
  // What the blocks started and left running, looked for once after the last block and ended by this runner: the
  // closing shell prints what was found as its "nothing left running" line (#7151).
  const spawned = join(process.env.SUITE_TMP_ROOT || temp, '.spawned');
  const left = existsSync(spawned)
    ? spawnedAlive(readFileSync(spawned, 'utf8'), String(process.pid), String(process.ppid))
    : [];
  // The checks on the whole run, once: the suite's own summary, in a shell that runs no block.
  const file = join(dir, 'closing.sh');
  writeFileSync(`${file}.left`, left.map((line) => `${line}\n`).join(''));
  process.env.SUITE_LEFT_FILE = shellPath(`${file}.left`);
  script(file, lines, null, sharedBlockScript);
  const start = process.env.SUITE_START || String(Math.floor(Date.now() / 1000));
  const totals = [sum.pass, sum.fail, sum.count, sum.slow.join(', '), start, sum.last];
  writeFileSync(`${file}.totals`, totals.map((line) => `${line}\n`).join(''));
  delete process.env.SUITE_RESULT_FILE;
  delete process.env.SUITE_BLOCK_TMP;
  process.env.SUITE_TOTALS_FILE = shellPath(`${file}.totals`);
  return run(file).status ?? 1;
};

// A block the usual way from inside a run that goes to the Linux first: a runner of its own, its output kept.
const usualBlock = (root, failFast) => (name) => {
  const args = [fileURLToPath(import.meta.url), 'usual', root, name, failFast];
  const ran = spawnSync(process.execPath, args, { stdio: ['inherit', 'pipe', 'inherit'], encoding: 'utf8' });
  return { status: ran.status ?? 1, out: ran.stdout || '' };
};

export const oneBlock = (root, name, failFast) => {
  if (doorPlace() && blockNames(suiteText(join(root, 'tests', 'run.sh')).lines).includes(name)) {
    const rc = runBlocks(root, 'block', [name], failFast, usualBlock(root, failFast));
    if (rc !== 98) return rc;
  }
  return block(root, name, failFast);
};

export const wholePart = (root, partsFile, want, failFast) => {
  const turn = turnTake(process.env, process.pid, true);
  if (!turn.ok) {
    process.stdout.write(turn.said);
    return 3;
  }
  try {
    // A chosen list (SUITE_BLOCKS: a change runs only some blocks) is made the usual way, never in the Linux: a few
    // blocks are not worth a copy of the working tree made inside it.
    if (process.env.SUITE_BLOCKS === undefined && doorPlace()) {
      delete process.env.SUITE_DEALT_PART;
      const names = blocksOfPart(partsOf(partsFile), want);
      if (names.length) {
        const rc = runBlocks(root, 'part', names, failFast, usualBlock(root, failFast));
        if (rc !== 98) return rc;
      }
    }
    return part(root, partsFile, want, failFast);
  } finally {
    turn.give();
  }
};

export const touching = (root, partsFile, failFast, files, start) => {
  if (!files.length) {
    process.stdout.write('touching: name at least one file\n');
    return 2;
  }
  const parts = partsTouching(root, partsFile, files);
  if (!parts.length) {
    process.stdout.write(
      'touching: no part of the suite names those files; nothing to run (sh tests/run.sh --part NAME runs one part)\n',
    );
    return 0;
  }
  process.stdout.write(`touching: ${parts.join(' ')}\n`);
  let rc = 0;
  for (const part of parts) {
    const began = Date.now();
    process.stdout.write(`\n== part ${part}\n`);
    const args = [join(root, 'tests', 'run.sh'), '--part', part, ...(failFast === 'yes' ? ['--fail-fast'] : [])];
    const ran = spawnSync('sh', args, { stdio: 'inherit', env: { ...process.env, RUN_ROOT: root } });
    if (ran.status !== 0) rc = 1;
    process.stdout.write(`part  ${part}: ${seconds(began)}s\n`);
  }
  process.stdout.write(`\ntotal  ${seconds(start)}s for the parts above\n`);
  return rc;
};

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const [mode, root, partsFile, failFast, ...files] = process.argv.slice(2);
  if (mode === 'block') {
    process.exitCode = oneBlock(root, partsFile, failFast);
  } else if (mode === 'usual') {
    process.exitCode = block(root, partsFile, failFast);
  } else if (mode === 'part') {
    process.exitCode = wholePart(root, partsFile, failFast, files[0]);
  } else if (mode === 'touching') {
    process.exitCode = touching(root, partsFile, failFast, files, Number(process.env.SUITE_START_MS) || Date.now());
  } else {
    process.stderr.write('run.mjs: block|usual ROOT NAME FAIL_FAST | part ROOT PARTS_FILE PART FAIL_FAST | touching ROOT PARTS_FILE FAIL_FAST FILE...\n');
    process.exitCode = 2;
  }
}
