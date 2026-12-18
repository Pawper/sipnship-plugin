'use strict';
// Git runs commands named in its own settings (core.fsmonitor, diff.external, textconv, filters, hooks). A Hermes round's
// agent could write them, so after it ends and before any git command is run, the files those settings live in are
// compared by plain reads with what they were before it started. Any difference: the job is set aside and no git runs.

const crypto = require('crypto');
const fs = require('fs');
const path = require('path');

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
  const hooks = [mine.dir, mine.common, theirs.dir, theirs.common].filter(Boolean).map((d) => hooksOf(path.join(d, 'hooks')));
  return JSON.stringify({ files: [...new Set(files)].map((f) => `${f}:${sha(f)}`), hooks, mine, theirs });
}

module.exports = { guard, gitDirs, sha };
