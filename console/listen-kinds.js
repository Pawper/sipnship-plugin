'use strict';
// What each kind of request runs, and nothing else: one fixed script from
// the repository or the plugin, with the parameter the rule passed. The
// service never names a script. Every function answers { outcome, facts }
// with a core outcome word and the kind's own facts; nothing from a
// script's output is passed on. `ctx` is injected so tests run none of it:
//   exec(cmd, args, { cwd, timeoutMs }) -> { status, stdout }   (no shell)
//   elevated(file, args, timeoutMs)     -> exit code, 87 when Windows' prompt was refused, 'timeout' when unanswered
//   step(name)                          -> reports 'asking' or 'running'
//   root, fullName, sleep(ms), now(), home

const fs = require('fs');
const path = require('path');
const permissions = require('./permissions');
const claudeCode = require('./claude-code');
const { addLinuxMachines } = require('./linux-machines');
const { PERMISSION_IDS, SCAN_FOLDERS } = require('./request-rules');

const PROMPT_WAIT_MS = 10 * 60000;
const ONLINE_WAIT_MS = 5 * 60000;
const RUN_WAIT_MS = 30 * 60000;
const POLL_MS = 15000;
const PLUGIN_SCRIPT = path.join(__dirname, '..', 'scripts', 'machine', 'antivirus-exclusions.ps1');
const RECORD_SCRIPT = path.join(__dirname, '..', 'scripts', 'machine', 'record-antivirus.ps1');
// How long the recording runs, while the builder starts a few programs; the dashboard's words say the same number.
const RECORD_SECONDS = 60;
const RESTART_SCRIPT = path.join(__dirname, '..', 'scripts', 'machine', 'restart-runners.ps1');
const PR_TITLE = "Allow the agent the project's own commands";
const PLACES_VARIABLE = 'SIPNSHIP_PLACES';
const WORKFLOW_VARIABLE = 'SIPNSHIP_WORKFLOW_MODELS';
const PAID_VARIABLE = 'SIPNSHIP_PAID_PROVIDERS';

const gh = (ctx, args) => ctx.exec('gh', args, { cwd: ctx.root, timeoutMs: 60000 });

async function elevatedRun(ctx, file, args, ms) {
  await ctx.step('asking');
  const code = await ctx.elevated(file, args, ms);
  if (code === 87) return { outcome: 'declined-windows', facts: {} };
  if (code === 'timeout') return { outcome: 'no-answer', facts: {} };
  await ctx.step('running');
  return code === 0 ? { ok: true } : { outcome: 'failed', facts: {} };
}

async function isAdmin(ctx) {
  const r = gh(ctx, ['api', `repos/${ctx.fullName}`, '--jq', '.permissions.admin']);
  return r.status === 0 && String(r.stdout).trim() === 'true';
}

// A name adds that one runner; digits add that many in one run, so Windows asks once for all of them and the antivirus exclusion.
// The queue's own place, which the same run may add (scripts/ci/add-runner.ps1): not one of the machines asked for.
const LANDING_NAME = /-landing$/;

