'use strict';
// A comment or an issue an agent writes with gh itself, where the project has a helper that posts it as
// SipNShip (the same check as direct_post_reason in hooks/scripts/worktree-lib.sh, and the same words).
const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawnSync } = require('child_process');
const { words, splitCommands } = require('./text');

const unquote = (s) => s.replace(/["']/g, '');
const braces = (c) => c.replace(/{owner}/g, 'OWNER').replace(/{repo}/g, 'REPO');

function reason(command) {
  for (const raw of splitCommands(braces(command))) {
    const [t, n] = words(unquote(raw));
    const first = t[1].replace(/.*[\/\\]/, '').replace(/\.exe$/, '');
    if (first !== 'gh') continue;
    if (t[2] === 'issue' && t[3] === 'comment') return 'gh issue comment';
    if (t[2] === 'pr' && t[3] === 'comment') return 'gh pr comment';
    if (t[2] === 'issue' && t[3] === 'create') return 'gh issue create';
    if (t[2] !== 'api') continue;
    let method = '', write = false, kind = '';
    for (let j = 3; j <= n; j++) {
      let a = t[j];
      if (a === '-X' || a === '--method') { method = t[j + 1].toUpperCase(); j++; continue; }
      if (/^--method=/.test(a)) { method = a.slice(9).toUpperCase(); continue; }
      if (/^(-f|-F|--field|--raw-field|--input)$/.test(a)) { write = true; j++; continue; }
      if (/^(--field|--raw-field|--input)=/.test(a) || /^-[fF]./.test(a)) { write = true; continue; }
      a = a.replace(/\?.*$/, '');
      if (/(^|\/)(issues|pulls)\/[^\/]+\/comments$/.test(a) || /(^|\/)(issues|pulls)\/comments(\/[^\/]+)?$/.test(a)) kind = 'gh api .../comments';
      else if (/(^|\/)issues$/.test(a)) kind = 'gh api .../issues';
    }
    if (!kind) continue;
    if (method !== '' ? method === 'GET' : !write) continue;
    return kind;
  }
  return '';
}

// connected(root): this project's repository is named in the tokens file a machine writes when it connects.
function connected(root) {
  const home = process.env.SIPNSHIP_HOME || path.join(os.homedir(), '.sipnship');
  let tokens;
  try { tokens = fs.readFileSync(path.join(home, 'tokens.json'), 'utf8').replace(/\s/g, ''); } catch (e) { return false; }
  const r = spawnSync('git', ['-C', root || '.', 'remote', 'get-url', 'origin'], { encoding: 'utf8', windowsHide: true });
  const m = /github\.com[:/]([^/]*)\/([^/\s]*)$/.exec((r.stdout || '').replace(/\r/g, '').trim());
  if (!m) return false;
  return tokens.includes('"fullName":"' + m[1] + '/' + m[2].replace(/\.git$/, '') + '"');
}

function said(hit) {
  if (/issue create|\/issues$/.test(hit)) {
    return 'Blocked `' + hit + '` because this project is connected to SipNShip, which files the issue as SipNShip rather than under your name; write the body to .scratch/body.md (first line "Touches: PATH") and run `sh scripts/issue-open.sh "TITLE" .scratch/body.md state:ready`.';
  }
  return 'Blocked `' + hit + '` because this project is connected to SipNShip, which posts a comment as SipNShip rather than under your name; write it to .scratch/comment.md and run `sh PLUGIN/scripts/drive/comment.sh NUMBER .scratch/comment.md` (PLUGIN is the path on the session brief\'s "Plugin:" line; it works for a pull request too).';
}

module.exports = { reason, connected, said };
