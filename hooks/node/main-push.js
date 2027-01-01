'use strict';
// Nothing reaches the default branch except through the project's queue: a push that would move it is refused in
// every form (named, refspec, upstream, HEAD, from any folder), and so is a new worktree whose branch would follow it.
// scripts/main-push-lib.sh holds the same rules in the same words.
const fs = require('fs');
const path = require('path');
const { spawnSync } = require('child_process');
const { words, splitCommands } = require('./text');

// An MSYS path (/c/work/app) as Windows writes it.
const native = (p) => (process.platform === 'win32' && /^\/[a-zA-Z]\//.test(p) ? p[1].toUpperCase() + ':' + p.slice(2) : p);
const isDir = (p) => { try { return fs.statSync(p).isDirectory(); } catch (e) { return false; } };
const isAbs = (p) => /^(\/|~|[A-Za-z]:)/.test(p);

// The command's git calls of the subcommands wanted (push, checkout, switch and worktree by default), each with the
// folder it runs in.
function calls(command, wanted = /^(push|checkout|switch|worktree)$/) {
  const out = [];
  let dir = '';
  for (const line of splitCommands(command)) {
    const [t, n] = words(line.replace(/["']/g, ''));
    const first = t[1].replace(/.*[\/\\]/, '').replace(/\.exe$/, '');
    if (first === 'cd' && n >= 2) { dir = isAbs(t[2]) || dir === '' ? t[2] : dir + '/' + t[2]; continue; }
    if (first !== 'git') continue;
    let d = dir, pd = '', i = 2;
    while (i <= n && t[i].startsWith('-')) {
      if (t[i] === '-C' && i < n) { d = isAbs(t[i + 1]) || d === '' ? t[i + 1] : d + '/' + t[i + 1]; i += 2; continue; }
      if (t[i] === '-c' && i < n) { if (t[i + 1].startsWith('push.default=')) pd = t[i + 1].slice('push.default='.length); i += 2; continue; }
      i++;
    }
    if (i > n || !wanted.test(t[i])) continue;
    out.push({ sub: t[i], d, pd, rest: t.slice(i + 1, n + 1).filter((a) => a !== '') });
  }
  return out;
}

// { kind: 'push' | 'worktree', call } for the first call to refuse, else null. Only a project with the queue script
// is held to it, read in the folder the call runs in.
function mainPushReason(cwd, command) {
  if (!/push|worktree/.test(command)) return null;
  let abAt = '', ab = '', au = '';
  for (const c of calls(command)) {
    let at = cwd;
    if (c.d) { const to = path.resolve(cwd, native(c.d)); if (isDir(to)) at = to; }
    const git = (...args) => {
      const r = spawnSync('git', ['-C', at, ...args], { encoding: 'utf8', windowsHide: true });
      return r.status === 0 ? (r.stdout || '').replace(/\r/g, '').replace(/\n+$/, '') : null;
    };
    const has = (ref) => git('rev-parse', '-q', '--verify', ref) !== null;
    const top = git('rev-parse', '--show-toplevel');
    if (top === null) continue;
    if (c.sub === 'checkout' || c.sub === 'switch') { // the branch a later push in this same command runs on
      let made = '', up = '', make = '', track = true, file = false;
      for (const a of c.rest) {
        if (make === 'next') { made = a; make = 'done'; continue; }
        if (/^(-b|-B|-c|-C|--create|--orphan)$/.test(a)) make = 'next';
        else if (a === '--no-track') track = false;
        else if (a === '--') file = true;
        else if (a.startsWith('-')) continue;
        else if (make === 'done') { if (a.startsWith('origin/')) up = a.slice('origin/'.length); }
        else if (!made && !file && has('refs/heads/' + a)) made = a;
      }
      if (made) { abAt = top; ab = made; au = track ? up : ''; }
      continue;
    }
    if (!fs.existsSync(path.join(top, 'scripts', 'ci', 'merge-queue.sh'))) continue;
    let branch = git('symbolic-ref', '-q', '--short', 'HEAD') || '';
    let up = '';
    if (top === abAt) { branch = ab; up = au; }
    // The default branch the remote already has: a remote with no such branch yet has nothing to move.
    const namesOf = (remote) => {
      const head = git('symbolic-ref', '-q', '--short', `refs/remotes/${remote}/HEAD`);
      return (head ? [head.slice(remote.length + 1)] : ['main', 'master']).filter((n) => has(`refs/remotes/${remote}/${n}`));
    };
    let names = [];
    const moves = (b) => {
      const s = (b || '').replace(/^refs\/heads\//, '').replace(/^heads\//, '');
      return s !== '' && (s.includes('*') || names.includes(s));
    };
    if (c.sub === 'worktree') {
      if (c.rest[0] !== 'add') continue;
      names = namesOf('origin');
      const make = c.rest.some((a) => a === '-b' || a === '-B');
      const from = c.rest.some((a) => /^(refs\/remotes\/)?origin\//.test(a) && moves(a.replace(/^.*origin\//, '')));
      if (make && from && !c.rest.includes('--no-track')) return { kind: 'worktree', call: 'git worktree ' + c.rest.join(' ') };
      continue;
    }
    let remote = '', specs = [], all = false, dry = false, tags = false, skip = false;
    for (const a of c.rest) {
      if (skip) { skip = false; continue; }
      if (a === '-n' || a === '--dry-run') dry = true;
      else if (a === '--all' || a === '--mirror' || a === '--branches') all = true;
      else if (a === '--tags') tags = true;
      else if (/^(-o|--push-option|--receive-pack|--exec|--repo)$/.test(a)) skip = true;
      else if (/^([0-9]?>|<)/.test(a)) break;
      else if (a.startsWith('-')) continue;
      else if (!remote) remote = a;
      else specs.push(a);
    }
    if (dry) continue;
    if (!remote) remote = git('config', `branch.${branch}.remote`) || '';
    if (git('remote', 'get-url', remote || 'origin') === null) remote = 'origin'; // an address in place of a name
    remote = remote || 'origin';
    names = namesOf(remote);
    if (!names.length) continue;
    let hit = all;
    if (!specs.length && !tags && !all) {
      specs = (git('config', '--get-all', `remote.${remote}.push`) || '').split('\n').filter(Boolean);
      if (!specs.length) {
        const pd = c.pd || git('config', 'push.default') || '';
        if (pd === 'matching') hit = true;
        else if (pd === 'upstream' || pd === 'tracking') hit = moves(up || git('config', `branch.${branch}.merge`));
        else if (pd !== 'nothing') hit = moves(branch);
      }
    }
    for (const raw of specs) {
      const r = raw.replace(/^\+/, '');
      if (r === ':') { hit = true; continue; }
      let dst = r.includes(':') ? r.slice(r.indexOf(':') + 1) : r;
      if (dst === 'HEAD' || dst === '@') dst = branch;
      if (moves(dst)) hit = true;
    }
    if (hit) return { kind: 'push', call: 'git push' + (c.rest.length ? ' ' + c.rest.join(' ') : '') };
  }
  return null;
}

// What the hook says.
function mainPushWords({ kind, call }) {
  if (kind === 'worktree') return 'Blocked `' + call + '` because the new branch would follow main, so a later bare push could move main; add `--no-track`, as in `git worktree add --no-track -b task-name path origin/main`.';
  return 'Blocked `' + call + '` because it would move main directly, and nothing reaches main except through the queue, which runs the checks first; commit on a branch of your own, push it with `git push -u origin HEAD` from that branch, and open a pull request.';
}

module.exports = { mainPushReason, mainPushWords, calls, native, isDir };