async function addRunner(ctx, param) {
  // GitHub hands out a runner key only to an admin: say so before asking Windows for anything.
  if (!(await isAdmin(ctx))) return { outcome: 'no-admin', facts: {} };
  const count = /^[0-9]+$/.test(param) ? Number(param) : 0;
  // null when GitHub could not be read: an unread list never says a runner is missing.
  const read = () => {
    const s = gh(ctx, ['api', `repos/${ctx.fullName}/actions/runners`, '--paginate', '--jq', '.runners[] | [.name, .status] | @tsv']);
    return s.status === 0 ? String(s.stdout).split(/\r?\n/).filter(Boolean).map((l) => l.split('\t')) : null;
  };
  const listed = () => read() || [];
  const first = read();
  const before = new Set((first || []).map((r) => r[0]));
  const args = count ? ['-Count', String(count)] : ['-Name', param];
  const r = await elevatedRun(ctx, path.join(ctx.root, 'scripts', 'ci', 'add-runner.ps1'), args, RUN_WAIT_MS);
  if (!r.ok) {
    // The run ended with an error: say whether what was asked for is on GitHub all the same.
    const rows = r.outcome === 'failed' && (!count || first) ? read() : null;
    if (!rows) return r;
    const arrived = rows.filter((x) => (count ? !before.has(x[0]) && !LANDING_NAME.test(x[0]) : x[0] === param)).length;
    return { outcome: 'failed', facts: count ? { arrived: String(arrived) } : { runner: param, arrived: String(arrived) } };
  }
  const until = ctx.now() + ONLINE_WAIT_MS;
  for (;;) {
    const rows = listed();
    if (count) {
      // Which names the script picked is its own rule's; the new online ones are what to count.
      const online = rows.filter((x) => !before.has(x[0]) && !LANDING_NAME.test(x[0]) && x[1] === 'online').length;
      if (online >= count) { addLinuxMachines(ctx); return { outcome: 'done', facts: {} }; }
    } else if (rows.some((x) => x[0] === param && x[1] === 'online')) {
      addLinuxMachines(ctx);
      return { outcome: 'done', facts: { runner: param } };
    }
    if (ctx.now() >= until) return { outcome: 'not-online', facts: count ? {} : { runner: param } };
    await ctx.sleep(POLL_MS);
  }
}

async function removeRunner(ctx, name) {
  if (!(await isAdmin(ctx))) return { outcome: 'no-admin', facts: {} };
  const r = await elevatedRun(ctx, path.join(ctx.root, 'scripts', 'ci', 'remove-runner.ps1'), ['-Name', name], PROMPT_WAIT_MS);
  return r.ok ? { outcome: 'done', facts: { runner: name } } : r;
}

async function scan(ctx, action) {
  const root = `C:\\actions-runner-${ctx.fullName.split('/')[1]}`;
  const r = await elevatedRun(ctx, PLUGIN_SCRIPT, ['-Action', action, '-Root', root], PROMPT_WAIT_MS);
  return r.ok ? { outcome: 'done', facts: { folders: SCAN_FOLDERS.join(',') } } : r;
}

// One elevated recording of the antivirus, a fixed length; Windows asks once. The builder starts programs while it runs.
async function recordAntivirus(ctx) {
  const r = await elevatedRun(ctx, RECORD_SCRIPT, ['-Seconds', String(RECORD_SECONDS)], PROMPT_WAIT_MS + RECORD_SECONDS * 1000);
  if (!r.ok) return r;
  return { outcome: 'done', facts: { seconds: String(RECORD_SECONDS), ...readSummary(ctx) } };
}

// The two figures the script left beside the recording, when it could read it; anything else in the file is ignored.
function readSummary(ctx) {
  const dir = ctx.programData || process.env.ProgramData;
  if (!dir) return {};
  let text = '';
  try { text = fs.readFileSync(path.join(dir, 'sipnship', 'antivirus-summary.txt'), 'utf8'); } catch { return {}; }
  const out = {};
  const share = /^share=(\d{1,3})\s*$/m.exec(text);
  const programs = /^programs=([1-9]\d{0,3})\s*$/m.exec(text);
  if (share) out.share = share[1];
  if (programs) out.programs = programs[1];
  return out;
}

