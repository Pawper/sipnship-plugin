'use strict';
// The sign-in task starts the listener through a small launcher kept outside every release folder (#3459).
// `registerTask` (in listen.js) used to write the task's own line as the absolute path of whichever release
// registered it, so it never updated when the plugin updated: the task kept starting that old release's cli.js
// forever. Now the task's line names this launcher, in the stable per-machine home, never a release; the launcher
// itself finds whichever release is newest right when it runs and starts that one's listener. It is self-contained
// (its own scan, not a require of any release's code), so even the release that wrote it can vanish later and this
// still finds whatever else is installed (#3434's "a missing release folder doesn't leave the builder with no
// listener").
const fs = require('fs');
const path = require('path');
const { spawnSync } = require('./child');
const { versionOf } = require('./plugin-versions');
const { readState } = require('./listen-state');

const exec = (cmd, args, { cwd, timeoutMs = 60000 } = {}) => {
  const r = spawnSync(cmd, args, { cwd, encoding: 'utf8', timeout: timeoutMs, stdio: ['ignore', 'pipe', 'ignore'], windowsHide: true });
  return { status: r.status === null ? -1 : r.status, stdout: r.stdout || '' };
};

const VERSION = /^\d{1,4}\.\d{1,5}\.\d{1,6}$/;
const parts = (v) => v.split('.').map(Number);
const isNewer = (a, b) => { const x = parts(a); const y = parts(b); for (let i = 0; i < 3; i += 1) { if (x[i] !== y[i]) return x[i] > y[i]; } return false; };

/** Every fully-installed release folder beside `dir` (siblings of its parent), newest first. A folder that is only
 * half unpacked, or whose manifest names a different version than its own folder, is not a release yet and is
 * skipped, the same check `listen-update.js`'s newerBeside uses.
 */
function installedReleases(dir) {
  let names = [];
  try { names = fs.readdirSync(path.dirname(dir)); } catch { return []; }
  const out = [];
  for (const n of names) {
    if (!VERSION.test(n)) continue;
    const d = path.join(path.dirname(dir), n);
    if (!fs.existsSync(path.join(d, 'console', 'cli.js'))) continue;
    if (versionOf(path.join(d, '.claude-plugin', 'plugin.json')) !== n) continue;
    out.push({ version: n, dir: d });
  }
  return out.sort((a, b) => (isNewer(a.version, b.version) ? -1 : 1));
}

/** The newest fully-installed release beside `dir`, or `dir` itself when nothing beside it validates but `dir`
 * still looks like a release (a missing or half-unpacked newest release never leaves the builder with no
 * listener); undefined only when nothing at all can be started.
 */
function newestInstalled(dir) {
  const found = installedReleases(dir)[0];
  if (found) return found;
  if (!fs.existsSync(path.join(dir, 'console', 'cli.js'))) return undefined;
  const own = versionOf(path.join(dir, '.claude-plugin', 'plugin.json'));
  return { version: own || path.basename(dir), dir };
}

/** Which release the sign-in task would actually start right now, for the session brief and `listen status` (#3459). */
function taskRelease(dir) {
  const found = newestInstalled(dir);
  return found ? found.version : undefined;
}

const launcherFile = (env) => path.join(require('./tokens').home(env), 'listen-launch.js');

/** The launcher's own source, as plain text: never required by this process, since its whole purpose is to
 * outlive it. It repeats the scan above in full (never a require of this or any other release's code) so that
 * even the release folder that wrote it can be removed later and the launcher still finds whatever remains.
 */
