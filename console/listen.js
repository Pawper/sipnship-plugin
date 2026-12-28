'use strict';
// sipnship listen [on|off|status]
//
// The listener (spec 012): a small process for the signed-in user that,
// every two minutes, asks SipNShip for the requests the person approved for
// this machine and carries them out, one at a time, each with its fixed
// script. It is off until the person turns it on, here, on this machine:
// `listen on` (or the question at the end of `connect --repo`). The
// dashboard cannot turn it on; Disconnect ends it at once, since the token
// stops working. Before anything runs, the request is checked again as data,
// never as instructions: a kind it knows, a parameter that passes its rule,
// an approver who is this machine's gh sign-in, younger than 30 minutes, for
// a repository this machine holds a token for. Each step is reported with
// the kind's own facts only; one line per request goes to requests.log.

const fs = require('fs');
const path = require('path');
const { spawn, spawnSync } = require('child_process');
const tokens = require('./tokens');
const requestLog = require('./request-log');
const rules = require('./request-rules');
const { perform } = require('./listen-kinds');
const { base } = require('./brief-send');
const { askWindow } = require('./ask-window');
const olderCopy = require('./older-copy');
const launcher = require('./listen-launch');

const POLL_MS = 2 * 60000;
const SLOW_POLL_MS = 10 * 60000;
// The brief carries `can` only while the listener has been seen alive this recently.
const ALIVE_MS = 6 * 60000;

// Which process is the listener and which release it runs, in a file of its own: an older listener rewrites listen.json
// with only the fields it knows, so a fact kept there would be lost (#3390).
const pidFile = (env = process.env) => path.join(tokens.home(env), 'listener.pid');
function readListenerPid(env = process.env) {
  try { const x = JSON.parse(fs.readFileSync(pidFile(env), 'utf8')); return Number.isInteger(x.pid) ? { pid: x.pid, release: typeof x.release === 'string' ? x.release : undefined } : undefined; } catch { return undefined; }
}
function writeListenerPid(env, release) {
  try { fs.mkdirSync(tokens.home(env), { recursive: true, mode: 0o700 }); fs.writeFileSync(pidFile(env), JSON.stringify({ pid: process.pid, ...(release ? { release } : {}) })); } catch { /* the next listener cannot find this one */ }
}

const stateFile = (env = process.env) => path.join(tokens.home(env), 'listen.json');

function readState(env = process.env) {
  try {
    const s = JSON.parse(fs.readFileSync(stateFile(env), 'utf8'));
    return { on: s.on === true, roots: s.roots && typeof s.roots === 'object' ? s.roots : {}, can: Array.isArray(s.can) ? s.can : [], aliveAt: s.aliveAt, asks: s.asks && typeof s.asks === 'object' ? s.asks : {}, release: s.release, since: s.since, behindSince: s.behindSince };
  } catch {
    return { on: false, roots: {}, can: [], asks: {} };
  }
}

function writeState(s, env = process.env) {
  fs.mkdirSync(tokens.home(env), { recursive: true, mode: 0o700 });
  fs.writeFileSync(stateFile(env), JSON.stringify(s, null, 2) + '\n');
}

// The question's own window waits this long for an answer (ask-window.js); one left unanswered that long is closed,
// never still asking. The states are the dashboard's own (core setup-types.ts).
const ASK_WAIT_MS = 10 * 60000;
const ASK_WINDOWS = ['never', 'open', 'no', 'closed', 'on'];

/**
 * Where the listener's own question stands on this machine's screen for one
 * project (#2753), kept per project since a machine joins several: never
 * raised, raised and waiting for the person here, answered No, or closed with
 * no answer. The dashboard says what this reports and nothing more, so it never
 * tells a builder to answer a window that is not there.
 */
function askOf(repoId, env = process.env, now = Date.now()) {
  const a = readState(env).asks[String(repoId)];
  if (!a || !ASK_WINDOWS.includes(a.window)) return undefined;
  const at = Date.parse(a.at || '');
  const stale = Number.isNaN(at) || now - at >= ASK_WAIT_MS;
  if (a.window === 'on' && stale) return undefined;
  const window = a.window === 'open' && stale ? 'closed' : a.window;
  return { window, ...(a.at ? { at: a.at } : {}) };
}

