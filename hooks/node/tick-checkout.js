'use strict';
// In a drive tick (SIPNSHIP_RUNNER_WAKE=1) every agent works in its own worktree (#7237): nothing is committed or
// switched in the main checkout, and nothing is committed on the default branch in any folder.
// scripts/tick-checkout-lib.sh holds the same rules in the same words, and the refusal of an edit.
const path = require('path');
const { spawnSync } = require('child_process');
const { calls, native, isDir } = require('./main-push');

const SUBS = /^(commit|checkout|switch|merge|rebase|reset|cherry-pick|revert|am|apply|pull|restore|rm|mv|add|stash)$/;

const git = (dir, ...args) => {
  const r = spawnSync('git', ['-C', dir, ...args], { encoding: 'utf8', windowsHide: true });
  return r.status === 0 ? (r.stdout || '').replace(/\r/g, '').replace(/\n+$/, '') : null;
};
const common = (dir) => git(dir, 'rev-parse', '--path-format=absolute', '--git-common-dir');

// The first git call to refuse, as "git SUB ...", else null.
function tickReason(cwd, root, command) {
  if (process.env.SIPNSHIP_RUNNER_WAKE !== '1' || !command.includes('git')) return null;
  const own = common(root);
  for (const c of calls(command, SUBS)) {
    let at = cwd;
    if (c.d) { at = path.resolve(cwd, native(c.d)); if (!isDir(at)) continue; }
    const rest = c.rest.join(' ');
    if (c.rest.includes('--abort') || c.rest.includes('--quit')) continue;
    if (c.sub === 'stash' && /^(list|show)( |$)/.test(rest)) continue;
    if (c.sub === 'apply' && c.rest.some((a) => /^--(check|stat|numstat|summary)$/.test(a))) continue;
    if (/^(add|rm|mv)$/.test(c.sub) && c.rest.some((a) => a === '-n' || a === '--dry-run')) continue;
    const here = common(at);
    if (here === null || here !== own) continue;
    const call = 'git ' + c.sub + (rest ? ' ' + rest : '');
    if (git(at, 'rev-parse', '--path-format=absolute', '--git-dir') === here) return call;
    if (c.sub === 'commit') {
      const head = git(at, 'symbolic-ref', '-q', '--short', 'refs/remotes/origin/HEAD');
      const def = head ? head.replace(/^origin\//, '') : 'main';
      if (git(at, 'symbolic-ref', '-q', '--short', 'HEAD') === def) return call;
    }
  }
  return null;
}

// What the hook says.
function tickWords(call) {
  return 'Blocked `' + call + '` because every agent of a tick works in its own worktree, and this would change the main checkout or commit on main; run it in your worktree (the one your brief names, made by `sh "$CLAUDE_PLUGIN_ROOT/scripts/drive/unit-worktree.sh" ISSUE words`), with `git -C PATH ...` or `cd PATH && git ...`.';
}

module.exports = { tickReason, tickWords };
