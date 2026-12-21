'use strict';
// A branch moved from outside its own worktree (#4822), kept in a file of its own.
const path = require('path');
const { words, splitCommands } = require('./text');

const unquote = (s) => s.replace(/["']/g, '');

// Returns what was found, or ''.
// root: this session's checkout; current: a function giving its branch name (read only when needed).
const MOVING_SUBS = /^(reset|checkout|switch|merge|rebase|pull|cherry-pick|revert|am|update-ref)$/;
function inside(root, p) {
  const norm = (x) => path.resolve(x.replace(/^\/([a-zA-Z])\//, '$1:/')).replace(/\\/g, '/').replace(/\/+$/, '').toLowerCase();
  const r = norm(root), q = norm(path.resolve(root.replace(/^\/([a-zA-Z])\//, '$1:/'), p.replace(/^\/([a-zA-Z])\//, '$1:/')));
  return q === r || q.startsWith(r + '/');
}
function branchMoveReason(command, root, current) {
  for (const raw of splitCommands(command)) {
    const [t, n] = words(unquote(raw));
    if (t[1] !== 'git') continue;
    let i = 2, other = '';
    while (i <= n && /^-/.test(t[i])) {
      const a = t[i];
      if (a === '-C' && root && !inside(root, t[i + 1] || '')) other = 'git -C ' + t[i + 1];
      if (/^--(git-dir|work-tree)(=|$)/.test(a)) {
        const v = a.includes('=') ? a.split('=')[1] : t[i + 1];
        if (a.startsWith('--git-dir') || !root || !inside(root, v || '')) other = a.split('=')[0] + ' ' + (v || '');
      }
      if (a === '-C' || a === '-c' || a === '--git-dir' || a === '--work-tree') i++;
      i++;
    }
    const sub = t[i];
    if (!sub) continue;
    const args = [];
    for (let j = i + 1; j <= n; j++) args.push(t[j]);
    const flags = args.filter((a) => /^-/.test(a));
    const pos = args.filter((a) => !/^-/.test(a));
    const has = (re) => flags.some((a) => re.test(a));
    if (sub === 'branch') {
      if (has(/^(--force|-[a-zA-Z]*[fD][a-zA-Z]*)$/)) return 'git branch ' + flags.join(' ');
      if (has(/^(--move|-[a-zA-Z]*[mM][a-zA-Z]*)$/) && (pos.length > 1 || other) && pos[0] !== current()) return 'git branch ' + flags.join(' ');
      continue;
    }
    if (sub === 'symbolic-ref') {
      if (pos.length > 1 || has(/^(-d|--delete)$/)) return 'git symbolic-ref';
      continue;
    }
    if (sub === 'update-ref') {
      const target = pos.find((a) => /^refs\/heads\//.test(a));
      if (target && target !== 'refs/heads/' + current()) return 'git update-ref ' + target;
      if (other) return other + ' update-ref';
      continue;
    }
    if ((sub === 'checkout' && has(/^-[a-zA-Z]*B[a-zA-Z]*$/)) || (sub === 'switch' && has(/^(-C|--force-create)$/))) {
      if (other) return other + ' ' + sub;
      if (pos[0] !== current()) return 'git ' + sub + ' ' + (sub === 'switch' ? '-C ' : '-B ') + (pos[0] || '');
      continue;
    }
    if (other && MOVING_SUBS.test(sub)) return other + ' ' + sub;
  }
  return '';
}

module.exports = { branchMoveReason };