// A workflow dispatched with the person's own gh sign-in; done only when its run ends.
async function dispatch(ctx, workflow, ref) {
  await ctx.step('running');
  const started = ctx.now();
  const sent = gh(ctx, ['workflow', 'run', workflow, '--ref', ref]);
  if (sent.status !== 0) return { outcome: 'failed', facts: {} };
  const until = started + RUN_WAIT_MS;
  let run;
  while (ctx.now() < until) {
    await ctx.sleep(POLL_MS);
    const l = gh(ctx, ['run', 'list', '--workflow', workflow, '--branch', ref, '--limit', '3', '--json', 'databaseId,status,conclusion,createdAt']);
    let rows = [];
    try { rows = JSON.parse(l.stdout || '[]'); } catch { /* try again */ }
    run = rows.find((r) => Date.parse(r.createdAt) >= started - 30000);
    if (run && run.status === 'completed') break;
  }
  const facts = run && Number.isInteger(run.databaseId) ? { run: String(run.databaseId) } : {};
  return { outcome: run && run.status === 'completed' && run.conclusion === 'success' ? 'done' : 'failed', facts };
}

async function runMigration(ctx, param) {
  let ref = 'main';
  if (param !== 'main') {
    const r = gh(ctx, ['api', `repos/${ctx.fullName}/pulls/${param}`, '--jq', '.head.ref']);
    ref = String(r.stdout).trim();
    if (r.status !== 0 || !/^[A-Za-z0-9._\/-]{1,200}$/.test(ref)) return { outcome: 'failed', facts: {} };
  }
  return dispatch(ctx, 'migrate.yml', ref);
}

// The same merge the terminal command makes, written in a fresh worktree from main, committed, and opened as a pull request.
async function grantPermissions(ctx, param) {
  await ctx.step('running');
  const id = ctx.now().toString(36);
  const branch = `allow-agent-commands-${id}`;
  const dir = path.join(ctx.home, 'worktrees', branch);
  const git = (args, cwd = dir) => ctx.exec('git', args, { cwd, timeoutMs: 120000 });
  if (git(['fetch', 'origin', 'main'], ctx.root).status !== 0) return { outcome: 'failed', facts: {} };
  fs.mkdirSync(path.dirname(dir), { recursive: true });
  if (git(['worktree', 'add', '-b', branch, dir, 'origin/main'], ctx.root).status !== 0) return { outcome: 'failed', facts: {} };
  const ids = param.split(',').filter((i) => PERMISSION_IDS.includes(i));
  const allow = permissions.RULES.filter((r) => ids.includes(r.id)).flatMap((r) => r.allow);
  const file = claudeCode.settingsPath(dir);
  let existing = {};
  try { existing = JSON.parse(fs.readFileSync(file, 'utf8')); } catch { /* none yet */ }
  fs.mkdirSync(path.dirname(file), { recursive: true });
  fs.writeFileSync(file, JSON.stringify(claudeCode.mergeSettings(existing, allow), null, 2) + '\n');
  const body = path.join(dir, '.scratch', 'permissions-body.md');
  fs.mkdirSync(path.dirname(body), { recursive: true });
  fs.writeFileSync(body, 'Lets the agent run the commands chosen in the permissions step, so it no longer stops at them.\n');
  for (const args of [['add', claudeCode.SETTINGS_FILE], ['commit', '-m', PR_TITLE], ['push', '-u', 'origin', branch]]) {
    if (git(args).status !== 0) return { outcome: 'failed', facts: {} };
  }
  const pr = ctx.exec('sh', ['scripts/pr-open.sh', PR_TITLE, body], { cwd: dir, timeoutMs: 120000 });
  const n = String(pr.stdout).match(/\/pull\/(\d+)/);
  return pr.status === 0 ? { outcome: 'opened', facts: n ? { pr: n[1] } : {} } : { outcome: 'failed', facts: {} };
}

// The builder's saved order, kept in the repository's own settings so builds find a place while SipNShip is out of reach.
// The parameter already passed the order rule; it goes as one argument, never through a shell.
// Keeps the saved choice of who does each kind of work in the repository's own settings: one repository variable, and no
// file of the project's is touched.
async function setWorkflow(ctx, param) {
  await ctx.step('running');
  const r = gh(ctx, ['variable', 'set', WORKFLOW_VARIABLE, '--repo', ctx.fullName, '--body', param]);
  return { outcome: r.status === 0 ? 'done' : 'failed', facts: {} };
}