/** What the brief carries of that question, for the one project the brief is about. */
function briefAsk(repo, env = process.env, now = Date.now()) {
  const entry = repo ? tokens.find(repo, env) : undefined;
  return entry ? askOf(entry.repoId, env, now) : undefined;
}

/** Keeps where the window stands for one project; `null` forgets it, as a Yes does, since the listener then says it itself. */
function markAsk(repoId, window, env = process.env, now = Date.now()) {
  const s = readState(env);
  const asks = { ...s.asks };
  if (window === null) delete asks[String(repoId)];
  else asks[String(repoId)] = { window, at: new Date(now).toISOString() };
  writeState({ ...s, asks }, env);
}

// What the brief says of the listener: the kinds it carries out while it is on and seen alive, otherwise nothing.
function briefCan(env = process.env, now = Date.now()) {
  const s = readState(env);
  const t = Date.parse(s.aliveAt || '');
  return s.on && !Number.isNaN(t) && now - t < ALIVE_MS && s.can.length ? s.can : undefined;
}

// The release the listener runs and since when, only while it is on and seen alive (#2862); the brief carries it so the dashboard can say it.
function briefListener(env = process.env, now = Date.now()) {
  const s = readState(env);
  const t = Date.parse(s.aliveAt || '');
  if (!s.on || Number.isNaN(t) || now - t >= ALIVE_MS || !s.release) return undefined;
  const out = s.since ? { release: s.release, since: s.since } : { release: s.release };
  // When it first could not move to the newer release installed beside it: the dashboard offers a restart once this has lasted long enough.
  if (s.behindSince) out.behindSince = s.behindSince;
  // An older copy of the listener still running that this account may not end (#3390): the card names it.
  const stuck = olderCopy.stuck(env).find((x) => x.kind === 'listener');
  if (stuck) out.older = { pid: stuck.pid, since: stuck.since, ...(stuck.release ? { release: stuck.release } : {}) };
  // Which release the sign-in task would actually start right now (#3459): never necessarily this running copy's
  // own release, since a newer one can have arrived since this copy started.
  const task = launcher.taskRelease(path.join(__dirname, '..'));
  if (task) out.taskRelease = task;
  return out;
}

// Remember when this listener first found a newer release it could not move to, and forget it once there is none.
function markBehind(env, behind, now = Date.now()) {
  const s = readState(env);
  if (behind && !s.behindSince) writeState({ ...s, behindSince: new Date(now).toISOString() }, env);
  else if (!behind && s.behindSince) { const { behindSince, ...rest } = s; writeState(rest, env); }
}

const exec = (cmd, args, { cwd, timeoutMs = 60000 } = {}) => {
  const r = spawnSync(cmd, args, { cwd, encoding: 'utf8', timeout: timeoutMs, stdio: ['ignore', 'pipe', 'ignore'], windowsHide: true });
  return { status: r.status === null ? -1 : r.status, stdout: r.stdout || '' };
};

// Windows' own prompt: a second approval no request can skip. 87 means it was refused, 'timeout' that nobody answered.
function elevated(file, args, timeoutMs) {
  const list = [`"${file}"`, ...args].map((a) => `'${String(a).replace(/'/g, "''")}'`);
  const ps = `try { $p = Start-Process powershell -Verb RunAs -Wait -PassThru -ArgumentList '-ExecutionPolicy','Bypass','-File',${list.join(',')}; exit $p.ExitCode } catch { exit 87 }`;
  const r = spawnSync('powershell', ['-NoProfile', '-Command', ps], { timeout: timeoutMs, stdio: 'ignore', windowsHide: true });
  return r.status === null ? 'timeout' : r.status;
}

