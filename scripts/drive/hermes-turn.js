'use strict';
// A Hermes turn in the drive's tick (specs/039-agentic-workflows, #4201). After the look says something is approved, and
// before Claude is started, this asks, in this order:
//   1. the project's saved workflow: a project that saved nothing, or whose workflow names no Hermes for small changes,
//      is left exactly as it was (the tick goes on to Claude with nothing changed), unless an approved issue was sent
//      to a Hermes agent (spec 037, "Send to"): that issue runs with the agent it was sent to. An issue sent to Claude
//      is Claude's, and a Hermes agent takes it only when Claude is out of usage;
//   2. who can work now (turnFor): Claude, unless it is out of usage by words it wrote itself, kept until its retry
//      time; a Hermes agent only when this computer's busyness could be read, and a local one only when it is free;
//   3. when Hermes has the turn, the one fit job (pickJob): software only, the issue's words are data;
//   4. one Hermes round for that job (hermes-round.js), with the choice the saved workflow gave.
// One Hermes job runs at a time for a project: the lane is claimed on the drive issue and the job on its own issue, the
// way a unit is claimed (claim.sh), by whichever computer or job starts it, and both are released however it ends.
// A job that failed is not tried again on the same words; it is left for Claude with a note, posted once.
// Nothing here starts a Hermes agent but hermes-round.js, which gives it file tools only and no sign-in of any kind.

const crypto = require('crypto');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawnSync } = require('../../console/child');
const { turnFor, machineReading, localBusy, localHelpers, cardWorkedByAnother, workflowParam, sentTo, sentLine, SEND_PREFIX, WAIT_BEFORE_SECOND_MS } = require('../../console/workflow-rules.js');
const { pickJob, leftNote, alreadyNoted } = require('../../console/hermes-fit.js');
const { switchWhy, readRun, keptReading, readsUsage, HOUR } = require('../../console/usage-words.js');
const round = require('./hermes-round.js');
const hold = require('./hermes-hold.js');
const paidMonth = require('../../console/paid-month.js');
const identity = require('./process-identity.js');
const { gh: ghProgram } = require('./gh-program.js');

const KIND = 'small-change';
const MAX_APPROVED = 8;
const CAP = 2; // set-asides, or rounds that never started, before an issue is left for Claude
const scratch = (root, name) => path.join(root, '.scratch', 'drive', name);
const readJson = (file) => { try { return JSON.parse(fs.readFileSync(file, 'utf8')); } catch { return null; } };
const writeJson = (file, value) => { fs.mkdirSync(path.dirname(file), { recursive: true }); fs.writeFileSync(file, JSON.stringify(value)); };
const wordsHash = (issue) => crypto.createHash('sha1').update(`${issue.title}\n${issue.body || ''}`).digest('hex').slice(0, 16);
const atWords = (ms) => new Date(ms).toLocaleTimeString('en-US', { hour: 'numeric', minute: '2-digit' });

/** What Claude said about its usage, kept so a later tick does not start it only to be refused. */
const readUsage = (root) => readJson(scratch(root, 'claude-usage.json'));
const keepUsage = (root, u) => writeJson(scratch(root, 'claude-usage.json'), { words: u.words, resetAt: u.resetAt, retryAt: u.retryAt });
function clearUsage(root) { try { fs.unlinkSync(scratch(root, 'claude-usage.json')); } catch { /* none kept */ } }

/** The switch rules Maya chose, as the project last answered them, and Claude's usage as its own runs last reported it. */
const readRules = (root) => readJson(scratch(root, 'switch-rules.json'));
const readWeekly = (root) => readJson(scratch(root, 'claude-weekly.json'));

/**
 * A hosted provider that refused a job for its limit is not asked again until the time it gave, an hour at most, and an hour
 * when it gave none (spec 044, rule 2 and "Switching back").
 */
