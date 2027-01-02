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
const { spawn, spawnSync } = require('./child');
const tokens = require('./tokens');
const requestLog = require('./request-log');
const rules = require('./request-rules');
const { perform } = require('./listen-kinds');
const { base } = require('./brief-send');
const { askResult } = require('./ask-window');
const { readState, writeState, askOf, briefAsk, markAsk, briefCan, ALIVE_MS, ASK_WAIT_MS } = require('./listen-state');
const stopped = require('./listen-stopped');
const olderCopy = require('./older-copy');
const launcher = require('./listen-launch');
const { command } = require('./command');

const POLL_MS = 2 * 60000;
const SLOW_POLL_MS = 10 * 60000;

// Which process is the listener and which release it runs, in a file of its own: an older listener rewrites listen.json
// with only the fields it knows, so a fact kept there would be lost (#3390).
const pidFile = (env = process.env) => path.join(tokens.home(env), 'listener.pid');
function readListenerPid(env = process.env) {
  try { const x = JSON.parse(fs.readFileSync(pidFile(env), 'utf8')); return Number.isInteger(x.pid) ? { pid: x.pid, release: typeof x.release === 'string' ? x.release : undefined } : undefined; } catch { return undefined; }
}
function writeListenerPid(env, release) {
  try { fs.mkdirSync(tokens.home(env), { recursive: true, mode: 0o700 }); fs.writeFileSync(pidFile(env), JSON.stringify({ pid: process.pid, ...(release ? { release } : {}) })); } catch { /* the next listener cannot find this one */ }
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
  // Only when nothing will start it after a restart: the listener's screen says what that means.
  if (launcher.signInKind(env) === 'none') out.signIn = false;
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
  if (!state.on) { out.write(`The listener is off. Turn it on here, on this machine: ${command('listen on')}\n`); return 1; }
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
  if (prior && prior.pid !== process.pid && olderCopy.stillOurs(prior.pid, pidFile(env)) && (!own || olderCopy.newer(own, prior.release))) {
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
  if (io.fixTask) { try { if ((io.fixStaleTask || fixStaleTask)({ env })) say('The sign-in task was out of date; it now starts the newest release with no window, with no step from you.'); } catch { /* the next startup tries again */ } }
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
    ctxFor: (entry, step) => ({ root: readState(env).roots[String(entry.repoId)] || process.cwd(), fullName: entry.fullName, repoId: entry.repoId, exec, elevated: require('./exemption-prompt').withKey(launcher.withTaskFix(elevated, { env }), { env }), step, sleep, now: Date.now, home: tokens.home(env), env, machine: entry.machine, moveListener: moveNow }),
    ...io,
  };
  let down = false;
  const neighbours = io.neighbours || require('./listen-neighbours').joiner();
  const sayMissing = io.sayMissing || require('./listen-missing').reporter();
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
    // A connected project whose folder sits beside one already listened to joins by itself (./listen-neighbours).
    if (!once && !io.noJoin) { try { for (const name of neighbours({ env })) say(`Now listening for ${name} too, in its folder on this computer.`); } catch { /* the next look tries again */ } }
    // A project with a sign-in here and no folder found is said, so the System tab can name it (./listen-missing).
    if (!once && !io.noJoin) { try { await sayMissing({ env, url: base(env) }); } catch { /* the next look tries again */ } }
    const entries = servedOf(env, readState(env));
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
    if (!once && !io.noJoin) await require('./set-up-names').maybePass({ env });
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
  // Never a child of the agent app either (#7361): a run started from inside it ends when the app does. Wherever the sign-in
  // task exists, it is the one that starts the listener, so closing or restarting the app leaves it running.
  if (platform === 'win32' && !launcher.signInKind(env)) { try { if (run('schtasks', ['/Run', '/TN', TASK]).status === 0) return true; } catch { /* no task: a run of its own, below */ } }
  const child = spawn(process.execPath, [cli, 'listen'], { env, detached: true, stdio: 'ignore', windowsHide: true });
  child.unref();
  return true;
}

// The command that starts it by hand, as it works on a machine that has only the plugin: this very node and this very file.
const startLine = (cli = path.join(__dirname, 'cli.js')) => `"${process.execPath}" "${cli}" listen`;

// The folder to remember for a repository named on the command line: this one when it is that repository's own,
// else the one already kept for it. Undefined when neither is known, which is said, never guessed (#7093).
function rootFor(entry, cwd, s, named) {
  const here = require('./connect').remoteRepo(cwd);
  if (!named || !here || here.toLowerCase() === entry.fullName.toLowerCase()) return cwd;
  return s.roots[String(entry.repoId)];
}

