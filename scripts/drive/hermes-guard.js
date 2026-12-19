'use strict';
// Git runs commands named in its own settings (core.fsmonitor, diff.external, textconv, filters, hooks). A Hermes round's
// agent could write them, so after it ends and before any git command is run, the files those settings live in are
// compared by plain reads with what they were before it started. Any difference: the job is set aside and no git runs.

const crypto = require('crypto');
const fs = require('fs');
const path = require('path');
const { sameConfig, keysOf } = require('./hermes-git-lines.js');

const sha = (file) => {
  try { return crypto.createHash('sha1').update(fs.readFileSync(file)).digest('hex'); } catch { return 'none'; }
};

/** A folder's git directory and its common one, read from its `.git` (a folder, or a file naming one). */
function gitDirs(folder) {
  const dot = path.join(folder, '.git');
  try {
    if (fs.statSync(dot).isDirectory()) return { dir: dot, common: dot };
    const dir = path.resolve(folder, fs.readFileSync(dot, 'utf8').replace(/^gitdir:/, '').trim());
    let common = dir;
    try { common = path.resolve(dir, fs.readFileSync(path.join(dir, 'commondir'), 'utf8').trim()); } catch { /* its own */ }
    return { dir, common };
  } catch { return { dir: null, common: null }; }
}

/**
 * The files a git config pulls in (include.path, and every includeIf.*.path: which condition holds is not told, so each is read), by plain
 * reads, followed through the files they include in turn. A relative path is relative to the file naming it; ~/ is the home folder.
 * An include that cannot be read stays in the list (its hash then says so, as for an unreadable config).
 */
function includesOf(configFile, seen = new Set(), depth = 0) {
  const out = [];
  let text;
  try { text = fs.readFileSync(configFile, 'utf8'); } catch { return out; }
  const keys = keysOf(text);
  for (const k of Object.keys(keys)) {
    if (!(k === 'include.path' || /^includeif\..+\.path$/.test(k))) continue;
    let v = keys[k].replace(/^"(.*)"$/, '$1');
    if (!v) continue;
    if (/^~[\\/]/.test(v)) v = path.join(require('os').homedir(), v.slice(2));
    const f = path.resolve(path.dirname(configFile), v);
    if (seen.has(f)) continue;
    seen.add(f);
    out.push(f);
    if (depth < 10) out.push(...includesOf(f, seen, depth + 1));
  }
  return out;
}

const hooksOf = (dir) => {
  try { return fs.readdirSync(dir).sort().map((n) => `${n}:${sha(path.join(dir, n))}`).join(','); } catch { return 'none'; }
};

/** What decides what git runs, for the project's folder and the work copy, as one string to compare. */
function guard(root, copy) {
  const mine = gitDirs(copy);
  const theirs = gitDirs(root);
  const files = [path.join(copy, '.git')];
  for (const g of [mine, theirs]) {
    if (!g.dir) continue;
    for (const f of [path.join(g.dir, 'config'), path.join(g.dir, 'config.worktree'), path.join(g.dir, 'info', 'attributes'), path.join(g.dir, 'commondir'), path.join(g.dir, 'gitdir'), path.join(g.common, 'config'), path.join(g.common, 'info', 'attributes')]) files.push(f);
  }
  // Files the project's settings include are read like the settings themselves.
  const seen = new Set();
  for (const f of [...new Set(files)]) if (/^config(\.worktree)?$/.test(path.basename(f))) for (const inc of includesOf(f, seen)) files.push(inc);
  const hooks = [mine.dir, mine.common, theirs.dir, theirs.common].filter(Boolean).map((d) => hooksOf(path.join(d, 'hooks')));
  // The text of each project config is kept beside its hash, so a later reading can tell git's own tracking lines from a change.
  const texts = {};
  for (const f of new Set(files)) if (path.basename(f) === 'config') { try { texts[f] = fs.readFileSync(f, 'utf8'); } catch { /* unreadable: its hash says so */ } }
  return JSON.stringify({ files: [...new Set(files)].map((f) => `${f}:${sha(f)}`), texts, hooks, mine, theirs });
}

/**
 * Are two readings of guard() the same? Exactly when every file, hook and folder is the same, except that a config differing only by the
 * lines git writes by itself with tracking (hermes-git-lines.js, the rule the hold uses too) is the same. Anything else, any other file,
 * a config that cannot be read as plain lines: not the same. Plain reads only.
 */
function sameGuard(a, b) {
  if (a === b) return true;
  let x;
  let y;
  try { x = JSON.parse(a); y = JSON.parse(b); } catch { return false; }
  if (JSON.stringify([x.hooks, x.mine, x.theirs]) !== JSON.stringify([y.hooks, y.mine, y.theirs])) return false;
  if (x.files.length !== y.files.length) return false;
  for (let i = 0; i < x.files.length; i += 1) {
    if (x.files[i] === y.files[i]) continue;
    const f = x.files[i].replace(/:[^:]*$/, '');
    if (f !== y.files[i].replace(/:[^:]*$/, '') || path.basename(f) !== 'config' || !(f in x.texts) || !(f in y.texts)) return false;
    if (!sameConfig(x.texts[f], y.texts[f])) return false;
  }
  return true;
}

module.exports = { guard, sameGuard, gitDirs, sha, includesOf };