const limitsFile = (root) => scratch(root, 'provider-limits.json');
const heldUntil = (root, provider, now) => { const at = (readJson(limitsFile(root)) || {})[provider]; return typeof at === 'number' && at > now && at <= now + HOUR ? at : 0; };
function holdLimit(root, provider, resetsAt, now) {
  const until = typeof resetsAt === 'number' && resetsAt > now ? Math.min(resetsAt, now + HOUR) : now + HOUR;
  writeJson(limitsFile(root), { ...(readJson(limitsFile(root)) || {}), [provider]: until });
  return until;
}
const providerName = (provider) => paidMonth.PAID[provider] || 'The provider';

/**
 * Ends a Hermes agent a tick that ended left behind: a job not ended and older than its own time allows. Only a process
 * that is still the one that was started (same start time and program) is ended; a number another program now holds, or one
 * the system will not name, is left alone and written down as left. Returns what it left alone, as { file, why }.
 */
function sweep(dir, now = Date.now(), kill = round.killTree, who = identity.read) {
  const left = [];
  let files = [];
  try { files = fs.readdirSync(dir).filter((f) => f.endsWith('.json')); } catch { return left; }
  for (const f of files) {
    const file = path.join(dir, f);
    const s = readJson(file);
    if (!s || s.ended || !s.pid || !Number.isFinite(Date.parse(s.started))) continue;
    if (now - Date.parse(s.started) <= ((Number(s.budget) || round.BUDGET_SECONDS) + 120) * 1000) continue;
    let result;
    try { result = identity.endIfOurs(s, kill, who); } catch { result = 'unreadable'; }
    if (result === 'ended' || result === 'gone') writeJson(file, { ...s, ended: true });
    else { writeJson(file, { ...s, ended: true, left: result }); left.push({ file, why: identity.LEFT_ALONE[result] }); }
  }
  return left;
}

const sh = (p) => p.replace(/\\/g, '/');
const gh = (root, args) => ghProgram(root, args);
const claimScript = path.join(__dirname, 'claim.sh');
const paidScript = path.join(__dirname, 'paid-spend.sh');

/** What claim.sh printed: the token of "claimed TOKEN" when it exited well, else nothing ("taken: WHY" is no claim). */
const parseClaim = (status, stdout) => { const m = /^claimed (\S+)/m.exec(stdout || ''); return status === 0 && m ? m[1] : null; };

/** How many of this computer's own runner jobs are building now: the runner's worker programs. */
function checksBuilding() {
  const win = process.platform === 'win32';
  const r = win ? spawnSync('tasklist', ['/FI', 'IMAGENAME eq Runner.Worker.exe', '/NH'], { encoding: 'utf8', timeout: 5000 }) : spawnSync('pgrep', ['-fc', 'Runner.Worker'], { encoding: 'utf8', timeout: 5000 });
  if (r.error) return 0;
  return win ? (r.stdout.match(/Runner\.Worker\.exe/gi) || []).length : Number(String(r.stdout).trim()) || 0;
}

/**
 * How many jobs on this computer's own model are working now, from every project's job records. A record counts while it is
 * not ended, within its own time, and its process is not known to be gone or to be another program's.
 */
function localWorking(dir, now = Date.now(), who = identity.read) {
  let files = [];
  try { files = fs.readdirSync(dir).filter((f) => f.endsWith('.json')); } catch { return 0; }
  return files.filter((f) => {
    const s = readJson(path.join(dir, f));
    if (!s || !s.local || s.ended || !s.pid || !(now - Date.parse(s.started) <= ((Number(s.budget) || round.BUDGET_SECONDS) + 120) * 1000)) return false;
    const is = who(s.pid);
    if (is.gone) return false;
    return Boolean(is.unreadable || !s.identity || identity.same(is, s.identity));
  }).length;
}

