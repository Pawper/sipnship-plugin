'use strict';
// The listener moves itself to a newer plugin release (#2862). The plugin keeps each release in its own folder
// beside the others, and a program keeps running the one it was started from, so a fix to the listener or the wake
// reaches nobody until something starts it again. This is the rule, with no side effect but the two it is handed:
// look beside this copy for a newer release, and start the listener again from it.
const fs = require('fs');
const path = require('path');
const { spawn } = require('child_process');
const { versionOf } = require('./plugin-versions');

const VERSION = /^\d{1,4}\.\d{1,5}\.\d{1,6}$/;
const parts = (v) => v.split('.').map(Number);
const older = (a, b) => { const x = parts(a), y = parts(b); for (let i = 0; i < 3; i++) { if (x[i] !== y[i]) return x[i] < y[i]; } return false; };

// The release folder this copy runs from: .../sipnship/<version>/console.
const ownDir = (dir = __dirname) => path.resolve(dir, '..');
// The version this copy had when it started: read once, so a release folder the plugin has since cleaned away
// (the usual fate of an old copy that keeps running) never leaves the listener unable to tell it is behind (#3677).
const LOADED = versionOf(path.join(ownDir(), '.claude-plugin', 'plugin.json'));

// The newest release installed beside this copy that is newer than it, as { version, dir }; undefined when this is the newest or nothing can be read.
function newerBeside(dir = ownDir(), { loaded = dir === ownDir() ? LOADED : undefined } = {}) {
  const own = versionOf(path.join(dir, '.claude-plugin', 'plugin.json')) || loaded;
  if (!own) return undefined;
  let best;
  let names = [];
  try { names = fs.readdirSync(path.dirname(dir)); } catch { return undefined; }
  for (const n of names) {
    if (!VERSION.test(n)) continue;
    const d = path.join(path.dirname(dir), n);
    if (!fs.existsSync(path.join(d, 'console', 'cli.js'))) continue;
    // A folder that is only half unpacked is not a release yet: it must name the same version it is called.
    if (versionOf(path.join(d, '.claude-plugin', 'plugin.json')) !== n) continue;
    if (older(own, n) && (!best || older(best.version, n))) best = { version: n, dir: d };
  }
  return best;
}

// Start the listener again from `dir`, with no window and no tie to this one; true when it started.
function startFrom(dir, { env = process.env, spawnFn = spawn, execPath = process.execPath } = {}) {
  try {
    const child = spawnFn(execPath, [path.join(dir, 'console', 'cli.js'), 'listen'], { detached: true, stdio: 'ignore', windowsHide: true, env });
    if (child && typeof child.unref === 'function') child.unref();
    return !!child && child.pid !== undefined;
  } catch {
    return false;
  }
}

// At a listener's quiet moment: { moved: version } when it started the newer one (this copy then ends), { failed } when it could not (this copy keeps listening), {} when there is nothing newer.
function move({ dir = ownDir(), env = process.env, start = startFrom, loaded } = {}) {
  const next = newerBeside(dir, loaded === undefined ? undefined : { loaded });
  if (!next) return {};
  // The note goes first: the new copy may read it the moment it starts.
  leaveNote(next.version, env);
  if (start(next.dir, { env })) return { moved: next.version };
  return { failed: `release ${next.version} could not be started, so it keeps running ${versionOf(path.join(dir, '.claude-plugin', 'plugin.json')) || loaded || LOADED || 'its own release'}` };
}

// The one line the copy that moved leaves for the copy it started, so the new one can say "Now on 0.43.121"; read once.
const noteFile = (env = process.env) => path.join(require('./tokens').home(env), 'listen-moved.json');
function leaveNote(to, env = process.env) {
  try { fs.mkdirSync(path.dirname(noteFile(env)), { recursive: true, mode: 0o700 }); fs.writeFileSync(noteFile(env), JSON.stringify({ to, at: new Date().toISOString() })); } catch { /* the new copy just says nothing */ }
}
function takeNote(own, env = process.env) {
  let n;
  try { n = JSON.parse(fs.readFileSync(noteFile(env), 'utf8')); } catch { return undefined; }
  if (!n || n.to !== own) return undefined;
  try { fs.writeFileSync(noteFile(env), '{}'); } catch { /* left for the next start, which finds it is not for it */ }
  return `Now on ${own}`;
}

module.exports = { newerBeside, startFrom, move, ownDir, leaveNote, takeNote };
