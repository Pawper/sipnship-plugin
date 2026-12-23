'use strict';
// SipNShip opens the pull request for an agent's small, passing change: the issue, the commit, the push and the
// pull request. The agent never holds the sign-in; this step does, and the agent only finishes its work.
// One script for every agent runtime; it prints one line of JSON.
//
//   node open-change.js PROJECT_FOLDER WORK_COPY [--base REF] [--goal TEXT] [--issue N --title TEXT] [--agent hermes --ask-file FILE] [--checked]
//
// Sent only when the change is small (few files, few lines), ordinary source or test (nothing about sign-in, money,
// deleting, setup or the project's own rules), its tests pass, and a new test of it fails without it.
// --checked says the caller has just run those two checks itself, so they are not run again.
// The pull request is not held for review: the project's own rules and checks decide whether it lands.
// Run from the project folder, so the project's own scripts/issue-open.sh and scripts/pr-open.sh do the writing.

const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawnSync } = require('child_process');
const { check: runTests, defaultBase } = require('./run-tests.js');
const { check: failingFirst, changedFiles } = require('./failing-first.js');
const noRun = require('./no-run-here.js');
const hermesFiles = require('./hermes-files.js');
const removedCode = require('./removed-code.js');

const MOST_FILES = 3;
const MOST_LINES = 80;
const ALLOWED = /\.(ts|tsx|js|jsx|mjs|cjs|css)$/;
const PROTECTED = /(^|\/)(\.[^/]+|node_modules|scripts|hooks|workflows|migrations|infra)(\/|$)|(^|\/)(package\.json|package-lock\.json|pnpm-lock\.yaml|wrangler\.toml|AGENTS\.md|CLAUDE\.md)$/;
const SENSITIVE = /auth|sign-?in|session|token|secret|billing|stripe|payment|delet|purge|permission/i;

function run(cwd, command, args, env) {
  const r = spawnSync(command, args, { cwd, encoding: 'utf8', timeout: 90000, env: { ...process.env, ...(env || {}) } });
  if (r.error || r.status !== 0) {
    const said = ((r.stderr || '') + (r.stdout || '') || (r.error && r.error.message) || `${command} failed`).split(/\s+/).join(' ');
    throw new Error(said.slice(-300));
  }
  return r.stdout.trim();
}

const git = (tree, args) => run(tree, 'git', ['-c', 'core.hooksPath=/dev/null', '-c', 'core.fsmonitor=false', '-C', tree, ...args]);

let shell;
function sh() {  // Git's own POSIX shell on Windows, where a bare `sh` may be missing
  if (shell) return shell;
  shell = spawnSync('sh', ['-c', 'true']).status === 0 ? 'sh' : 'C:/Program Files/Git/bin/sh.exe';
  return shell;
}

/** Why this change is not one to send up unattended, or null. */
function tooMuch(copy, base, paths) {
  if (!paths.length) return 'nothing changed';
  if (paths.length > MOST_FILES) return `it touches ${paths.length} files, more than a small job`;
  const outside = paths.find((p) => !ALLOWED.test(p) || PROTECTED.test(p));
  if (outside) return `it touches ${outside}, which is not ordinary source or test`;
  const touchy = paths.find((p) => SENSITIVE.test(p));
  if (touchy) return `it touches ${touchy}, which is about sign-in, money or deleting`;
  const lines = git(copy, ['diff', '--no-ext-diff', '--no-textconv', '--numstat', base]).split('\n').filter(Boolean)
    .reduce((sum, row) => sum + row.split('\t').slice(0, 2).reduce((s, n) => s + (/^\d+$/.test(n) ? Number(n) : 0), 0), 0)
    + paths.filter((p) => !git(copy, ['ls-files', p])).reduce((s, p) => s + fs.readFileSync(path.join(copy, p), 'utf8').split('\n').length, 0);
  return lines > MOST_LINES ? `it changes ${lines} lines, more than a small job` : null;
}