/** The outside world of a turn; a test hands in stand-ins for all of it. */
const real = {
  readLine: (root) => round.realChoiceLine(root),
  now: () => Date.now(),
  // The program-start reading the session brief makes (slow is 30 ms or more and over twice this computer's quietest start),
  // measured now against the quietest start kept here. With no quiet reading yet this one becomes it, and is unreadable.
  machine: (root, now) => {
    const t0 = process.hrtime.bigint();
    for (let i = 0; i < 10; i++) spawnSync('git', ['--version'], { stdio: 'ignore' });
    const ms = Math.round(Number(process.hrtime.bigint() - t0) / 1e7);
    const file = scratch(root, 'start-quiet.json');
    const kept = readJson(file);
    writeJson(file, { ms: kept && Number.isFinite(kept.ms) ? Math.min(kept.ms, ms) : ms });
    return machineReading(ms, kept && kept.ms);
  },
  // Why a local job must wait now, and how long it has waited; undefined when the saved choice names no local model or this computer
  // runs no local model server, which leaves the busyness reading above as the only rule.
  local: async (root, now, line) => {
    const canon = workflowParam(line);
    const k = canon && JSON.parse(canon).kinds[KIND];
    if (!k || ![k.first, k.second].some((c) => c.provider === 'local')) return undefined;
    const r = await require('../../console/local-models.js').read({ busy: undefined });
    if (!r) return undefined;
    const file = scratch(root, 'local-wait.json');
    // The builder's "Use the second choice now": this wait counts as over, once.
    const pressed = require('../../console/local-models.js').takeSecond(root, now);
    const checks = checksBuilding();
    const busy = localBusy({
      card: r.card && { otherWorking: cardWorkedByAnother(r) },
      cores: r.cores,
      checksBuilding: checks,
      freeSystemGb: r.freeSystemGb,
      helpersAtOnce: localHelpers(r, checks),
      helpersWorking: localWorking(path.join(os.tmpdir(), 'sipnship-rounds')),
    });
    if (!busy) { try { fs.unlinkSync(file); } catch { /* none kept */ } return { busy: '', waitedMs: 0 }; }
    const kept = readJson(file);
    const since = kept && Number.isFinite(kept.since) && kept.since <= now ? kept.since : now;
    if (since === now) writeJson(file, { since });
    return { busy, waitedMs: pressed ? WAIT_BEFORE_SECOND_MS : now - since };
  },
  // What Settings shows as waiting for room (spec 045): the job's title and why, for this project only; none clears it.
  waiting: (root, job) => {
    const file = scratch(root, 'local-waiting.json');
    if (job) writeJson(file, job);
    else try { fs.unlinkSync(file); } catch { /* none kept */ }
  },
  approved: (root) => { try { return fs.readFileSync(scratch(root, 'started-goals.txt'), 'utf8').split(/\s+/).filter((x) => /^[1-9]\d{0,8}$/.test(x)).map(Number).slice(0, MAX_APPROVED); } catch { return []; } },
  // The open issues sent to a Hermes agent, by the label on each; none when the list cannot be read.
  sent: (root) => { const r = gh(root, ['api', `repos/{owner}/{repo}/issues?labels=${encodeURIComponent(`${SEND_PREFIX}hermes`)}&state=open&per_page=100`, '--jq', '.[].number']); return r.status === 0 ? r.stdout.split(/\s+/).filter(Boolean).map(Number) : []; },
  // What Maya allowed, from the project's own variable; undefined when none is kept or it cannot be read.
  allowed: (root) => {
    if (process.env.SIPNSHIP_PAID_PROVIDERS) return paidMonth.readAllowed(process.env.SIPNSHIP_PAID_PROVIDERS);
    const r = gh(root, ['api', 'repos/{owner}/{repo}/actions/variables/SIPNSHIP_PAID_PROVIDERS', '--jq', '.value']);
    return r.status === 0 ? paidMonth.readAllowed(r.stdout.trim()) : undefined;
  },
  // A copy of the saved choice from before anything was ever allowed may still name a paid model. It is rewritten without
  // one only when GitHub says no allowance is kept at all: once one is, the service rewrites the copy on every change to it.
  // What is rewritten is the copy the project holds, never a line set on this computer alone.
  keepCopy: (root) => {
    const at = 'repos/{owner}/{repo}/actions/variables/';
    const kept = gh(root, ['api', `${at}SIPNSHIP_PAID_PROVIDERS`]);
    if (kept.status === 0 || !/HTTP 404/.test(kept.stderr || '')) return false;
    const saved = gh(root, ['api', `${at}SIPNSHIP_WORKFLOW_MODELS`, '--jq', '.value']);
    const clean = saved.status === 0 ? paidMonth.unpaidLine(saved.stdout.trim()) : undefined;
    return Boolean(clean) && gh(root, ['api', '-X', 'PATCH', `${at}SIPNSHIP_WORKFLOW_MODELS`, '-f', `value=${clean}`]).status === 0;
  },
  spent: (root, provider, now) => paidMonth.spentThisMonth(scratch(root, 'paid-spending.json'), provider, now),
  spend: (root, provider, cost, now, job) => paidMonth.recordSpend(scratch(root, 'paid-spending.json'), provider, cost, now, job),
  // Tells the project what paid jobs cost here and keeps its total from every computer. Only from a project's own folder; when
  // the project cannot be reached, this computer's own count stands and the jobs are sent next time.
  paidSync: (root, now) => {
    if (!fs.existsSync(path.join(root, '.git'))) return false;
    const file = scratch(root, 'paid-spending.json');
    // Claude's last reported weekly usage goes with it, for Settings to show (spec 044, "Where the usage number comes from").
    const { weekly } = readWeekly(root) || {};
    const report = { ...paidMonth.reportOf(file, now), ...(weekly ? { usage: weekly } : {}) };
    const r = spawnSync('sh', [sh(paidScript)], { cwd: root, input: JSON.stringify(report), encoding: 'utf8', timeout: 20000 });
    if (r.status !== 0 || !paidMonth.answered(file, report, r.stdout)) return false;
    // The same answer carries the switch rules (spec 044, rules 1 and 4); unreachable, the last ones told stand.
    const { rules } = JSON.parse(r.stdout);
    if (rules && typeof rules === 'object') writeJson(scratch(root, 'switch-rules.json'), rules);
    return true;
  },
  rules: (root) => readRules(root),
  weekly: (root) => readWeekly(root),
  readIssue: (root, n) => round.realIssue(root, n),
  comments: (root, n) => { const r = gh(root, ['api', `repos/{owner}/{repo}/issues/${n}/comments?per_page=100`, '--jq', '[.[].body]']); try { return JSON.parse(r.stdout); } catch { return []; } },
  postNote: (root, n, body) => {
    const file = path.join(fs.mkdtempSync(path.join(os.tmpdir(), 'sipnship-note-')), 'note.md');
    fs.writeFileSync(file, body);
    gh(root, ['api', '-X', 'POST', `repos/{owner}/{repo}/issues/${n}/comments`, '-F', `body=@${sh(file)}`]);
  },
  lane: (root) => { const r = gh(root, ['api', 'repos/{owner}/{repo}/issues?labels=drive&state=open&per_page=1', '--jq', '.[0].number // empty']); return /^\d+$/.test((r.stdout || '').trim()) ? Number(r.stdout.trim()) : null; },
  claim: (root, n) => { const r = spawnSync('sh', [sh(claimScript), String(n), 'claim'], { cwd: root, encoding: 'utf8', timeout: 120000 }); return parseClaim(r.status, r.stdout); },
  release: (root, n, token, why) => { spawnSync('sh', [sh(claimScript), String(n), 'release', token, why], { cwd: root, encoding: 'utf8', timeout: 120000 }); },
  runRound: (root, n, o) => round.runRound(root, n, { kind: KIND, ...o }),
  stop: (root, n) => round.stop(root, String(n)),
  sweep: () => sweep(path.join(os.tmpdir(), 'sipnship-rounds')),
};