// What this machine found: Windows or not, who gh is signed in as, admin rights on the repository, the antivirus, and that it goes around GitHub's runs.
function findFacts(fullName, run = exec, platform = process.platform) {
  const who = run('gh', ['api', 'user', '--jq', '.login']);
  const ghAs = who.status === 0 ? who.stdout.trim() : '';
  const admin = ghAs && run('gh', ['api', `repos/${fullName}`, '--jq', '.permissions.admin']).stdout.trim() === 'true';
  const windows = platform === 'win32';
  const antivirus = windows && run('powershell', ['-NoProfile', '-Command', '(Get-MpComputerStatus).AntivirusEnabled'], { timeoutMs: 20000 }).stdout.trim() === 'True';
  // This listener carries out the kinds that go around GitHub's runs.
  return { windows, ghAs: ghAs || undefined, admin: !!admin, antivirus: !!antivirus, around: true, steers: true, ...require('./join-all').canFacts() };
}

async function call(url, token, init = {}) {
  const res = await fetch(url, { ...init, headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json' }, signal: AbortSignal.timeout(15000) });
  return { status: res.status, text: await res.text().catch(() => ''), ask: res.headers?.get('x-sipnship-exemption-ask') };
}

// One poll for one repository: read what was approved, check each again, carry out one at a time, report each step.
async function serveRepo(entry, io) {
  const { env, say, now = Date.now, ctxFor } = io;
  const url = `${base(env)}/v1/repos/${entry.repoId}/machine/requests`;
  let read;
  try { read = await call(`${url}/open`, entry.token); } catch { return { reached: false }; }
  if (read.status !== 200) return { reached: false };
  await require('./exemption-prompt').heard(entry, read, { env, say, elevated: io.elevated || elevated });
  const facts = io.facts(entry.fullName);
  const can = rules.canKinds(facts);
  for (const req of rules.parseLines(read.text)) {
    const report = (body) => call(`${url}/${req.id}/step`, entry.token, { method: 'POST', body: JSON.stringify(body) }).catch(() => undefined);
    const bad = rules.refusal(req, { ghAs: facts.ghAs, can, now: now() });
    let result;
    if (bad) {
      result = { outcome: bad, facts: {} };
    } else {
      await report({ step: 'picked-up' });
      const ctx = ctxFor(entry, async (step) => { await report({ step }); });
      result = await perform(req.kind, req.param, ctx);
    }
    await report({ outcome: result.outcome, facts: rules.stepFacts(req.kind, result.facts) });
    requestLog.append({ at: new Date(now()).toISOString(), kind: req.kind, askedBy: req.askedBy, approvedBy: req.approvedBy, outcome: result.outcome }, env);
    say(`${req.kind}: ${result.outcome}`);
  }
  return { reached: true, can };
}

const servedOf = (env, s) => Object.entries(tokens.read(env).repos).map(([id, e]) => ({ repoId: Number(id), ...e })).filter((e) => s.roots[String(e.repoId)]);

// listen({ env, once }): the loop. With `once`, one poll of every repository and back (tests, and a person checking by hand).
async function listen({ env = process.env, out = process.stdout, once = false, io = {}, sleep = (ms) => new Promise((r) => setTimeout(r, ms)) } = {}) {
  const state = readState(env);
  if (!state.on) { out.write('The listener is off. Turn it on here, on this machine: npx sipnship listen on\n'); return 1; }
  const say = (s) => out.write(`${s}\n`);
  // A copy that is not the published release does not start unless the person's exemption stands (spec 012), and
  // then its first line says so; with nothing to check against it starts.
  const selfCheck = require('./plugin-self-check');
  const self = (io.selfCheck || selfCheck.run)({ env });
  if (self && self.state === 'changed') {
    const standing = () => selfCheck.standingExemption({ env, roots: state.roots });
    let until = await standing();
    if (!until) { say(self.line); if (!once) until = await require('./exemption-prompt').waitForAllow({ env, say, sleep, pollMs: POLL_MS, standing, elevated, stillOn: () => readState(env).on, entries: () => servedOf(env, readState(env)) }); }
    if (!until) return 1;
    say(selfCheck.underExemption(until));
  }
  const update = io.update || require('./listen-update');
  const own = ownRelease();
  // The release this listener runs and since when, kept in its state so `listen status` and the dashboard can say it (#2862).
  // An older listener still running is ended by this one, where this account may; one that cannot be ended is named
  // by `listen status` and the machine's card with the step that ends it (#3390). Never this process itself.
  const prior = readListenerPid(env);
  if (prior && prior.pid !== process.pid && olderCopy.pidState(prior.pid) !== 'gone' && (!own || olderCopy.newer(own, prior.release))) {
    const ended = (io.endOlder || olderCopy.endOlder)(prior.pid);
    if (ended === 'ended') say(`Ended the older listener (process ${prior.pid}, release ${prior.release || 'unknown'}).`);
    else if (ended === 'stuck') { olderCopy.remember({ kind: 'listener', pid: prior.pid, release: prior.release }, env); say(olderCopy.words({ kind: 'listener', pid: prior.pid, release: prior.release, since: new Date().toISOString() })); }
  }
  writeListenerPid(env, own);
  if (own) writeState({ ...readState(env), release: own, since: new Date().toISOString() }, env);
  // A listener that moved itself says which release it is now on (#2862).
  const arrived = own && update.takeNote(own, env);
  if (arrived) say(arrived);
  // A sign-in task left pointing at a specific release (the shape before #3459) is put right once here, at
  // startup, never on every poll; opt-in (io.fixTask) since only the real CLI command should ever touch the
  // machine's own Task Scheduler.
  if (io.fixTask) { try { if ((io.fixStaleTask || fixStaleTask)({ env })) say('The sign-in task pointed at an old release; it now starts the newest one, with no step from you.'); } catch { /* the next startup tries again */ } }
  let stuck = '';
  // What this machine found is looked up again every ten minutes, not at every poll.
  const memo = new Map();
  const make = {
    env,
    say,
    facts: (full) => {
      const m = memo.get(full);
      if (m && Date.now() - m.at < 10 * 60000) return m.f;
      const f = findFacts(full);
      memo.set(full, { at: Date.now(), f });
      return f;
    },
    ctxFor: (entry, step) => ({ root: readState(env).roots[String(entry.repoId)] || process.cwd(), fullName: entry.fullName, repoId: entry.repoId, exec, elevated: require('./exemption-prompt').withKey(elevated, { env }), step, sleep, now: Date.now, home: tokens.home(env), env, machine: entry.machine, moveListener: moveNow }),
    ...io,
  };
  let down = false;
  // A restart the builder asked for tries the move at once; the listener then ends after its answer is sent (spec 012).
  let movedTo;
  const moveNow = () => {
    const mv = update.move({ env });
    if (mv.moved) movedTo = mv.moved;
    markBehind(env, !!mv.failed);
    return mv;
  };
  for (;;) {
    const s = readState(env);
    if (!s.on) { say('The listener was turned off, so it stopped.'); return 0; }
    const entries = servedOf(env, s);
    let reachedAny = !entries.length;
    let can = [];
    for (const e of entries) {
      const r = await serveRepo(e, make);
      if (r.reached) { reachedAny = true; can = r.can; }
    }
    if (entries.length && !reachedAny && !down) { say('Could not reach SipNShip. Nothing runs until it can; it will keep trying every ten minutes.'); }
    down = entries.length > 0 && !reachedAny;
    if (reachedAny) writeState({ ...readState(env), can, aliveAt: new Date().toISOString() }, env);
    // With "Join all my projects" on (it can only be turned on at this screen), join and fetch what is on SipNShip; every ten minutes at most.
    if (!once && !io.noJoin) { try { for (const l of await require('./join-all').maybePass({ env })) say(`join-all: ${l.kind}${l.fullName ? ` ${l.fullName}` : ''}`); } catch { /* the next pass tries again */ } }
    // The listener the builder said Yes to also holds the wake for every project it serves, with no session open (#2791).
    if (reachedAny && !once && !io.noWake) { try { require('./wake').startAll({ env, out }); } catch { /* the next poll tries again */ } }
    if (movedTo) { say(`A newer plugin release, ${movedTo}, is installed: moving to it. Nothing you said Yes to is asked again.`); return 0; }
    if (once) return 0;
    // The quiet moment, after every repository's approved requests are done: a newer plugin release beside this copy takes over (#2862).
    if (!io.noUpdate) {
      const mv = update.move({ env });
      markBehind(env, !!mv.failed);
      if (mv.moved) { say(`A newer plugin release, ${mv.moved}, is installed: moving to it. Nothing you said Yes to is asked again.`); return 0; }
      if (mv.failed && mv.failed !== stuck) { stuck = mv.failed; say(`Could not move to the newer release: ${mv.failed}.`); }
    }
    await sleep(down ? SLOW_POLL_MS : POLL_MS);
  }
}

// registerTask, queryTask, taskIsStale and fixStaleTask (#3459) live in listen-launch.js, beside the launcher
// they write and read; this file's own size limit is otherwise passed (#3434's hotspots check).
const { TASK, registerTask, queryTask, taskIsStale, fixStaleTask } = launcher;

/** Whether this process runs elevated on Windows: only an elevated one may read the filter-manager list. */
function elevatedNow(run = exec) { return run('fltmc', []).status === 0; }

// turn(on, { root, repo }): the person's switch, here on the machine. `on` remembers this folder for the repository.
// The listener, started now and left running without a terminal window: a run of its own, apart from this one (#2753).
function startApart(env = process.env, cli = path.join(__dirname, 'cli.js'), { elevated: isUp = elevatedNow, run = exec, platform = process.platform } = {}) {
  // A copy started from an elevated window keeps that level for good, and so does every connection it starts: no
  // ordinary window of the same account can then read or end it, and the plugin's own check could not tell it from a
  // healthy one (#3390). Started from an elevated window, the listener is started through its own sign-in task instead,
  // which runs at the account's ordinary level.
  if (platform === 'win32' && isUp(run)) { if (run('schtasks', ['/Run', '/TN', TASK]).status === 0) return true; }
  const child = spawn(process.execPath, [cli, 'listen'], { env, detached: true, stdio: 'ignore', windowsHide: true });
  child.unref();
  return true;
}

// The command that starts it by hand, as it works on a machine that has only the plugin: this very node and this very file.
const startLine = (cli = path.join(__dirname, 'cli.js')) => `"${process.execPath}" "${cli}" listen`;

function turn(on, { env = process.env, out = process.stdout, cwd = process.cwd(), repo, register = registerTask, start } = {}) {
  const s = readState(env);
  if (on) {
    const { remoteRepo } = require('./connect');
    const entry = tokens.find(repo || remoteRepo(cwd), env);
    if (!entry) { out.write('This machine is not connected to a repository yet. Run npx sipnship connect --repo first.\n'); return 2; }
    s.roots[String(entry.repoId)] = cwd;
    s.on = true;
    writeState(s, env);
    const task = register(true, { env });
    out.write(`This machine now carries out what you ask from the dashboard for ${entry.fullName}, once you approve it there. Windows still asks you before anything runs as administrator.\n`);
    let started = false;
    if (start) { try { started = start(env) === true; } catch { started = false; } }
    if (started) out.write(task ? 'It is starting now, and starts again whenever you sign in.\n' : 'It is starting now (it could not be set to start at sign-in here).\n');
    else out.write(task ? `It starts when you sign in. Start it now with: ${startLine()}\n` : `Start it with: ${startLine()} (it could not be set to start at sign-in here).\n`);
    return 0;
  }
  s.on = false;
  s.can = [];
  writeState(s, env);
  register(false, { env });
  out.write('The listener is off. This machine carries out nothing from the dashboard.\n');
  return 0;
}

// The plugin release this copy of the listener was started from, or undefined when it cannot be read.
function ownRelease() { return require('./plugin-versions').versionOf(path.join(__dirname, '..', '.claude-plugin', 'plugin.json')); }

function status({ env = process.env, out = process.stdout } = {}) {
  const s = readState(env);
  out.write(`The listener is ${s.on ? 'on' : 'off'}${s.on && briefCan(env) ? ' and running' : s.on ? ', but not running now' : ''}.\n`);
  if (s.on && s.release) out.write(`It is running release ${s.release}${s.since ? ` since ${s.since}` : ''}.\n`);
  // Which release the sign-in task would actually start right now (#3459): never necessarily this running copy's.
  const taskRelease = launcher.taskRelease(path.join(__dirname, '..'));
  if (taskRelease) out.write(`The sign-in task starts release ${taskRelease}.\n`);
  for (const x of olderCopy.stuck(env)) out.write(`${olderCopy.words(x)}\n`);
  out.write('What this machine did for you:\n');
  const rows = requestLog.recent(20, env);
  if (!rows.length) out.write('  Nothing yet.\n');
  for (const r of rows) out.write(`  ${r.at}  ${r.kind}  asked by ${r.askedBy}, approved by ${r.approvedBy}: ${r.outcome}\n`);
  return 0;
}

// offerOn: the one question at the end of `connect --repo` and behind `listen on`, asked in a window on
// the machine's own screen, No by default (spec 012). `ask` and `window` are injected so tests show nothing.
async function offerOn({ env = process.env, out = process.stdout, cwd = process.cwd(), repo, ask, register, window: show = askWindow, now = Date.now, start } = {}) {
  // A Yes starts the listener at once, unless a caller supplied its own pieces (a test), which then start nothing.
  if (start === undefined && !ask && !register) start = startApart;
  const entry = tokens.find(repo || require('./connect').remoteRepo(cwd), env);
  // The window goes up here and is answered here; the dashboard is told where it stands, never asked to answer it.
  if (entry) markAsk(entry.repoId, 'open', env, now());
  const answer = ask ? await ask() : show({ machine: entry && entry.machine, env }) ? 'yes' : 'no';
  const yes = /^y/i.test(String(answer).trim());
  // No is the default, and a window closed or failed means No; a Yes is told by the listener itself from then on.
  if (entry) markAsk(entry.repoId, yes ? 'on' : 'no', env, now());
  if (!yes) return false;
  return turn(true, { env, out, cwd, repo, register, start }) === 0;
}

/**
 * The ask from the dashboard, heard on the reply to this machine's brief
 * (#2753). The service never reaches in: it only says an ask waits, and this
 * machine puts its own question up on its own screen. The answer is a person's
 * there, No by default; nothing here and nothing on the dashboard answers it.
 * Raising it must not hold a session up, so it is handed to a run of its own.
 * Returns true when the window was sent up.
 */
async function hearAsk({ env = process.env, cwd = process.cwd(), repo, reply, raise = raiseApart } = {}) {
  if (!reply || reply.askListen !== true) return false;
  let entry;
  try { entry = tokens.find(repo || require('./connect').remoteRepo(cwd), env); } catch { return false; }
  if (!entry) return false;
  // Already carrying out requests for this project: the question was answered Yes, so there is nothing to ask.
  const s = readState(env);
  if (s.on && s.roots[String(entry.repoId)]) return false;
  try { await raise(entry, cwd, env); } catch { return false; }
  return true;
}

// The window waits ten minutes for the person at the screen, which no session may wait for: this file is run again
// on its own, with nothing to say to this session's output, and the session carries on at once.
function raiseApart(entry, cwd, env) {
  const child = spawn(process.execPath, [__filename, '--ask', '--repo', entry.fullName], { cwd, env, detached: true, stdio: 'ignore', windowsHide: true });
  child.unref();
}

module.exports = { startApart, startLine, listen, serveRepo, turn, status, ownRelease, offerOn, hearAsk, askOf, briefAsk, markAsk, briefCan, briefListener, findFacts, readState, writeState, registerTask, queryTask, taskIsStale, fixStaleTask, elevated, exec, POLL_MS, SLOW_POLL_MS, ASK_WAIT_MS };

// `node listen.js --ask --repo OWNER/NAME`: put this machine's own question up on its own screen, and nothing else.
// The run that heard the ask starts this one and does not wait for it; a failure says nothing and ends quietly.
if (require.main === module && process.argv.includes('--ask')) {
  const argv = process.argv.slice(2);
  const i = argv.indexOf('--repo');
  offerOn({ repo: i >= 0 ? argv[i + 1] : undefined, out: { write: () => {} } })
    .catch(() => {})
    .finally(() => { process.exitCode = 0; });
}
