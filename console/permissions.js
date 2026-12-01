'use strict';
// node console/cli.js permissions
//
// The one setup step that is the person's: the agent is not allowed to
// grant itself permissions, so this writes .claude/settings.json's allow
// rules when a person runs it in a terminal, merging with any rules
// already there, then commits the file and opens the pull request.

const fs = require('fs');
const path = require('path');
const { execFileSync } = require('child_process');

const COMMAND = 'node console/cli.js permissions';
const WHY = `The agent is not allowed to grant itself permissions, so this is the one setup step that is yours. When this project is connected to SipNShip, use the dashboard's Choose handle; without the service, run it yourself in a terminal: ${COMMAND}`;

// Each rule as the same sentence and line the app shows (spec 038), the commands
// it allows, and its default answer: every recommended grant defaults to yes.
// The rules sit in the order the file lists them; `show` is the order asked in.
const RULES = [
  { id: 'deploy', show: 4, sentence: 'Start a deploy', line: 'Put the finished app where your users use it', defaultYes: true, allow: [
    'Bash(gh workflow run deploy.yml:*)',
    'Bash(gh api -X POST repos/{owner}/{repo}/actions/workflows/deploy.yml/dispatches:*)'] },
  { id: 'queue', show: 1, sentence: 'Land finished changes through the queue', line: 'Let a checked, ready change join the app', defaultYes: true, allow: ['Bash(sh scripts/ci/merge-queue.sh:*)'] },
  { id: 'prs', show: 2, sentence: 'Open and check pull requests', line: 'Put a change up for review and look at how its checks went', defaultYes: true, allow: [
    'Bash(sh scripts/pr-open.sh:*)', 'Bash(sh scripts/pr-checks.sh:*)'] },
  { id: 'issues', show: 3, sentence: 'File issues and set their state', line: 'Write down a piece of work and mark where it stands', defaultYes: true, allow: [
    'Bash(sh scripts/issue-open.sh:*)', 'Bash(sh scripts/state.sh:*)'] },
  { id: 'tidy', show: 5, sentence: 'Tidy up ended work', line: 'Clear away the working copies of changes that have landed', defaultYes: true, allow: [
    'Bash(sh scripts/worktrees.sh:*)', 'Bash(sh scripts/decisions.sh:*)', 'Bash(sh scripts/next-number.sh:*)'] },
  { id: 'pages', show: 6, sentence: 'Build the status page', line: 'Refresh the one page that tells a new agent where the project stands', defaultYes: true, allow: [
    'Bash(sh scripts/ci/design-check.sh:*)', 'Bash(sh status/build.sh:*)', 'Bash(sh status/check.sh:*)',
    'Bash(node scripts/design/generate.mjs:*)'] },
];

// mergeSettings(existing, allow): the settings with every rule in allow
// added once to permissions.allow; every other key and rule is kept.
function mergeSettings(existing, allow) {
  const out = existing && typeof existing === 'object' ? JSON.parse(JSON.stringify(existing)) : {};
  if (!out.permissions || typeof out.permissions !== 'object') out.permissions = {};
  const list = Array.isArray(out.permissions.allow) ? out.permissions.allow : [];
  for (const r of allow) if (!list.includes(r)) list.push(r);
  out.permissions.allow = list;
  return out;
}

// answer(rule, typed): yes or no for what the person typed; Enter takes the default.
function answer(rule, typed) {
  const a = String(typed || '').trim().toLowerCase();
  return a === '' ? rule.defaultYes : a.startsWith('y');
}

// refusal(isTTY): the sentence to stop with when there is no terminal, else null.
function refusal(isTTY) {
  return isTTY ? null : WHY;
}

async function run(root, io = { stdin: process.stdin, stdout: process.stdout, stderr: process.stderr }) {
  const stop = refusal(Boolean(io.stdin.isTTY && io.stdout.isTTY));
  if (stop) { io.stderr.write(stop + '\n'); return 2; }
  const out = (s) => io.stdout.write(s + '\n');
  out('The agent is not allowed to grant itself permissions, so this is the one setup step that is yours.');
  out('Answer yes or no for each; Enter takes yes, which is what we recommend.\n');
  const rl = require('readline').createInterface({ input: io.stdin, output: io.stdout });
  const chosen = [];
  for (const r of RULES.slice().sort((a, b) => a.show - b.show)) {
    out(`${r.sentence}\n  ${r.line}`);
    const typed = await new Promise((resolve) => rl.question('  yes or no? ', resolve));
    if (answer(r, typed)) chosen.push(r);
  }
  rl.close();
  const entries = RULES.filter((r) => chosen.includes(r)).flatMap((r) => r.allow);
  if (!chosen.length) { out('Nothing chosen, so nothing was written.'); return 0; }
  const file = path.join(root, '.claude', 'settings.json');
  let existing = {};
  if (fs.existsSync(file)) {
    try { existing = JSON.parse(fs.readFileSync(file, 'utf8')); } catch (e) {
      io.stderr.write('.claude/settings.json could not be read, so it was left as it is.\n');
      return 1;
    }
  }
  fs.mkdirSync(path.dirname(file), { recursive: true });
  fs.writeFileSync(file, JSON.stringify(mergeSettings(existing, entries), null, 2) + '\n');
  out('Wrote .claude/settings.json.');
  const title = "Allow the agent the project's own commands";
  try {
    const git = (...a) => execFileSync('git', a, { cwd: root, stdio: 'inherit' });
    git('switch', '-c', 'allow-agent-commands');
    git('add', '.claude/settings.json');
    git('commit', '-m', title);
    git('push', '-u', 'origin', 'allow-agent-commands');
    const body = path.join(root, '.scratch', 'permissions-body.md');
    fs.mkdirSync(path.dirname(body), { recursive: true });
    fs.writeFileSync(body, 'Lets the agent run the commands chosen in the permissions step, so it no longer stops at them.\n');
    execFileSync('sh', ['scripts/pr-open.sh', title, body], { cwd: root, stdio: 'inherit' });
  } catch (e) {
    out(`Your choices are saved on this computer, but the change was not put up for review. On the project's page on GitHub, tap "Compare & pull request" if it shows one.`);
    return 0;
  }
  out("Next: restart the agent's session so the rules load.");
  return 0;
}

module.exports = { COMMAND, RULES, WHY, answer, mergeSettings, refusal, run };