function turn(on, { env = process.env, out = process.stdout, cwd = process.cwd(), repo, register = registerTask, start } = {}) {
  const s = readState(env);
  if (on) {
    const { remoteRepo } = require('./connect');
    const entry = tokens.find(repo || remoteRepo(cwd), env);
    if (!entry) { out.write(repo ? `This machine is not connected to ${repo} yet. Run ${command(`connect --repo ${repo}`)} first.\n` : `This machine is not connected to a repository yet. Run ${command('connect --repo')} first.\n`); return 2; }
    const root = rootFor(entry, cwd, s, !!repo);
    if (!root) { out.write(`This machine does not know which folder holds ${entry.fullName}. Run ${command('listen on')} from inside that folder.\n`); return 2; }
    s.roots[String(entry.repoId)] = root;
    s.on = true;
    writeState(s, env);
    const task = register(true, { env });
    out.write(`This machine now carries out what you ask from the dashboard for ${entry.fullName}, once you approve it there. Windows still asks you before anything runs as administrator.\n`);
    out.write('With Auto Drive on, a ready issue or a landing also starts a round here within minutes while no session is open, with nothing to press.\n');
    let started = false;
    if (start) { try { started = start(env) === true; } catch { started = false; } }
    const stops = 'It could not be set to start at sign-in here, so listening stops at the next restart.';
    if (started) out.write(task ? 'It is starting now, and starts again whenever you sign in.\n' : `It is starting now. ${stops}\n`);
    out.write(task ? `It starts when you sign in. Start it now with: ${startLine()}\n` : `Start it with: ${startLine()}\n${started ? '' : `${stops}\n`}`);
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

function status({ env = process.env, out = process.stdout, run, platform, cwd = process.cwd() } = {}) {
  const s = readState(env);
  out.write(`The listener is ${s.on ? 'on' : 'off'}${s.on && briefCan(env) ? ' and running' : s.on ? ', but not running now' : ''}.\n`);
  if (s.on && s.release) out.write(`It is running release ${s.release}${s.since ? ` since ${s.since}` : ''}.\n`);
  // Which release the sign-in task would actually start right now (#3459), read from the task's own action.
  const task = stopped.taskLine({ dir: path.join(__dirname, '..'), run, platform, env });
  if (task) out.write(`${task}\n`);
  for (const x of olderCopy.stuck(env)) out.write(`${olderCopy.words(x)}\n`);
  if (s.on) {
    const held = Object.keys(s.roots || {}).map((id) => (tokens.find(id, env) || {}).fullName).filter(Boolean);
    out.write(held.length ? `It listens for: ${held.join(', ')}.\n` : 'It listens for no repository yet.\n');
  }
  // The same answer `wake status` gives for the project this folder is in, in the same words (#7189).
  let here;
  try { here = tokens.find(require('./connect').remoteRepo(cwd), env); } catch { here = undefined; }
  if (here) out.write(`${require('./listen-answer').answer({ env, entry: here }).line}\n`);
  out.write('What this machine did for you:\n');
  const rows = requestLog.recent(20, env);
  if (!rows.length) out.write('  Nothing yet.\n');
  for (const r of rows) out.write(`  ${r.at}  ${r.kind}  asked by ${r.askedBy}, approved by ${r.approvedBy}: ${r.outcome}\n`);
  return 0;
}

// offerOn: the one question at the end of `connect --repo` and behind `listen on`, asked in a window on
// the machine's own screen, No by default (spec 012). `ask` and `window` are injected so tests show nothing.
async function offerOn({ env = process.env, out = process.stdout, cwd = process.cwd(), repo, ask, register, window: show = askResult, now = Date.now, start } = {}) {
  // A Yes starts the listener at once, unless a caller supplied its own pieces (a test), which then start nothing.
  if (start === undefined && !ask && !register) start = startApart;
  const entry = tokens.find(repo || require('./connect').remoteRepo(cwd), env);
  if (repo && !entry) { out.write(`This machine is not connected to ${repo} yet. Run ${command(`connect --repo ${repo}`)} first.\n`); return false; }
  // The window goes up here and is answered here; the dashboard is told where it stands, never asked to answer it.
  if (entry) markAsk(entry.repoId, 'open', env, now());
  const got = ask ? await ask() : show({ machine: entry && entry.machine, env });
  const yes = got === true || /^y/i.test(String(got).trim());
  // No is the default. A window that could not be shown, or that nobody answered, is said as that and never as a No;
  // a Yes is told by the listener itself from then on.
  const said = yes ? 'on' : got && got.failed ? 'failed' : got === 'closed' ? 'closed' : 'no';
  if (entry) markAsk(entry.repoId, said, env, now(), got && got.failed);
  if (!yes) {
    // The reason is said here, with what to do, never left in a file (#7189).
    const main = said === 'failed' ? require('./wake').mainRoot(cwd) : undefined;
    const fromMain = main && path.resolve(main) !== path.resolve(cwd) ? ` This is a side copy of the project; run ${command('listen on')} from the project's main folder, ${main}.` : '';
    out.write(said === 'failed' ? `The question could not be shown on this screen${got.failed ? `: ${got.failed}` : ''}, so nothing was turned on.${fromMain}\n` :said === 'closed' ? 'The question was closed without an answer, so nothing was turned on.\n' : 'The answer was No, so nothing was turned on.\n');
    return false;
  }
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
