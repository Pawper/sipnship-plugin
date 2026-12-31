'use strict';
// The sign-in task's own launcher, kept outside every release folder (#3459), on Maya's rooftop-garden app.
const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const path = require('path');
const { spawnSync } = require('child_process');
const launcher = require('../listen-launch');

const scratch = path.resolve(__dirname, '..', '..', '..', '.scratch');
const home = () => { fs.mkdirSync(scratch, { recursive: true }); return fs.mkdtempSync(path.join(scratch, 'sns-launch-')); };

// A fake release folder: a version-named directory with a manifest and a cli.js, the same shape listen-update.js's
// own tests use. `runnable` writes a marker (its version and argv) to $LAUNCH_MARKER when run with `listen`, so a
// test can tell which release actually started without a real listener.
function release(root, v, { runnable } = {}) {
  const d = path.join(root, v);
  fs.mkdirSync(path.join(d, '.claude-plugin'), { recursive: true });
  fs.mkdirSync(path.join(d, 'console'), { recursive: true });
  fs.writeFileSync(path.join(d, '.claude-plugin', 'plugin.json'), JSON.stringify({ name: 'sipnship', version: v }));
  const body = runnable
    ? `if (process.argv[2] === 'listen') require('fs').writeFileSync(process.env.LAUNCH_MARKER, JSON.stringify({ version: ${JSON.stringify(v)}, argv: process.argv }));\n`
    : '';
  fs.writeFileSync(path.join(d, 'console', 'cli.js'), body);
  return d;
}

const waitFor = (file, ms = 4000) => new Promise((resolve, reject) => {
  const start = Date.now();
  const t = setInterval(() => {
    if (fs.existsSync(file)) { clearInterval(t); resolve(); }
    else if (Date.now() - start > ms) { clearInterval(t); reject(new Error(`${file} was never written`)); }
  }, 25);
});

test('the newest fully-installed release wins; an older or half-unpacked one never does', () => {
  const root = home();
  release(root, '0.43.98');
  release(root, '0.43.99');
  const newest = release(root, '0.43.121');
  fs.mkdirSync(path.join(root, '0.43.130', 'console'), { recursive: true }); // half unpacked: no manifest
  assert.deepStrictEqual(launcher.newestInstalled(path.join(root, '0.43.98')), { version: '0.43.121', dir: newest });
  assert.strictEqual(launcher.taskRelease(path.join(root, '0.43.98')), '0.43.121');
});

// #3434/#3459: a missing (or half-unpacked) newest release never leaves the builder with no listener at all.
test('a missing or half-unpacked release folder beside it falls back to the one that is still there', () => {
  const root = home();
  const only = release(root, '0.43.98');
  fs.mkdirSync(path.join(root, '0.43.130', 'console'), { recursive: true }); // half unpacked, never valid
  assert.deepStrictEqual(launcher.newestInstalled(only), { version: '0.43.98', dir: only });
});

test('nothing at all installed beside it, and it is not a release itself: no release to start', () => {
  const root = home();
  assert.strictEqual(launcher.newestInstalled(path.join(root, 'not-a-release')), undefined);
});

test('the launcher it writes is self-contained: it never requires any release\'s own code', () => {
  const root = home();
  const dir = release(root, '0.43.98');
  const env = { SIPNSHIP_HOME: home() };
  const file = launcher.writeLauncher({ env, dir });
  assert.strictEqual(file, path.join(env.SIPNSHIP_HOME, 'listen-launch.js'));
  const src = fs.readFileSync(file, 'utf8');
  assert.ok(!/require\([^)]*console[^)]*\)/.test(src), 'never requires a release\'s own copy of this or any file');
  assert.match(src, /newest\(path\.dirname\(fallback\)\)/);
});

test('the launcher actually starts the newest release\'s listener when it runs, even after the release that wrote it is gone', async () => {
  const root = home();
  const old = release(root, '0.43.98', { runnable: true });
  release(root, '0.43.121', { runnable: true });
  const env = { SIPNSHIP_HOME: home() };
  const file = launcher.writeLauncher({ env, dir: old });
  // The release that wrote the launcher is removed; the launcher's own scan must still find the newer one beside it.
  fs.rmSync(old, { recursive: true, force: true });
  const marker = path.join(root, 'started.json');
  spawnSync(process.execPath, [file], { env: { ...process.env, LAUNCH_MARKER: marker }, encoding: 'utf8', timeout: 10000 });
  await waitFor(marker);
  const started = JSON.parse(fs.readFileSync(marker, 'utf8'));
  assert.strictEqual(started.version, '0.43.121');
});

