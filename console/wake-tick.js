'use strict';
// One drive look at a time, started by a wake (specs/030-plugin-wake, "One tick at a time per repository").
//
// A wake while a look runs is remembered as one pending wake: any number of them collapse to one, and it runs
// after the look ends. The look itself is what the timed drive does, with this machine's own sign-ins: the plan
// and the approval with plain scripts and no model (wake-check.sh), and only when something is approved, one
// headless look of the drive. A wake the timed drive already handled finds the round started and ends there.
// The service learns three facts on the way, through `report`: the wake was taken, one waits behind the look,
// and the look ended. Nothing the service sent is ever run: a wake carries no instruction.

const fs = require('fs');
const path = require('path');
const { spawn, execFileSync } = require('child_process'); const held = require('./wake-held');

/** The longest a look may run, as the runner wake allows: its agents work for up to ninety minutes. */
const TICK_MAX_MS = 100 * 60000;
/** A lock older than this is from a look that did not end cleanly, and is taken over. */
const LOCK_STALE_MS = TICK_MAX_MS + 10 * 60000;
const PROMPT = '/sipnship:project-drive';

/**
 * The last `n` folders of a filesystem path, forward-slashed, with any drive letter dropped: the part of the
 * plugin's own installed path that never varies with how the rest of it is spelled (#3462). Undefined (empty
 * string) only when the path itself is empty.
 */
function pathTail(p, n = 4) {
  const parts = String(p || '').split(/[\\/]+/).filter(Boolean);
  const rest = parts[0] && /^[A-Za-z]:$/.test(parts[0]) ? parts.slice(1) : parts;
  return rest.slice(-n).join('/');
}

/**
 * What the headless look may run without a person to answer a prompt (#3426). A look is a print-mode session: any
 * command not already allowed is refused, and a project whose own settings allow only its own scripts refused the
 * plugin's, so the look ended at its first step and started nothing. The plugin's scripts, the project's, and the
 * gh, git and node calls they make are named here, so the look no longer depends on what the project allowed.
 * A rule ending in a colon and star matches a whole command word, never the middle of a path, so the path rules end
 * in a plain star (#3447). The plugin's own rules begin with a star and end with the tail of its installed path
 * (read here, never hard-coded), so a drive letter spelled the shell's way (`/c/...`) or a quoted path matches the
 * same rule as the plain, unquoted `C:/...` form (#3462) — every spelling in the issue's own comparison table.
 * On Windows the shell reads the arguments, so each is quoted.
 */
function lookAllowedTools(plugin, platform) {
  const tail = pathTail(plugin);
  const rules = ['Bash(gh:*)', 'Bash(git:*)', 'Bash(sh scripts/*)', 'Bash(node scripts/*)'];
  if (tail) rules.push(`Bash(sh *${tail}/scripts/*)`, `Bash(node *${tail}/*)`, `Bash(sh *${tail}/hooks/scripts/*)`);
  const list = [...new Set(rules)];
  return ['--allowedTools', ...(platform === 'win32' ? list.map((x) => `"${x}"`) : list)];
}

/**
 * A command's whole process tree ends when the command itself does (#3434): on Windows, `child.kill()` alone signals
 * only the one process it names, which with `shell: true` (the look's own `claude` call) is the `cmd.exe` wrapper,
 * never the coding agent it started, and never whatever the agent itself spawned (a background shell command, a
 * nested look). Those are left running, invisibly spending the machine's own time and GitHub's budget, after the
 * look that started them has already given up and the drive's next tick has moved on. `taskkill /T` ends the named
 * process and everything it is still a parent of; elsewhere, ending the one process is enough, since nothing here
 * spawns a shell to wrap it.
 */
function killTree(pid, platform, run = execFileSync) {
  if (!pid) return;
  if (platform === 'win32') { try { run('taskkill', ['/PID', String(pid), '/T', '/F'], { stdio: 'ignore' }); } catch { /* already gone */ } return; }
  try { process.kill(pid); } catch { /* already gone */ }
}

/** Runs a command without holding up the connection: the heartbeat goes on while a look runs. */
/** Git and its sign-in helper never open a window and wait: a missing sign-in fails at once (#3506). */
const noPrompt = (env) => ({ ...(env || process.env), GIT_TERMINAL_PROMPT: '0', GCM_INTERACTIVE: 'never' });