/** The kinds the saved workflow gives small changes to, when either choice is a Hermes agent; else undefined. */
function hermesKind(line) {
  const canon = workflowParam(line);
  const k = canon && JSON.parse(canon).kinds[KIND];
  return k && (k.first.harness === 'hermes' || k.second.harness === 'hermes') ? k : undefined;
}

/**
 * One turn. Returns { handled: false } when the tick goes on exactly as before (Claude's turn), or { handled: true,
 * outcome } when this turn was Hermes' (or nobody's, said plainly), so Claude is not started. `opts.usage` is what Claude
 * just said about its usage, from usage-words.js; it is kept only for a project that names a Hermes agent.
 */
async function hermesTurn(root, opts = {}, d = {}) {
  const x = { ...real, ...d };
  // Git's settings an earlier set-aside job left changed still hold: nothing is read from the project that runs git, no job starts, and the
  // plain words are said once. A Claude turn that can work goes on as before.
  const held = hold.check(root, { say: true });
  if (held.holding) {
    const usageHeld = readUsage(root);
    const claudeCanHeld = !(usageHeld && x.now() < usageHeld.retryAt);
    if (claudeCanHeld) return held.first ? { handled: false, said: held.sentence } : { handled: false };
    return { handled: true, outcome: held.first ? held.sentence : 'No Hermes job was started: the project\'s git settings are still as the earlier job left them.' };
  }
  const line = x.readLine(root);
  const approved = x.approved(root);
  const sentNow = () => (approved.length ? x.sent(root).filter((n) => approved.includes(n)) : []);
  // Where the workflow names no Hermes, only an issue sent to one gives it a turn.
  let sent = hermesKind(line) ? null : sentNow();
  if (sent && !sent.length) return { handled: false };
  if (paidMonth.unpaidLine(line)) x.keepCopy(root);
  const now = x.now();
  if (opts.usage) keepUsage(root, opts.usage);
  const usage = readUsage(root);
  const outOfUsage = Boolean(usage && now < usage.retryAt);
  const machine = x.machine(root, now);
  // A paid provider takes a job only when Maya allowed it and the month's spending leaves room. With no allowance kept, none is
  // allowed: a copy of the saved choice made before the allowance existed may still name a paid model nobody allowed.
  const allowed = x.allowed(root) || {};
  x.paidSync(root, now);
  const moveOff = switchWhy(x.rules(root), x.weekly(root), now);
  const paidWhy = (c) => (heldUntil(root, c.provider, now) ? `${providerName(c.provider)}'s limit is reached` : paidMonth.paidWhy(c.provider, allowed, x.spent(root, c.provider, now)));
  // A local job keeps to this computer's limits (spec 045): it waits for room, and goes to the second choice after five minutes.
  const local = await x.local(root, now, line);
  const turnOn = (own, to) => turnFor(own, KIND, { outOfUsage, machine, paidWhy, ...(local ? { local } : {}), ...(to === 'claude' ? {} : { moveOff }) });
  // The saved workflow's turn (null when nothing is saved), and each issue's own, which is another only when it was sent.
  const turn = turnOn(line);
  const turnOf = (issue) => {
    const to = sentTo(issue.labels);
    const own = to ? sentLine(line, KIND, to, paidWhy) : line;
    // An issue sent to Claude is Claude's, whatever the switch rules say.
    return { line: own, turn: own === line && to !== 'claude' ? turn : turnOn(own, to) };
  };
  // The job the round would have started, while this computer has no room for it.
  const waitingFor = turn && turn.waiting ? approved.flatMap((n) => { try { const i = x.readIssue(root, n); return i ? [i] : []; } catch { return []; } }) : [];
  const picked = waitingFor.length ? pickJob(waitingFor, { approved, comments: {} }).pick : undefined;
  const waitingJob = picked && waitingFor.find((i) => i.number === picked.number);
  x.waiting(root, waitingJob ? { title: waitingJob.title, why: turn.why, at: now } : null);
  const again = usage && outOfUsage ? ` Claude is asked again at ${atWords(usage.retryAt)}.` : '';
  // What the tick does when no issue has a Hermes turn.
  const noHermes = () => (turn && turn.who === 'none' ? { handled: true, outcome: `Nothing could take this round now: ${turn.why}.${again}` } : { handled: false });
  if (!(turn && turn.hermes)) sent = sent || sentNow();
  if (!(turn && turn.hermes) && !sent.length) return noHermes();
  const issues = [];
  for (const n of approved) { try { const i = x.readIssue(root, n); if (i) issues.push(i); } catch { /* an issue that cannot be read is not a job */ } }
  const theirs = issues.filter((i) => { const t = turnOf(i).turn; return t && t.hermes; });
  if (!theirs.length && !(turn && turn.hermes)) return noHermes();
  const swept = x.sweep() || [];
  const r = await hermesJob(root, { issues: theirs, turnOf }, { x, now, again, claudeCan: !outOfUsage });
  // A left-behind process the sweep would not end (it is no longer ours, or could not be named) is said, never ended.
  const leftWords = swept.map((l) => l.why).filter(Boolean)[0];
  if (leftWords) { if (r.outcome) r.outcome += ` ${leftWords}`; else r.said = `${r.said || ''} ${leftWords}`.trim(); }
  return r;
}