// Keeps what Maya allowed to spend on in the repository's own settings, for the drive to read before a paid job starts.
async function setPaidProviders(ctx, param) {
  await ctx.step('running');
  const r = gh(ctx, ['variable', 'set', PAID_VARIABLE, '--repo', ctx.fullName, '--body', param]);
  return { outcome: r.status === 0 ? 'done' : 'failed', facts: {} };
}

async function setPlaces(ctx, param) {
  await ctx.step('running');
  const r = gh(ctx, ['variable', 'set', PLACES_VARIABLE, '--repo', ctx.fullName, '--body', param]);
  return { outcome: r.status === 0 ? 'done' : 'failed', facts: {} };
}

// Around GitHub's runs (spec 012): land through the queue on this machine, deploy main from a clean copy with the Deploy
// workflow's own steps, restart this repository's runner services. Each runs once, from the repository's own fixed script.
async function landHere(ctx) {
  await ctx.step('running');
  const r = ctx.exec('sh', ['scripts/ci/merge-queue.sh', '--drain'], { cwd: ctx.root, timeoutMs: RUN_WAIT_MS });
  return { outcome: r.status === 0 ? 'done' : 'failed', facts: {} };
}

async function deployHere(ctx) {
  await ctx.step('running');
  const git = (args, cwd) => ctx.exec('git', args, { cwd, timeoutMs: 120000 });
  const dir = path.join(ctx.home, 'worktrees', `deploy-here-${ctx.now().toString(36)}`);
  if (git(['fetch', 'origin', 'main'], ctx.root).status !== 0) return { outcome: 'failed', facts: {} };
  fs.mkdirSync(path.dirname(dir), { recursive: true });
  if (git(['worktree', 'add', '--detach', dir, 'origin/main'], ctx.root).status !== 0) return { outcome: 'failed', facts: {} };
  try {
    const r = ctx.exec('sh', ['scripts/ci/deploy-here.sh'], { cwd: dir, timeoutMs: RUN_WAIT_MS });
    return { outcome: r.status === 0 ? 'done' : 'failed', facts: {} };
  } finally {
    git(['worktree', 'remove', '--force', dir], ctx.root);
  }
}

