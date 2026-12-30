// run.mjs: the suite runner's own program; tests/run.sh is a door to it, one mode at a time (specs/046, step 2, #6838).
//   node run.mjs block ROOT NAME FAIL_FAST(yes|no)
//     the one block called NAME the usual way, in this machine's own shell: its output and exit code are the block's own;
//     2 with "unknown block" when no section line gives that name.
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
import { blockScript } from './suite-script.mjs';
import { blockNames, suiteText } from './suite-text.mjs';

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

// One block the usual way: its script made from the suite's text, run by sh with the block's stderr kept in a file.
export const block = (root, name, failFast) => {
  const lines = suiteText(join(root, 'tests', 'run.sh')).lines;
  if (!blockNames(lines).includes(name)) {
    process.stdout.write(`unknown block: ${name} (the name its section line gives)\n`);
    return 2;
  }
  const file = join(mkdtempSync(join(process.env.TMPDIR || tmpdir(), 'block-')), 'block.sh');
  writeFileSync(file, blockScript(lines, name).map((line) => `${line}\n`).join(''));
  // Set on this process's own environment, never copied into a new object: a copy loses the case-blindness of the
  // variable names on Windows.
  Object.assign(process.env, { SUITE_ERR_FILE: `${file}.err`, RUN_ROOT: root, RUN_PART: `block:${name}` });
  // Git Bash hands a Windows program every path in its own form (C:/x), and the shell started from here does not turn
  // them back, so a path a block builds by joining with a colon (a PATH entry) would split at the drive. The folders
  // the run named are given back in the shell's own form (/c/x).
  if (process.platform === 'win32') {
    for (const [key, value] of Object.entries(process.env)) {
      if (key.toLowerCase() !== 'path' && /^[A-Za-z]:\//.test(value)) process.env[key] = value.replace(/^([A-Za-z]):/, (_, d) => `/${d.toLowerCase()}`);
    }
  }
  const ran = spawnSync('sh', [file, ...(failFast === 'yes' ? ['--fail-fast'] : [])], { stdio: 'inherit' });
  errLeft(`${file}.err`);
  try {
    renameSync(file, `${file}.done`);
  } catch {}
  return ran.status ?? 1;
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
    process.exitCode = block(root, partsFile, failFast);
  } else if (mode === 'touching') {
    process.exitCode = touching(root, partsFile, failFast, files, Number(process.env.SUITE_START_MS) || Date.now());
  } else {
    process.stderr.write('run.mjs: block ROOT NAME FAIL_FAST | touching ROOT PARTS_FILE FAIL_FAST FILE...\n');
    process.exitCode = 2;
  }
}
