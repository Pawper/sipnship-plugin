'use strict';
// The signed-in tools this computer already has, started without a shell of the caller's making. A tool is taken
// from the computer's own path, never from the project (spec 050: the script runs nothing from the project), its
// input is closed so a password prompt ends instead of waiting, and every call is bounded.
const fs = require('fs');
const path = require('path');
const { spawnSync } = require('child_process');

const inside = (dir, folder) => {
  const rel = path.relative(folder, dir);
  return rel === '' || (!rel.startsWith('..') && !path.isAbsolute(rel));
};

// The program's full path, or nothing. Folders of the project (a node_modules/.bin in it) are passed over.
function find(name, { env = process.env, not = [] } = {}) {
  const dirs = String(env.PATH || env.Path || '').split(path.delimiter).filter((d) => d && path.isAbsolute(d) && !not.some((f) => inside(d, f)));
  const ends = process.platform === 'win32' ? ['.exe', '.cmd', '.bat'] : [''];
  for (const dir of dirs) {
    for (const end of ends) {
      const full = path.join(dir, name + end);
      try { if (fs.statSync(full).isFile()) return full; } catch { /* not there */ }
    }
  }
  return null;
}

// Characters an argument may hold when it goes by way of cmd.exe; nothing that ends or joins a command there.
const SAFE = /^[A-Za-z0-9_.,=?/\\: -]*$/;

function run(program, args, { cwd, env, seconds = 60 } = {}) {
  const options = { cwd, env, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'], timeout: seconds * 1000, windowsHide: true, maxBuffer: 16 * 1024 * 1024 };
  let r;
  if (/\.(cmd|bat)$/i.test(program)) {
    if (!args.every((a) => SAFE.test(a)) || /["%&|<>^]/.test(program)) return { ok: false, out: '', err: 'an argument could not be passed safely' };
    const line = [program, ...args].map((a) => `"${a}"`).join(' ');
    r = spawnSync(process.env.ComSpec || 'cmd.exe', ['/d', '/s', '/c', `"${line}"`], { ...options, windowsVerbatimArguments: true });
  } else r = spawnSync(program, args, options);
  return { ok: !r.error && r.status === 0, out: r.stdout || '', err: r.stderr || (r.error ? String(r.error.message) : '') };
}

// The first JSON value in a tool's output, whatever it says around it; undefined when there is none.
function json(text) {
  const from = String(text).search(/[[{]/);
  if (from < 0) return undefined;
  for (let to = text.length; to > from; to -= 1) {
    if (text[to - 1] !== ']' && text[to - 1] !== '}') continue;
    try { return JSON.parse(text.slice(from, to)); } catch { /* shorter */ }
  }
  return undefined;
}

// Every string under a key anywhere in a value: the tools wrap their rows differently by version and caller.
function valuesOf(value, key, into = []) {
  if (value && typeof value === 'object') {
    for (const [k, v] of Object.entries(value)) {
      if (k === key && typeof v === 'string') into.push(v);
      else valuesOf(v, key, into);
    }
  }
  return into;
}

module.exports = { find, run, json, valuesOf };