const exec = (cmd, args, { cwd, timeoutMs = 5 * 60000, env, shell = false, withErrors = false, platform = process.platform } = {}) => new Promise((resolve) => {
  let out = '';
  let child;
  try {
    child = spawn(cmd, args, { cwd, env: noPrompt(env), shell, stdio: ['ignore', 'pipe', withErrors ? 'pipe' : 'ignore'], windowsHide: true });
    if (withErrors) child.stderr.on('data', (d) => { if (out.length < 1e6) out += d; });
  } catch {
    resolve({ status: -1, stdout: '' });
    return;
  }
  const timer = setTimeout(() => { killTree(child.pid, platform); }, timeoutMs);
  child.stdout.on('data', (d) => { if (out.length < 1e6) out += d; });
  child.on('error', () => { clearTimeout(timer); resolve({ status: -1, stdout: out }); });
  child.on('close', (code) => { clearTimeout(timer); resolve({ status: code === null ? -1 : code, stdout: out }); });
});

const alivePid = (pid) => {
  try { process.kill(pid, 0); return true; } catch (e) { return e && e.code === 'EPERM'; }
};

/** Takes the project's lock (.scratch/drive/wake.lock); false while another live look holds it. */
function takeLock(lock, now = Date.now(), alive = alivePid) {
  fs.mkdirSync(path.dirname(lock), { recursive: true });
  const body = JSON.stringify({ pid: process.pid, at: new Date(now).toISOString() });
  try {
    fs.writeFileSync(lock, body, { flag: 'wx' });
    return true;
  } catch {
    let held = {};
    try { held = JSON.parse(fs.readFileSync(lock, 'utf8')); } catch { /* unreadable: taken over */ }
    const at = Date.parse(held.at || '');
    if (held.pid && held.pid !== process.pid && alive(held.pid) && !Number.isNaN(at) && now - at < LOCK_STALE_MS) return false;
    fs.writeFileSync(lock, body);
    return true;
  }
}

function freeLock(lock) {
  try {
    const held = JSON.parse(fs.readFileSync(lock, 'utf8'));
    if (held.pid === process.pid) fs.rmSync(lock, { force: true });
  } catch { /* already gone */ }
}

/**
 * The repository's own runner wake (specs/025-drive-wake) has a run going, or waiting to work: it takes the press.
 * Returns that run's id, or 0, so the answer can name it. A waiting run a comment started may end skipped, so it
 * is not counted; a run already going always is (#3646).
 */
async function runnerWakeBusy(root, run = exec) {
  if (!fs.existsSync(path.join(root, '.github', 'workflows', 'drive-wake.yml'))) return 0;
  const reads = [['in_progress', '[.workflow_runs[]] | (.[0].id // 0)'], ['queued', '[.workflow_runs[] | select(.event != "issue_comment")] | (.[0].id // 0)']];
  for (const [status, jq] of reads) {
    const r = await run('gh', ['api', `repos/{owner}/{repo}/actions/workflows/drive-wake.yml/runs?status=${status}&per_page=20`, '--jq', jq], { cwd: root, timeoutMs: 20000 });
    const id = r.status === 0 ? Number(String(r.stdout).trim()) : 0;
    if (id > 0) return id;
  }
  return 0;
}

/** wake-check.sh's verdict: its last "start:" or "nothing:" line. */
function verdictOf(text) {
  const lines = String(text || '').split(/\r?\n/).filter((l) => /^(start|nothing): /.test(l));
  const last = lines[lines.length - 1];
  return last ? { start: last.startsWith('start: '), why: last.replace(/^(start|nothing): /, '') } : { start: false, why: 'the check said nothing' };
}

/**
 * What makes the headless drive's own gh calls counted one by one (#3364): the plugin's look-gh/gh first on its
 * path, the real gh named, and the look's name, so each call is added to the machine's tally as "drive: NAME" as it
 * is made. Nothing (an empty object) when there is no gh to wrap, so the look is measured around instead.
 */