async function hermesJob(root, { issues, turnOf }, { x, now, again, claudeCan }) {
  // The round is Hermes' only when Claude cannot work: when it can, the tick goes on to Claude after the job and what the
  // job said travels beside it, so one job never uses up the round.
  const said = (outcome) => (claudeCan ? { handled: false, said: outcome } : { handled: true, outcome });
  const nobody = (why) => (claudeCan ? { handled: false } : said(`${why}${again}`));
  // What each issue's words have cost so far, kept per project: a job that failed, jobs set aside because the project's own folder
  // moved, rounds that never started Hermes, and the work copies left behind. New words are a new job.
  const triesFile = scratch(root, 'hermes-tries.json');
  const tries = readJson(triesFile) || {};
  const entry = (i) => (tries[i.number] && tries[i.number].words === wordsHash(i) ? tries[i.number] : { words: wordsHash(i), setAside: 0, notStarted: 0, failed: false, copies: [] });
  const stopReason = (e) => (e.failed ? 'failed' : e.setAside >= CAP ? 'set-aside' : e.notStarted >= CAP ? 'not-started' : null);
  const numbers = issues.map((i) => i.number);
  // An issue that failed once, was set aside twice, or could not be started twice is left for Claude, not tried again by itself.
  const retry = issues.filter((i) => !stopReason(entry(i)));
  const dead = issues.filter((i) => stopReason(entry(i)));
  const picked = pickJob(retry, { approved: numbers, comments: {} });
  const left = [...picked.left.map((l) => ({ number: l.number, reason: l.reason })), ...dead.map((i) => ({ number: i.number, reason: stopReason(entry(i)) }))];
  for (const l of left) {
    const note = leftNote(l.reason);
    if (!alreadyNoted(x.comments(root, l.number), l.reason)) x.postNote(root, l.number, note.body);
  }
  if (!picked.pick) return nobody('No approved job is small enough for a Hermes agent, and Claude is out of usage.');
  const job = picked.pick.number;
  const lane = x.lane(root);
  if (!lane) return nobody('A Hermes job could not be started because the drive\'s issue could not be read.');
  const laneToken = x.claim(root, lane);
  if (!laneToken) return said('A Hermes agent is already working on this project, so nothing new was started.');
  const jobToken = x.claim(root, job);
  if (!jobToken) { x.release(root, lane, laneToken, 'the job was taken by another'); return said(`Another starter has the job (${issues.find((i) => i.number === job).title}), so a Hermes agent was not started.`); }
  const issue = issues.find((i) => i.number === job);
  // However this tick ends, the agent it started ends with it.
  const ending = () => { try { x.stop(root, job); } catch { /* nothing running */ } };
  process.once('exit', ending);
  const { line, turn } = turnOf(issue);
  let result;
  try {
    // The round checks its choice against a workflow line: the sent issue's own, which is the saved one for every other.
    result = await x.runRound(root, job, { choice: turn.choice, ...(sentTo(issue.labels) ? { choiceLine: () => line } : {}) });
  } catch (e) {
    ending();
    result = { done: false, started: true, sentence: 'The Hermes round stopped before it finished, so nothing was sent to GitHub.' };
  } finally {
    process.removeListener('exit', ending);
    x.release(root, job, jobToken, result && result.done ? 'done' : 'the Hermes job did not finish');
    x.release(root, lane, laneToken, 'the Hermes job ended');
  }
  // Only a job that ran and did not finish is a failed job. One set aside because the project's own folder moved is counted on
  // its own (someone else may have worked there meanwhile); a round that never started Hermes is counted apart and says why.
  // A paid job's reported cost goes into this month's count whether or not the job finished.
  if (result && result.started) {
    x.spend(root, turn.choice.provider, result.cost, now, job);
    if (paidMonth.PAID[turn.choice.provider]) x.paidSync(root, now);
  }
  // A provider that refused for its limit is left alone for a while and the job goes to the next helper; nothing is counted against it.
  const held = result && result.limit ? holdLimit(root, turn.choice.provider, result.limit.resetsAt, now) : 0;
  const e = entry(issue);
  const earlier = e.copies.slice();
  if (result.copy) e.copies.push(result.copy);
  if (result.done) delete tries[job];
  else {
    if (result.stopped || result.unready || held) { /* a person stopped it, this machine could not name the model or key or take the profile, or the provider's limit is reached: nothing is counted against the job */ } else if (result.setAside) e.setAside += 1;
    else if (!result.started) e.notStarted += 1;
    else {
      e.failed = true;
      const note = leftNote('failed', result.kept);
      if (!alreadyNoted(x.comments(root, job), 'failed')) x.postNote(root, job, note.body);
    }
    tries[job] = e;
  }
  writeJson(triesFile, tries);
  const kept = !result.done && earlier.length ? ` Earlier tries are kept in ${earlier.join(', ')}.` : '';
  const later = held ? ` ${providerName(turn.choice.provider)} is not asked again until ${atWords(held)}.` : '';
  return said(`${result.sentence}${kept}${later}`);
}