function launcherSource(dir) {
  return [
    "'use strict';",
    '// Written by the plugin (#3459); never edited by hand. Finds the newest installed release beside where it',
    '// was written, at the moment it runs, and starts that release\'s listener.',
    'const fs = require(\'fs\');',
    'const path = require(\'path\');',
    'const { spawn } = require(\'child_process\');',
    `const fallback = ${JSON.stringify(dir)};`,
    'const VERSION = /^\\d{1,4}\\.\\d{1,5}\\.\\d{1,6}$/;',
    'function manifestVersion(d) { try { return JSON.parse(fs.readFileSync(path.join(d, \'.claude-plugin\', \'plugin.json\'), \'utf8\')).version; } catch { return undefined; } }',
    'function isNewer(a, b) { const x = a.split(\'.\').map(Number); const y = b.split(\'.\').map(Number); for (let i = 0; i < 3; i += 1) { if (x[i] !== y[i]) return x[i] > y[i]; } return false; }',
    'function newest(parent) {',
    '  let names = [];',
    '  try { names = fs.readdirSync(parent); } catch { return undefined; }',
    '  let best;',
    '  for (const n of names) {',
    '    if (!VERSION.test(n)) continue;',
    '    const d = path.join(parent, n);',
    '    if (!fs.existsSync(path.join(d, \'console\', \'cli.js\'))) continue;',
    '    if (manifestVersion(d) !== n) continue;',
    '    if (!best || isNewer(n, best.version)) best = { version: n, dir: d };',
    '  }',
    '  return best;',
    '}',
    'const found = newest(path.dirname(fallback)) || (fs.existsSync(path.join(fallback, \'console\', \'cli.js\')) ? { dir: fallback } : undefined);',
    'const dir = found ? found.dir : fallback;',
    'function start() { try {',
    '  const child = spawn(process.execPath, [path.join(dir, \'console\', \'cli.js\'), \'listen\'], { detached: true, stdio: \'ignore\', windowsHide: true });',
    '  if (child && typeof child.unref === \'function\') child.unref();',
    '} catch { /* nothing left to try */ } }',
    '// Beside a sign-in task that still works, this one waits and starts nothing when a listener has just started.',
    'function justStarted(since) {',
    '  try {',
    '    const file = path.join(__dirname, \'listener.pid\');',
    '    if (fs.statSync(file).mtimeMs < since - 120000) return false;',
    '    try { process.kill(JSON.parse(fs.readFileSync(file, \'utf8\')).pid, 0); } catch (e) { return e.code === \'EPERM\'; }',
    '    return true;',
    '  } catch { return false; }',
    '}',
    'if (process.argv.includes(\'--after-sign-in\')) {',
    '  const since = Date.now();',
    '  setTimeout(() => { if (!justStarted(since)) start(); }, Number(process.env.SIPNSHIP_SIGNIN_WAIT_MS || 45000));',
    '} else start();',
    '',
  ].join('\n');
}

/** Writes the launcher fresh, in the stable per-machine home (outside every release folder); returns its path. */
function writeLauncher({ env, dir }) {
  const file = launcherFile(env);
  fs.mkdirSync(path.dirname(file), { recursive: true, mode: 0o700 });
  fs.writeFileSync(file, launcherSource(dir));
  return file;
}

const TASK = 'SipNShip listener';

// A console host that draws nothing, so signing in opens no window (#7034).
const headlessHost = (env) => `${env.SystemRoot || 'C:\\Windows'}\\System32\\conhost.exe`;

// Where this account's own sign-in starts live: no administrator is needed to write here, or to change it.
const RUN_KEY = 'HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Run';

// What stands in for the task when Windows would not set it: 'run' (the account's own sign-in entry), 'none'
// (nothing starts the listener after a restart); undefined when the task itself does.
const signInFile = (env) => path.join(require('./tokens').home(env), 'sign-in.json');
const signInKind = (env = process.env) => { try { const k = JSON.parse(fs.readFileSync(signInFile(env), 'utf8')).kind; return k === 'run' || k === 'none' ? k : undefined; } catch { return undefined; } };
function setSignIn(env, kind) {
  try {
    if (!kind) { fs.unlinkSync(signInFile(env)); return; }
    fs.mkdirSync(path.dirname(signInFile(env)), { recursive: true, mode: 0o700 });
    fs.writeFileSync(signInFile(env), JSON.stringify({ kind }));
  } catch { /* none was kept */ }
}
// The entry is removed only where this put one.
function dropRunEntry(run, env) {
  if (signInKind(env) === 'run') run('reg', ['delete', RUN_KEY, '/v', TASK, '/f']);
  setSignIn(env);
}

/**
 * The listener started at sign-in (Windows only; elsewhere the person starts it, and the line says so). The line
 * never names a release (#3459): it starts the launcher above, kept outside every release folder, under a console
 * host that shows no window (#7034). Where Windows will not set the task (it takes an administrator, or an older
 * one was made by one), the account's own sign-in entry carries the same line, so a restart still starts it.
 * Returns whether something will start it at the next sign-in.
 */
function registerTask(on, { cli = path.join(__dirname, 'cli.js'), run = exec, platform = process.platform, env = process.env, write = writeLauncher, fallback = true } = {}) {
  if (platform !== 'win32') return false;
  if (!on) { dropRunEntry(run, env); const r = run('schtasks', ['/Delete', '/TN', TASK, '/F']); return r.status === 0; }
  const dir = path.dirname(path.dirname(cli));
  const file = write({ env, dir });
  const line = `"${headlessHost(env)}" --headless "${process.execPath}" "${file}"`;
  if (run('schtasks', ['/Create', '/TN', TASK, '/TR', line, '/SC', 'ONLOGON', '/RL', 'LIMITED', '/F']).status === 0) { dropRunEntry(run, env); return true; }
  if (!fallback) return false;
  // A task that cannot be changed but already starts the launcher with no window needs nothing beside it.
  const now = queryTask(run);
  if (now && now.includes(path.basename(file)) && !taskIsStale(now) && !taskIsVisible(now)) { dropRunEntry(run, env); return true; }
  const added = run('reg', ['add', RUN_KEY, '/v', TASK, '/t', 'REG_SZ', '/d', `${line} --after-sign-in`, '/f']).status === 0;
  setSignIn(env, added ? 'run' : 'none');
  return added;
}