async function countingEnv({ plugin, env, kind, platform }) {
  try {
    const key = platform === 'win32' && env.Path !== undefined && env.PATH === undefined ? 'Path' : 'PATH';
    // Found on the path here, never by a program run for it, so the look's own calls stay as they were.
    const names = platform === 'win32' ? ['gh.exe', 'gh.cmd', 'gh'] : ['gh'];
    let real = '';
    for (const d of String(env[key] || '').split(path.delimiter)) {
      const hit = d && names.map((n) => path.join(d, n)).find((p) => fs.existsSync(p));
      if (hit) { real = hit; break; }
    }
    if (!real) return {};
    const dir = path.join(plugin, 'scripts', 'drive', 'look-gh');
    return {
      [key]: `${dir}${path.delimiter}${env[key] || ''}`,
      SIPNSHIP_REAL_GH: real,
      SIPNSHIP_LOOK_COUNT: '1',
      SIPNSHIP_LOOK_NAME: kind,
      SIPNSHIP_LOOK_BUDGET_LIB: path.join(plugin, 'hooks', 'scripts', 'budget-rest-lib.sh'),
    };
  } catch { return {}; }
}

/**
 * What a look says it did, from what is still working when it ends (#3404). `why` is the check's own count of
 * approved goals ("2 goals"); `checkText` is started-check.sh's answer: a "live N" or "not live N: why" line for
 * each goal ("done N" once its work is made), then "started-check: LIVE of TOTAL". "started": worked on or done (#6825);
 * with no such answer (requests only, or a check that could not run) the check's own words stand.
 * Returns { outcome, unstarted }; unstarted means nothing the look began is working, so it is never counted as taken.
 */
function startedOutcome(why, checkText) {
  const lines = String(checkText || '').split(/\r?\n/);
  const m = lines.map((l) => /^started-check: (\d+) of (\d+)$/.exec(l)).filter(Boolean).pop();
  if (!m) return { outcome: `started: ${why}`, unstarted: false };
  const live = Number(m[1]);
  const total = Number(m[2]);
  const notes = lines.filter((l) => l.startsWith('not live ')).map((l) => l.replace(/^not live /, '#'));
  if (live === 0) return { outcome: `nothing was started: the look ended with none of its ${total} ${total === 1 ? 'goal' : 'goals'} still working (${notes.join('; ')}); your drive's next look takes it`, unstarted: true };
  if (live < total) return { outcome: `started: ${live} of ${total} goals; not working when the look ended: ${notes.join('; ')}`, unstarted: false };
  return { outcome: `started: ${why}`, unstarted: false };
}

/** How many looks' answers are kept beside the wake's log, per project (#3425). */
const ANSWERS_KEEP = 5;

/** Keeps what the look's agent said, in .scratch/drive/look-answers, the newest few; a failure to write never holds up a look. */
function keepAnswer(root, kind, status, text, now = Date.now()) {
  try {
    const dir = path.join(root, '.scratch', 'drive', 'look-answers');
    fs.mkdirSync(dir, { recursive: true });
    const stamp = new Date(now).toISOString().replace(/[:.]/g, '-');
    fs.writeFileSync(path.join(dir, `${stamp}-${kind}.txt`), `${kind} look, agent ended with status ${status}\n\n${String(text || '').slice(-20000)}\n`);
    const all = fs.readdirSync(dir).filter((f) => f.endsWith('.txt')).sort();
    for (const f of all.slice(0, Math.max(0, all.length - ANSWERS_KEEP))) fs.rmSync(path.join(dir, f), { force: true });
  } catch { /* the answer is a help, never a gate */ }
}

/** The coding agent this look runs, in its own name: the row and the notice on Work say it by this name. */
const AGENT_NAME = require('./claude-code').NAME;

/** A look that found the agent signed out is tried again no sooner than this, so it never loops (#3466). */
const SIGNED_OUT_RETRY_MS = 10 * 60000;

/**
 * Whether a look failed because the coding agent is signed out on this computer (#3466), from the agent's own words
 * and a failing exit, kept with the look's answer: an expired or missing sign-in, never any other failure. Nothing
 * here makes, stores or asks for a sign-in; the builder signs in again on that computer.
 */
function signedOutOf(text, status) {
  if (status === 0) return false;
  return /OAuth (session|token)[^\n]{0,40}expired|session (has )?expired|run \/login|not (logged|signed) in|invalid authentication credentials|authentication_error|Invalid API key/i.test(String(text || ''));
}