/** The step a tick calls: bound to a project, with the same stand-ins for tests. */
function stepFor(root, d = {}) {
  const { outOfUsage } = require('../../console/usage-words.js');
  const turn = (opts) => hermesTurn(root, opts, d);
  return {
    turn,
    clear: () => clearUsage(root),
    // Whether a switch rule asks for Claude's usage, so this run is printed in the form that reports it.
    readsUsage: () => readsUsage(readRules(root)),
    // A run printed that way: its usage is kept, and its words are given back as a plain run would have printed them.
    read: (raw, now = Date.now()) => {
      const run = readRun(raw, now);
      if (run.weekly || run.credits) writeJson(scratch(root, 'claude-weekly.json'), keptReading(readWeekly(root), run, now));
      return run.text;
    },
    // Before Claude: { result } when this round was Hermes' (or nobody's); { before } words to carry beside Claude's outcome otherwise.
    before: async () => {
      const h = await turn({});
      return h.handled ? { result: { outcome: h.outcome, model: false, hermes: true } } : { before: h.said ? `; before that: ${h.said}` : '' };
    },
    // After Claude's run: out of usage by its own words asks again in the same tick; a good run clears what was kept.
    after: async (r, counted) => {
      const usage = outOfUsage(r.stdout, r.status);
      if (!usage) { if (r.status === 0) clearUsage(root); return null; }
      const h = await turn({ usage });
      return h.handled ? { outcome: h.outcome, model: true, counted, hermes: true } : null;
    },
  };
}

module.exports = { real, parseClaim, hermesTurn, stepFor, sweep, localWorking, readUsage, keepUsage, clearUsage, hermesKind, wordsHash };