async function restartRunners(ctx) {
  await ctx.step('running');
  const repo = ctx.fullName.split('/')[1] || '';
  if (!/^[A-Za-z0-9._-]{1,100}$/.test(repo)) return { outcome: 'failed', facts: {} };
  const r = ctx.exec('powershell', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', RESTART_SCRIPT, '-Repo', repo], { cwd: ctx.root, timeoutMs: PROMPT_WAIT_MS });
  return { outcome: r.status === 0 ? 'done' : 'failed', facts: {} };
}

// The listener tries its move to the newer release beside it again at once, instead of waiting for its next quiet moment.
// The loop that holds this context ends the old copy after the answer is sent. When it cannot, the answer says why in one of two fixed words.
async function restartListener(ctx) {
  await ctx.step('running');
  if (typeof ctx.moveListener !== 'function') return { outcome: 'failed', facts: {} };
  const mv = ctx.moveListener();
  if (mv && mv.moved) return { outcome: 'done', facts: {} };
  return { outcome: 'failed', facts: { why: mv && mv.failed ? 'not-started' : 'nothing-newer' } };
}

// "Join all my projects" (spec 012): fetch, join or undo one project by its repository id; the machine checks the id again as data.
async function joinRequest(ctx, kind, param) {
  await ctx.step('running');
  return require('./join-all').request(kind, param, { env: ctx.env || process.env, machine: ctx.machine });
}

// Cut a release (spec 040): the plugin's own release script, run once from the project's folder. It opens the release's pull
// request for the queue to land; nothing is merged or tagged here. The version is read from its one line, as a number.
const RELEASE_SCRIPT = path.join(__dirname, '..', 'scripts', 'release', 'prepare.sh');
async function cutRelease(ctx) {
  await ctx.step('running');
  const r = ctx.exec('sh', [RELEASE_SCRIPT], { cwd: ctx.root, timeoutMs: RUN_WAIT_MS });
  const line = String(r.stdout).split(/\r?\n/).filter((l) => /^release: /.test(l)).pop() || '';
  const m = /^release: (?:opened pull request #\d+ for |)(\d{1,4}\.\d{1,4}\.\d{1,6})(?: is (?:already )?open|\s|$)/.exec(line);
  const opened = /^release: opened pull request #\d+ for /.test(line) || /^release: \d[\d.]* is (?:already )?open/.test(line);
  if (r.status !== 0 || !opened) return { outcome: 'failed', facts: {} };
  return { outcome: 'done', facts: m ? { version: m[1] } : {} };
}

const loginOf = (ctx) => (typeof ctx.login === 'function' ? ctx.login() : require('./instructions').ghLogin());

async function handOffRequest(ctx) {
  await ctx.step('running');
  const ok = require('./instructions').handOff({ env: ctx.env || process.env, repoId: ctx.repoId, who: loginOf(ctx), now: ctx.now });
  return { outcome: ok ? 'done' : 'failed', facts: {} };
}

async function stopInstruction(ctx, id) {
  await ctx.step('running');
  const r = require('./instructions').stopOne({ env: ctx.env || process.env, repoId: ctx.repoId, id, who: loginOf(ctx), now: ctx.now });
  return { outcome: r === 'unknown' ? 'failed' : 'done', facts: {} };
}

const KIND_RUNNERS = {
  'cut-release': (c) => cutRelease(c),
  'hand-off': (c) => handOffRequest(c),
  'stop-instruction': (c, p) => stopInstruction(c, p),
  'try-model': (c, p) => require('./model-request').tryModel(c, p),
  'use-second': (c) => require('./model-request').useSecondChoice(c),
  'install-model': (c, p) => require('./model-request').installModel(c, p),
  'remove-model': (c, p) => require('./model-request').removeModel(c, p),
  'restart-listener': (c) => restartListener(c),
  'land-here': (c) => landHere(c),
  'deploy-here': (c) => deployHere(c),
  'restart-runners': (c) => restartRunners(c),
  'set-places': (c, p) => setPlaces(c, p),
  'set-workflow': (c, p) => setWorkflow(c, p),
  'set-paid-providers': (c, p) => setPaidProviders(c, p),
  'add-runner': (c, p) => addRunner(c, p),
  'remove-runner': (c, p) => removeRunner(c, p),
  'grant-permissions': (c, p) => grantPermissions(c, p),
  'run-migration': (c, p) => runMigration(c, p),
  deploy: (c) => dispatch(c, 'deploy.yml', 'main'),
  'scan-skip': (c) => scan(c, 'Add'),
  'scan-again': (c) => scan(c, 'Remove'),
  'record-antivirus': (c) => recordAntivirus(c),
  'fetch-project': (c, p) => joinRequest(c, 'fetch-project', p),
  'join-project': (c, p) => joinRequest(c, 'join-project', p),
  'undo-join': (c, p) => joinRequest(c, 'undo-join', p),
};

// perform(kind, param, ctx): the kind's fixed script, or a refusal when the kind is not on the list.
async function perform(kind, param, ctx) {
  const run = KIND_RUNNERS[kind];
  if (!run) return { outcome: 'refused', facts: {} };
  try {
    return await run(ctx, param);
  } catch {
    return { outcome: 'failed', facts: {} };
  }
}

module.exports = { perform, RELEASE_SCRIPT, PLUGIN_SCRIPT, RECORD_SCRIPT, RECORD_SECONDS, RESTART_SCRIPT, PR_TITLE, KIND_RUNNERS };