/** The agent's last words as one plain line: no marks, no command, short. Empty when it said nothing. */
function plainWhy(text) {
  const lines = String(text || '').replace(/\u001b\[[0-9;]*m/g, '').split(/\r?\n/).map((l) => l.replace(/[`*_#>|]/g, '').replace(/\s+/g, ' ').trim()).filter((l) => l.length > 3);
  const last = lines[lines.length - 1] || '';
  return last.length > 160 ? `${last.slice(0, 157)}...` : last;
}

/**
 * One look, in the project's main checkout. Returns { outcome, model } where model says whether Claude ran.
 * `run` stands in for spawnSync in tests; `plugin` is the plugin's root, where wake-check.sh lives.
 */
async function runTick({ root, plugin, run = exec, env = process.env, platform = process.platform, look = false, machine = '', gate = null, hermes = null, press }) {
  const kind = look ? 'look' : 'wake';
  // A start this computer heard and did not take is left on the drive issue, with why, so the wake report can
  // count it beside the starts (#3013, #3017). Recording it never holds up or changes the wake's own outcome.
  const passed = async (why) => {
    try {
      const r = await run('sh', [path.join(plugin, 'scripts', 'drive', 'wake-passed.sh'), why, machine || ''], { cwd: root, timeoutMs: 150000, env: { ...env, SIPNSHIP_WAKE_KIND: kind } });
      return !!(r && r.status === 0);
    } catch { return false; }
  };
  const busyRun = look ? 0 : await runnerWakeBusy(root, run);
  if (busyRun) return { outcome: `the project's own wake (run ${busyRun}) is already working on it`, model: false, recorded: press !== false && await passed('runner-wake-busy'), held: { runId: busyRun, ended: () => held.runEnded(root, busyRun, run) } };
  // The gate (look-gate.sh, #3362): a look with nothing moved since the last quiet one, or with the hour's allowance
  // nearly spent, is not taken, and costs no more than a free reading; with the allowance low or the drive's share
  // used, a press reads less too, the quick check with no plan and no model unless a fix agent is owed.
  let quick = false;
  if (gate) {
    const g = await gate.check();
    if (g.verdict === 'skip') return { outcome: `nothing to start: ${g.why}`, model: false, ...(press ? { recorded: await passed('held-back') } : {}) };
    quick = g.verdict === 'light';
  }
  // The goals a past look left for started-check.sh are emptied first, so a look whose check does not run answers none (#3404).
  try { fs.mkdirSync(path.join(root, '.scratch', 'drive'), { recursive: true }); fs.writeFileSync(path.join(root, '.scratch', 'drive', 'started-goals.txt'), ''); } catch { /* the check then reads nothing */ }
  // Look now asks the drive to look whether or not anything is approved, so the approval check is not asked.
  let v = { start: true, why: 'a look was asked for' };
  if (!look || quick) {
    // The check publishes the round it plans; the kind travels with it, so that comment says the plugin wake looked (#3016).
    const check = await run('sh', [path.join(plugin, 'scripts', 'drive', 'wake-check.sh')], { cwd: root, timeoutMs: 5 * 60000, env: { ...env, SIPNSHIP_WAKE_KIND: kind, ...(quick ? { WAKE_QUICK: 'yes' } : {}) } });
    v = verdictOf(check.stdout);
    if (check.status === -1 && !v.start) return { outcome: 'the check could not run on this computer', model: false, failed: true, recorded: await passed('check-failed') };
    if (!v.start) {
      if (gate) await gate.record();
      return { outcome: `nothing to start: ${v.why}`, model: false };
    }
  }
  // The agents the look starts outlive its own turn, as on the runner; the hundred minutes still bound it.
  // On Windows the shell finds claude whether it is installed as a program or as an npm command; the arguments are fixed.
  // SIPNSHIP_WAKE_KIND carries which of the two the plugin wake took, "wake" or "look", so the tick's own
  // report can say which started it (#2984, plugin/scripts/drive/wake-lib.sh's wake_started_by).
  // The look's own gh goes first on its path, so each call the headless drive makes is counted as it is made, under
  // the look's name (#3364); with no gh to wrap, it is measured around as before.
  const hm = hermes ? await hermes.before() : null; if (hm && hm.result) return hm.result; // a Hermes turn first, only when the saved workflow names one
  const counting = await countingEnv({ root, plugin, run, env, kind, platform });
  const r = await run('claude', ['-p', PROMPT, ...lookAllowedTools(plugin, platform)], { cwd: root, timeoutMs: TICK_MAX_MS, shell: platform === 'win32', withErrors: true, env: { ...env, ...counting, CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS: '0', SIPNSHIP_WAKE_KIND: kind } });
  keepAnswer(root, kind, r.status, r.stdout);
  const why = plainWhy(r.stdout);
  // The program could not be found or started at all (not a look that began and ended badly): the band says so.
  // Signed out is said apart from every other failure and is not tried again here: a look that succeeds later clears it.
  if (signedOutOf(r.stdout, r.status)) return { outcome: `${AGENT_NAME} is signed out on this computer; sign in again there and the next look carries on`, model: true, counted: Object.keys(counting).length > 0, failed: true, signedOut: true, agent: AGENT_NAME, ...(press ? { recorded: await passed('signed-out') } : {}) };
  const refused = hermes && await hermes.after(r, Object.keys(counting).length > 0); if (refused) return refused; // out of usage: asked again here
  if (r.status === -1 && !r.stdout) return { outcome: "the coding agent could not be started in the project folder; your drive's next look takes it", model: false, failed: true, recorded: await passed('agent-not-started') };
  const counted = Object.keys(counting).length > 0;
  if (r.status !== 0) return { outcome: "the drive did not finish its look; your drive's next look takes it" + (hm ? hm.before : ''), model: true, counted, ...(press ? { recorded: await passed('did-not-finish') } : {}) };
  // "Started" is said only for what is working now that the look has ended (#3404, heard from lately, #5486) or did its work (#6825).
  let said = { outcome: `started: ${v.why}`, unstarted: false };
  if (/goals?$/.test(v.why)) {
    const c = await run('sh', [path.join(plugin, 'scripts', 'drive', 'started-check.sh')], { cwd: root, timeoutMs: 2 * 60000, env }).catch(() => ({ status: -1, stdout: '' }));
    said = startedOutcome(v.why, c && c.stdout);
  }
  if (said.unstarted) return { outcome: said.outcome + (why ? `; the agent said: ${why}` : ''), model: true, counted, failed: true, ...(why ? { why } : {}), recorded: await passed('nothing-started') };
  return { outcome: said.outcome + (hm ? hm.before : ''), model: true, counted };
}

/**
 * What this computer's GitHub sign-in has used of the hour so far, from GitHub's own rate_limit reading, which
 * counts against neither budget: GraphQL points and REST calls, each with when its hour resets. None when gh
 * cannot say.
 */
async function budgetUsed(root, run = exec) {
  const jq = '[.resources.graphql.used, .resources.graphql.reset, .resources.core.used, .resources.core.reset] | @tsv';
  const r = await run('gh', ['api', 'rate_limit', '--jq', jq], { cwd: root, timeoutMs: 20000 });
  if (!r || r.status !== 0) return undefined;
  const [graphql, graphqlReset, rest, restReset] = String(r.stdout).trim().split(/\s+/).map(Number);
  return [graphql, graphqlReset, rest, restReset].every(Number.isFinite) ? { graphql, graphqlReset, rest, restReset } : undefined;
}

/** What was spent between two readings; a budget whose hour reset between them is left out, never guessed. */
function spentBetween(before, after) {
  if (!before || !after) return undefined;
  const out = {};
  if (before.graphqlReset === after.graphqlReset) out.graphql = Math.max(0, after.graphql - before.graphql);
  if (before.restReset === after.restReset) out.rest = Math.max(0, after.rest - before.rest);
  return Object.keys(out).length ? out : undefined;
}

/**
 * One look, with what it spent of GitHub's hourly budgets measured (#2949): the budget read just before and just
 * after, so a look that runs the drive and fails partway is known by its real cost, not a bound. The reading is
 * the sign-in's, so anything else using it in the same minutes counts too; on a computer where only the drive uses
 * GitHub, it is the look's own. `github` is absent when either reading could not be had.
 */
async function measuredTick(opts, budget = (root) => budgetUsed(root, opts.run || exec)) {
  const before = await budget(opts.root).catch(() => undefined);
  const result = await runTick(opts);
  const github = spentBetween(before, await budget(opts.root).catch(() => undefined));
  // Counted by who (#3362): what the hour dropped around a look that ran the drive's agent, which no script of the
  // look counted call by call, goes in the machine's tally as the drive's, so Cost can say where the hour went.
  if (github && github.rest && result.model && !result.counted && opts.gate) { try { await opts.gate.spent(github.rest); } catch { /* a tally never holds up a look */ } }
  return github ? { ...result, github } : result;
}

/**
 * The gate a computer's own wake puts in front of each look: look-gate.sh, run from the project folder. `check` is
 * { verdict: 'skip' | 'light' | 'go', why }; anything it cannot say is 'go', so a broken gate never holds back a look.
 */
function shellGate({ root, plugin, run = exec, env = process.env }) {
  const script = path.join(plugin, 'scripts', 'drive', 'look-gate.sh');
  const call = (args) => run('sh', [script, ...args], { cwd: root, timeoutMs: 60000, env });
  return {
    async check() {
      try {
        const r = await call(['check']);
        const m = /^(skip|light|go): (.*)$/m.exec(String((r && r.stdout) || '').replace(/\r/g, ''));
        return m ? { verdict: m[1], why: m[2] } : { verdict: 'go', why: '' };
      } catch { return { verdict: 'go', why: '' }; }
    },
    async record() { try { await call(['record']); } catch { /* the next look reads afresh */ } },
    async spent(n) { await call(['spent', String(n)]); },
  };
}

/** The log's words for what a look spent, or nothing when it was not measured. */
const spentWords = (g) => {
  if (!g) return '';
  const parts = [...(g.graphql !== undefined ? [`${g.graphql} GraphQL ${g.graphql === 1 ? 'point' : 'points'}`] : []), ...(g.rest !== undefined ? [`${g.rest} REST ${g.rest === 1 ? 'call' : 'calls'}`] : [])];
  return `; GitHub spent: ${parts.join(', ')}`;
};

/**
 * The one-at-a-time rule. `tick()` runs one look (async, resolving to its result); `report(fact)` tells the
 * service; `lockPath` is the project's lock. wake() is called for each wake heard.
 */
function ticker({ tick, report = () => {}, lockPath, now = Date.now, log = () => {}, note = () => {} }) {
  const t = { running: false, pending: false, looks: 0, kind: 'wake', signedOutAt: 0 };
  async function go() {
    if (lockPath && !takeLock(lockPath, now())) {
      // Another look on this machine holds the project: this one waits behind it, and is tried again at the next heartbeat.
      t.pending = true;
      note('a look is already running on this computer; waiting for it');
      report({ pending: true });
      return;
    }
    t.running = true;
    t.pending = false;
    t.looks += 1;
    const kind = t.kind, press = !!t.press;
    t.kind = 'wake'; t.press = false;
    report({ taken: true });
    note(`${kind === 'look' ? 'look' : 'wake'} taken; starting a look`);
    let result;
    try { result = await tick(kind, { press }); } catch { result = { outcome: "the look could not run; your drive's next look takes it", model: false, failed: true }; }
    if (lockPath) freeLock(lockPath);
    t.running = false;
    // A look that could not start is said apart from one that ended: the band tells the builder within the minute.
    report(result && result.failed ? { failed: true, ...(result.why ? { why: result.why } : {}), ...(result.signedOut ? { signedOut: true, agent: result.agent } : {}) } : { done: true });
    log(result); t.held = held.after(t, kind, result, now()); // a wake that stepped back for the project's own run is held, once
    // A signed-out agent fails every look the same way: a wake held behind this one waits (the heartbeat tries it
    // again no sooner than SIGNED_OUT_RETRY_MS), and the next wake pressed tries at once.
    t.signedOutAt = result && result.signedOut ? now() : 0;
    if (t.pending && !t.signedOutAt) await go();
  }
  t.wake = (kind, { own = false } = {}) => { // own: this computer's own look, not a press it heard
    if (kind === 'look') t.kind = 'look'; if (!own) t.press = true;
    if (t.running) {
      if (!t.pending) report({ pending: true });
      t.pending = true;
      return Promise.resolve();
    }
    return go();
  };
  /** At a heartbeat: a wake held behind another process's look runs once that look has ended. */
  t.retry = () => { const wait = !!t.signedOutAt && now() - t.signedOutAt < SIGNED_OUT_RETRY_MS; return !t.running && t.pending && !wait ? go() : held.step(t, now, note, t.wake, wait) || Promise.resolve(); }; // a waiting wake first
  return t;
}

module.exports = { signedOutOf, AGENT_NAME, SIGNED_OUT_RETRY_MS, lookAllowedTools, pathTail, killTree, keepAnswer, plainWhy, ANSWERS_KEEP, startedOutcome, countingEnv, ticker, runTick, measuredTick, shellGate, budgetUsed, spentBetween, spentWords, runnerWakeBusy, verdictOf, takeLock, freeLock, exec, PROMPT, TICK_MAX_MS, LOCK_STALE_MS };