// The registered task's own "Task To Run" line, or undefined when it cannot be read (no task yet, not Windows).
function queryTask(run = exec) {
  const r = run('schtasks', ['/Query', '/TN', TASK, '/FO', 'LIST', '/V']);
  if (r.status !== 0) return undefined;
  const m = /^Task To Run:\s*(.*)$/m.exec(String(r.stdout || '').replace(/\r/g, ''));
  return m ? m[1].trim() : undefined;
}

// True when the task's line names a specific release (a version folder) rather than the stable launcher: the
// shape registerTask wrote before #3459, which never updates when the plugin updates. Only the release's own
// cli.js counts: node itself may live in a folder named for its version.
function taskIsStale(line) {
  return !!line && /[\\/]\d{1,4}\.\d{1,5}\.\d{1,6}[\\/]console[\\/]cli\.js/.test(line);
}

// True when the task's line would open a window at sign-in (#7034).
const taskIsVisible = (line) => !!line && !/conhost(\.exe)?"?\s+--headless\b/i.test(line);

// The task Windows would not let us change, kept until it is right: {line, said}.
const refusedFile = (env) => path.join(require('./tokens').home(env), 'task-refused.json');
const readRefused = (env) => { try { return JSON.parse(fs.readFileSync(refusedFile(env), 'utf8')); } catch { return undefined; } };
const forgetRefused = (env) => { try { fs.unlinkSync(refusedFile(env)); } catch { /* none was kept */ } };
function keepRefused(env, record) {
  try { fs.mkdirSync(path.dirname(refusedFile(env)), { recursive: true, mode: 0o700 }); fs.writeFileSync(refusedFile(env), JSON.stringify(record)); } catch { /* said another time */ }
}

/**
 * Puts a stale or visible sign-in task right on its own, with no step for the builder (#3459, #7034): called at
 * the listener's own startup, never on every poll, so a task already right is never rewritten again. A task made
 * with administrator rights refuses the change: a stale one is then stood in for by the account's own sign-in
 * entry, and the refusal is kept for `withTaskFix`. With no task at all, a listener that is on is given its start.
 * Returns true when something was newly put right.
 */
function fixStaleTask({ run = exec, platform = process.platform, env = process.env, cli = path.join(__dirname, 'cli.js'), register = registerTask } = {}) {
  if (platform !== 'win32') return false;
  const line = queryTask(run);
  if (line === undefined) {
    if (readState(env).on) register(true, { cli, run, platform, env });
    return false;
  }
  const stale = taskIsStale(line);
  if (!stale && !taskIsVisible(line)) { forgetRefused(env); dropRunEntry(run, env); return false; }
  const before = signInKind(env);
  const done = register(true, { cli, run, platform, env, fallback: stale });
  const kind = signInKind(env);
  if (done && !kind) { forgetRefused(env); return true; }
  const kept = readRefused(env);
  if (!kept || kept.line !== line || (kind === 'run' && !kept.said)) keepRefused(env, { line, said: kind === 'run' });
  return done && before !== 'run';
}

/** The sentence for a refused correction, the first time it is asked for; '' after that, or with nothing refused. */
function sayRefused(env = process.env) {
  const kept = readRefused(env);
  if (!kept || kept.said) return '';
  keepRefused(env, { ...kept, said: true });
  const means = taskIsStale(kept.line) ? ' Listening stops at the next restart, until your agent is opened here again.' : '';
  return `SipNShip: Windows would not let the task that starts the listener when you sign in be updated from here.${means} There is nothing for you to do: it is updated the next time you approve a Windows prompt for SipNShip.`;
}

const FIXER = path.join(__dirname, '..', 'scripts', 'machine', 'listener-task.ps1');

/** The listener's administrator runs, each putting a refused sign-in task right first: no prompt of its own (#7034). */
function withTaskFix(elevated, { env = process.env, platform = process.platform } = {}) {
  return (file, args, timeoutMs) => {
    if (platform !== 'win32' || !readRefused(env)) return elevated(file, args, timeoutMs);
    const payload = Buffer.from(JSON.stringify({ node: process.execPath, launcher: launcherFile(env), file, args }), 'utf8').toString('base64');
    return elevated(FIXER, ['-Payload', payload], timeoutMs);
  };
}

module.exports = { installedReleases, newestInstalled, taskRelease, launcherFile, launcherSource, writeLauncher, TASK, RUN_KEY, signInKind, registerTask, queryTask, taskIsStale, taskIsVisible, fixStaleTask, sayRefused, withTaskFix, FIXER };