// #7034: a task made with administrator rights, for Maya's rooftop-garden computer.
const OLD = '"C:\\node.exe" "C:\\plugins\\0.43.112\\console\\cli.js" listen';
const windows = (line, { refuse } = {}) => {
  const made = [];
  const run = (cmd, args) => {
    if (args[0] === '/Query') return { status: 0, stdout: `Task To Run: ${line}\n` };
    made.push(args);
    return { status: refuse ? 1 : 0, stdout: '' };
  };
  return { run, made };
};

test('the task it registers runs under a headless console host, so signing in opens no window', () => {
  const env = { SIPNSHIP_HOME: home(), SystemRoot: 'C:\\Windows' };
  const { run, made } = windows('');
  assert.strictEqual(launcher.registerTask(true, { run, platform: 'win32', env }), true);
  const line = made[0][made[0].indexOf('/TR') + 1];
  assert.match(line, /^"C:\\Windows\\System32\\conhost\.exe" --headless ".+" ".+listen-launch\.js"$/);
  assert.strictEqual(launcher.taskIsVisible(line), false);
  assert.strictEqual(launcher.taskIsStale(line), false);
});

test('a task that would open a window is corrected even though it names no release; a versioned node folder is not stale', () => {
  const env = { SIPNSHIP_HOME: home() };
  const line = '"C:\\tools\\20.1.2\\node.exe" "C:\\Users\\maya\\.sipnship\\listen-launch.js"';
  assert.strictEqual(launcher.taskIsStale(line), false);
  const { run, made } = windows(line);
  assert.strictEqual(launcher.fixStaleTask({ run, platform: 'win32', env }), true);
  assert.strictEqual(made.length, 1);
});

test('a refused correction is said once, in plain words', () => {
  const env = { SIPNSHIP_HOME: home() };
  const { run } = windows(OLD, { refuse: true });
  assert.strictEqual(launcher.sayRefused(env), '');
  assert.strictEqual(launcher.fixStaleTask({ run, platform: 'win32', env }), false);
  assert.match(launcher.sayRefused(env), /nothing for you to do/);
  launcher.fixStaleTask({ run, platform: 'win32', env });
  assert.strictEqual(launcher.sayRefused(env), '');
});

test('after a refusal the next administrator run carries the fix and the job; once the task is right it does not', () => {
  const env = { SIPNSHIP_HOME: home() };
  const calls = [];
  const up = launcher.withTaskFix((file, args) => { calls.push({ file, args }); return 0; }, { env, platform: 'win32' });
  up('add-runner.ps1', ['-Count', '2'], 1000);
  assert.strictEqual(calls[0].file, 'add-runner.ps1');
  launcher.fixStaleTask({ run: windows(OLD, { refuse: true }).run, platform: 'win32', env });
  up('add-runner.ps1', ['-Count', '2'], 1000);
  assert.strictEqual(calls[1].file, launcher.FIXER);
  assert.ok(fs.existsSync(calls[1].file));
  const job = JSON.parse(Buffer.from(calls[1].args[1], 'base64').toString('utf8'));
  assert.deepStrictEqual([job.file, job.args, job.launcher], ['add-runner.ps1', ['-Count', '2'], launcher.launcherFile(env)]);
  launcher.fixStaleTask({ run: windows('C:\\Windows\\System32\\conhost.exe --headless "node" "listen-launch.js"').run, platform: 'win32', env });
  up('add-runner.ps1', [], 1000);
  assert.strictEqual(calls[2].file, 'add-runner.ps1');
});

// A try on a task name that does not exist: nothing on this computer changes, and the job still runs and answers.
test('the fix script runs the approved job and passes its answer on, even when the task cannot be changed', { skip: process.platform !== 'win32' }, () => {
  const dir = home();
  const job = path.join(dir, 'job.ps1');
  fs.writeFileSync(job, 'param([string]$Count) Write-Output "ran $Count"; exit 3\n');
  const payload = Buffer.from(JSON.stringify({ node: process.execPath, launcher: 'x.js', file: job, args: ['-Count', '2'], task: `sipnship-no-such-task-${process.pid}` })).toString('base64');
  const r = spawnSync('powershell', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', launcher.FIXER, '-Payload', payload], { encoding: 'utf8', timeout: 60000 });
  assert.match(r.stdout, /The sign-in task was not changed/);
  assert.match(r.stdout, /ran 2/);
  assert.strictEqual(r.status, 3);
});
