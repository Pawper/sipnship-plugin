'use strict';
// Every program the listener and its runs start gets a hidden window on Windows (#7033).
//
//   node tests/windows-hidden.js PLUGIN_FOLDER
//
// Prints one line per fault and exits 1 when there is any. It reads the console's own files, the drive's scripts
// and everything either of them requires, so a new file the listener loads is read too.

const fs = require('fs');
const path = require('path');

const plugin = path.resolve(process.argv[2]);
const HELPER = 'console/child.js';
// The one file allowed to show a window: the question it starts has to be seen by a person.
const SHOWN = { 'console/ask-window.js': 1 };

const rel = (file) => path.relative(plugin, file).split(path.sep).join('/');
const queue = [];
for (const dir of ['console', 'scripts/drive']) {
  const folder = path.join(plugin, dir);
  if (!fs.existsSync(folder)) continue;
  for (const name of fs.readdirSync(folder)) if (/\.[cm]?js$/.test(name)) queue.push(path.join(folder, name));
}

const faults = [];
const read = new Set();
while (queue.length) {
  const file = queue.pop();
  if (read.has(file)) continue;
  read.add(file);
  const text = fs.readFileSync(file, 'utf8');
  for (const [, wanted] of text.matchAll(/(?:\brequire\(|\bimport\(|\bfrom\s)\s*['"](\.{1,2}\/[^'"]+)['"]/g)) {
    const base = path.resolve(path.dirname(file), wanted);
    const found = [base, `${base}.js`, path.join(base, 'index.js')].find((f) => /\.[cm]?js$/.test(f) && fs.existsSync(f));
    if (found && found.startsWith(plugin + path.sep)) queue.push(found);
  }
  if (rel(file) === HELPER) continue;
  const lines = text.split(/\r?\n/);
  let shown = 0;
  lines.forEach((line, i) => {
    if (/(?:\brequire\(|\bimport\(|\bfrom\s)\s*['"](?:node:)?child_process['"]/.test(line)) {
      faults.push(`${rel(file)}:${i + 1} starts programs through child_process itself; require console/child.js instead, which hides the window`);
    }
    if (/\bwindowsHide\s*:(?!\s*true\b)/.test(line) && !(++shown <= (SHOWN[rel(file)] || 0))) {
      faults.push(`${rel(file)}:${i + 1} asks for a window that is not hidden`);
    }
  });
}

// The sign-in launcher is written out as text and runs with no helper beside it, so its own call is read here.
const launch = path.join(plugin, 'console', 'listen-launch.js');
if (fs.existsSync(launch)) {
  const source = require(launch).launcherSource(plugin);
  const starts = source.split('\n').filter((l) => /\b(spawn|spawnSync|execFile|execFileSync|exec|execSync)\(/.test(l));
  if (!starts.length || starts.some((l) => !/windowsHide: true/.test(l))) faults.push('console/listen-launch.js: the launcher it writes starts a program without windowsHide: true');
}

// The helper itself: each of the six calls, in the shapes they are made in, reaches child_process hidden.
const helper = path.join(plugin, HELPER);
if (fs.existsSync(helper)) {
  const cp = require('child_process');
  const got = [];
  for (const name of ['spawn', 'spawnSync', 'execFile', 'execFileSync', 'exec', 'execSync']) cp[name] = (...args) => { got.push(args); };
  const child = require(helper);
  const done = () => {};
  const cases = [
    ['spawn', ['node'], ['node', { windowsHide: true }]],
    ['spawn', ['node', ['a'], { detached: true }], ['node', ['a'], { windowsHide: true, detached: true }]],
    ['spawnSync', ['git', ['a']], ['git', ['a'], { windowsHide: true }]],
    ['execFileSync', ['git', ['a'], undefined], ['git', ['a'], { windowsHide: true }]],
    ['execFile', ['gh', ['a'], done], ['gh', ['a'], { windowsHide: true }, done]],
    ['execFile', ['gh', ['a'], { cwd: 'x' }, done], ['gh', ['a'], { windowsHide: true, cwd: 'x' }, done]],
    ['exec', ['git status', done], ['git status', { windowsHide: true }, done]],
    ['execSync', ['git status'], ['git status', { windowsHide: true }]],
    ['spawnSync', ['powershell', [], { windowsHide: false }], ['powershell', [], { windowsHide: false }]],
  ];
  for (const [name, args, want] of cases) {
    got.length = 0;
    child[name](...args);
    const same = got.length === 1 && got[0].length === want.length && got[0].every((v, i) => (typeof v === 'function' ? v === want[i] : JSON.stringify(v) === JSON.stringify(want[i])));
    if (!same) faults.push(`${HELPER}: ${name} passed on ${JSON.stringify(got[0])}, wanted ${JSON.stringify(want)}`);
  }
} else faults.push(`${HELPER} is missing`);

for (const fault of faults.sort()) console.log(fault);
process.exitCode = faults.length ? 1 : 0;