function titleOf(text) {
  let line = String(text).trim().split('\n')[0].split(/\s+/).join(' ');
  line = line.replace(/\b(close[sd]?|fix(e[sd])?|resolve[sd]?)\s+#/gi, 'about #');
  line = line.split(/(?<=\w)[.;:](\s|$)/)[0];
  return line.length <= 72 ? line : line.slice(0, 72).replace(/\s\S*$/, '');
}

/** The goal's first sentence, unless it reads as an instruction to a helper rather than what will differ. */
function plainTitle(goal, paths) {
  const title = titleOf(goal);
  if (title && !/#\d|\bissue\b|\bthe ask\b|^(implement|delegate|hand|fetch|read)\b/i.test(title)) return title;
  const names = [...new Set(paths.filter((p) => p.includes('/src/')).concat(paths).map((p) => p.split('/').pop()))].slice(0, 2);
  return `A small change to ${names.join(' and ')}`;
}

function bodyFile(text) {
  const file = path.join(fs.mkdtempSync(path.join(os.tmpdir(), 'sipnship-')), 'body.md');
  fs.writeFileSync(file, text);
  return file.replace(/\\/g, '/');
}

/** A spec that names one of the changed files, newest first; null when none does. */
function specFor(root, paths) {
  const dir = path.join(root, 'specs');
  if (!fs.existsSync(dir)) return null;
  const specs = fs.readdirSync(dir).sort().reverse().filter((n) => fs.existsSync(path.join(dir, n, 'spec.md')));
  for (const p of paths) {
    for (const n of specs) if (fs.readFileSync(path.join(dir, n, 'spec.md'), 'utf8').includes(p.split('/').pop())) return `specs/${n}`;
  }
  return null;
}

/** The real `gh`, for the two reads and the closing a Hermes change needs; a test passes its own. */
const realGh = (root) => (args) => spawnSync('gh', args, { cwd: root, encoding: 'utf8', timeout: 60000 });

/** A Hermes change that could not be held for the builder is closed with a comment; the branch stays and the job is left for Claude. */
function closeUnheld(gh, number, branch) {
  const why = 'SipNShip could not put a hold on this change, so it is closed: a change a Hermes agent wrote lands only when you release it. The branch is kept, and the job is left for Claude.';
  gh(['api', '-X', 'POST', `repos/{owner}/{repo}/issues/${number}/comments`, '-f', `body=${why}`]);
  gh(['api', '-X', 'PATCH', `repos/{owner}/{repo}/pulls/${number}`, '-f', 'state=closed']);
  const after = gh(['api', `repos/{owner}/{repo}/pulls/${number}`, '--jq', '.state']);
  if (!after || after.status !== 0 || String(after.stdout).trim() !== 'closed') return { opened: false, branch, sentence: `Change ${number} could not be held and could not be closed either, so it may still be open and could be landed: close it by hand now. The branch is ${branch}, and the job is left for Claude.` };
  return { opened: false, branch, sentence: `SipNShip closed change ${number} because it could not be held for you to release. The branch ${branch} is kept, and the job is left for Claude.` };
}

function openChange(root, copy, { base, goal = '', checked = false, issue: named = null, agent = null, ask = '', gh = null } = {}) {
  // A Hermes agent wrote this: the mark makes run-tests.js and failing-first.js refuse for as long as this runs, so nothing it wrote runs here.
  if (agent === 'hermes' && !noRun.marked()) return noRun.whileMarkedSync(() => openChange(root, copy, { base, goal, checked, issue: named, agent, ask, gh }));
  const hermes = agent === 'hermes';
  base = base || defaultBase(copy);
  const stays = (why) => ({ opened: false, sentence: `SipNShip did not send this to GitHub: ${why}. It stays in ${copy}.` });
  const paths = changedFiles(copy, base);
  const big = tooMuch(copy, base, paths) || (hermes ? hermesFiles.tooFar(paths, ask) : null);
  if (big) return stays(big);
  if (!checked && !hermes) {
    const tests = runTests(copy, base);
    if (tests.verdict !== 'passed') return stays('its tests do not pass here');
    const proof = failingFirst(copy, base);
    if (proof.verdict === 'missing') return stays(proof.reason);
  }
  // What the agent took away from what was there is said first on a held change; it does not set the job aside, since an issue can ask for a removal.
  const took = hermes ? removedCode.words(removedCode.removedFrom(copy, base, paths)) : '';
  // A named issue is the one this change closes, under its own title; with none, the change files its own.
  const title = named && named.title ? String(named.title).split(/\s+/).join(' ').slice(0, 120) : plainTitle(goal, paths);
  try {
    const branch = git(copy, ['rev-parse', '--abbrev-ref', 'HEAD']);
    if (['main', 'master', 'HEAD'].includes(branch)) throw new Error('the work copy is not on its own branch');
    let issue = named && named.number ? String(named.number) : null;
    if (!issue) {
      const words = bodyFile(`Touches: ${paths.join(' ')}\n\n${String(goal).trim() || title}\n\nFiled by SipNShip for Hermes.\n`);
      const filed = run(root, sh(), ['scripts/issue-open.sh', titleOf(title), words, 'state:ready'], { SIPNSHIP_AGENT: 'Hermes' });
      issue = (/(?:#|issues\/)(\d+)/.exec(filed) || [])[1];
      if (!issue) throw new Error(filed.slice(-300));
    }
    git(copy, ['reset', '-q', '--soft', base]);
    git(copy, ['add', '--', ...paths]);
    git(copy, ['commit', '-q', '-m', `${title}\n\nWritten by a local model through Hermes; ${hermes ? 'its tests have not been run on this computer.' : 'tests run by SipNShip.'}`]);
    git(copy, ['push', '-q', 'origin', `${branch}:refs/heads/${branch}`]);
    const spec = specFor(root, paths);
    const body = bodyFile(`${took ? `${took}\n\n` : ''}${title}. ${hermes ? noRun.WORDS : 'Written by a local model through Hermes; SipNShip ran its tests: they pass, and a new one fails without the change.'}\n\nCloses #${issue}\n\n${spec ? `Spec: ${spec}\n` : ''}`);
    // A Hermes change opens held (the hold, and the full checks, on from the first call) and the hold is read back.
    // A Hermes change is opened with the builder's own sign-in: the check that shows its new test fails without the change
    // runs only for an author who may write to the project, which SipNShip as author is not.
    const said = run(root, sh(), ['scripts/pr-open.sh', title, body, 'main', branch], hermes ? { PR_LABELS: 'queue:hold,ci:full', PR_OPEN_OWN: '1' } : undefined);
    const number = /(?:#|pull\/)(\d+)/.exec(said);
    if (!number) throw new Error(said.slice(-300));
    if (hermes) {
      const read = (gh || realGh(root))(['api', `repos/{owner}/{repo}/issues/${number[1]}`, '--jq', '[.labels[].name] | join(",")']);
      const labels = read && read.status === 0 ? String(read.stdout).trim().split(',') : [];
      if (!labels.includes('queue:hold')) return closeUnheld(gh || realGh(root), number[1], branch);
      return { opened: true, held: true, issue: Number(issue), pull: Number(number[1]), branch, sentence: `SipNShip opened change ${number[1]} for issue ${issue} and is holding it. ${took}${took ? ' ' : ''}${noRun.WORDS}` };
    }
    const note = spec ? '' : ' No spec names these files, so one check will ask for it.';
    return { opened: true, issue: Number(issue), pull: Number(number[1]), branch, sentence: `SipNShip opened change ${number[1]} for issue ${issue}; it lands when the project's checks pass.${note}` };
  } catch (error) {
    return { opened: false, sentence: `SipNShip could not finish sending this to GitHub: ${error.message}. The work stays in ${copy}.` };
  }
}

/** The command line that runs this for a Hermes round: the issue's words go in a file (Windows cuts a command line off near 32,000 characters). */
function openArgs(root, copy, { issue, title, body }) {
  const askFile = path.join(fs.mkdtempSync(path.join(os.tmpdir(), 'sipnship-ask-')), 'issue.txt');
  fs.writeFileSync(askFile, `${title}\n${body || ''}`);
  return { askFile, args: [__filename, root, copy, '--issue', String(issue), '--title', title, '--agent', 'hermes', '--ask-file', askFile] };
}

module.exports = { openChange, openArgs, tooMuch, titleOf, plainTitle, MOST_FILES, MOST_LINES };

if (require.main === module) {
  const args = process.argv.slice(2);
  const take = (flag) => { const at = args.indexOf(flag); return at >= 0 ? args.splice(at, 2)[1] : null; };
  const base = take('--base');
  const goal = take('--goal') || '';
  const number = take('--issue');
  const named = number ? { number: Number(number), title: take('--title') || '' } : null;
  const agent = take('--agent');
  const askFile = take('--ask-file');
  const ask = askFile ? fs.readFileSync(askFile, 'utf8') : '';
  const at = args.indexOf('--checked');
  const checked = at >= 0 && args.splice(at, 1).length === 1;
  if (args.length < 2) { process.stderr.write('usage: open-change.js PROJECT_FOLDER WORK_COPY [--base REF] [--goal TEXT] [--issue N --title TEXT] [--agent hermes --ask ISSUE_TEXT] [--checked]\n'); process.exit(2); }
  process.stdout.write(JSON.stringify(openChange(path.resolve(args[0]), path.resolve(args[1]), { base, goal, checked, issue: named, agent, ask })) + '\n');
}
