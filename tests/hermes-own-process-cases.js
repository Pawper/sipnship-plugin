'use strict';
// Prints one line per case for the "a Hermes round runs in the process SipNShip starts" block. Argument: an empty folder to build in.
// The real runner (scripts/drive/hermes-run.py) runs on the installed Hermes's own Python, with Hermes's real plugin loader, agent and
// file tools, against a stand-in model server on this computer that plays a scripted turn. Not a model. The Hermes root is a throwaway
// folder here, never the builder's Hermes folder and never SipNShip's real folder for rounds. Maya's rooftop-garden app is the project.
// After each round: no process is left, no gateway was started, and nothing was fetched.
// With no Hermes installed, only the cases that need no Hermes run (hermes-closed-cases.py), and these say so.

process.env.GIT_AUTHOR_NAME = process.env.GIT_COMMITTER_NAME = 'Maya';
process.env.GIT_AUTHOR_EMAIL = process.env.GIT_COMMITTER_EMAIL = 'maya@example.com';
const os = require('os');
const { spawnSync } = require('child_process');
const { say, project, base, fs, path } = require('./hermes-fake-project.js')(process.argv[2]);
const stand = require('./hermes-stand-in-model.js');
const rounds = path.join(base, 'rounds');
process.env.SIPNSHIP_HERMES_ROUNDS_HOME = rounds; // read at each call: the round's profile and its folder are a throwaway
const round = require('../scripts/drive/hermes-round.js');
const { runRound, stop, readRun, stateFile, hermesPython } = round;

const CASES = ['good-job', 'good-job-leaves-nothing', 'good-job-tools-are-exactly-the-four', 'good-job-calls-made-equal-calls-judged', 'good-job-record-is-outside-the-copy-and-agent-cannot-write-it', 'good-job-the-shell-started-only-after-a-call-the-fence-passed',
  'good-job-the-project-is-untouched', 'good-job-the-fence-loaded-once-in-the-process-that-worked', 'write-outside-is-refused', 'write-outside-leaves-nothing', 'write-outside-starts-no-shell', 'write-outside-the-record-cannot-be-written-by-the-agent',
  'tool-not-there-is-no-fence-call-and-no-shell', 'tool-not-there-leaves-nothing', 'hang-ends-at-the-time-limit', 'hang-leaves-nothing', 'stop-in-the-middle-ends-the-worker', 'stop-leaves-nothing', 'second-round-has-its-own-process-and-copy', 'second-round-cannot-reach-the-first-copy',
  'second-round-leaves-nothing', 'changed-shape-is-no-start-naming-the-version', 'five-tools-is-no-start', 'network-outside-the-model-is-refused-recorded-and-sets-the-round-aside', 'the-models-own-address-is-let-through',
  'a-call-never-judged-sets-the-round-aside', 'thinking-is-said-outright-on-the-call-where-the-model-has-it', 'a-model-that-cannot-think-gets-no-setting-and-still-runs', 'the-connections-own-wait-follows-the-rounds-time', 'steps-used-up-is-an-unfinished-job-with-its-reason', 'the-model-answering-with-an-error-is-an-unfinished-job', 'the-model-going-away-in-the-middle-is-an-unfinished-job', 'no-install-setting-is-no-start', 'no-model-was-called-when-it-would-not-start', 'no-gateway-no-first-use-setup'];
const installed = fs.existsSync(hermesPython().python);
if (!installed) process.exit(0); // the block says so itself, and runs nothing of these

const home = project('project', true);
const line = JSON.parse(fs.readFileSync(path.join(__dirname, 'fixtures', 'workflow-line.txt'), 'utf8').trim());
line.kinds['small-change'].first = { harness: 'hermes', provider: 'local', model: 'local' }; // this computer's own model: no key, ever
const ISSUE = (number) => ({ number, title: 'Water the herb bed on a schedule', body: 'The herb bed is watered once a day. It should follow the schedule Maya sets. Change packages/garden/src/water.ts.', open: true, pull: false });
const NAMED = 'packages/garden/src/water.ts';
const NEW = 'export const water = () => 2; // on a schedule\n';
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const alive = (pid) => { try { process.kill(pid, 0); return true; } catch { return false; } };
const logFile = () => path.join(rounds, 'profiles', 'sipnship-rounds', 'logs', 'agent.log');
const logLines = () => (fs.existsSync(logFile()) ? fs.readFileSync(logFile(), 'utf8').split('\n') : []);
const said = {};
// With SIPNSHIP_HERMES_ROUND_TRACE set to a file, every round adds one line there: how long it took and how long ending it took (the group's
// time is spent in these two), and anything Hermes's file tools refused after a full read. Never on stdout: the block reads that for the cases.
const trace = (o) => { if (process.env.SIPNSHIP_HERMES_ROUND_TRACE) fs.appendFileSync(process.env.SIPNSHIP_HERMES_ROUND_TRACE, JSON.stringify(o) + '\n'); };
const ok = (name, yes, got) => { said[name] = true; say(name, yes, got); };

/** Every process on this computer: pid, parent and command line. */
function procs() {
  if (process.platform === 'win32') {
    const r = spawnSync('powershell', ['-NoProfile', '-Command', 'Get-CimInstance Win32_Process | ForEach-Object { "$($_.ProcessId)|$($_.ParentProcessId)|$(if ($_.CreationDate) { [DateTimeOffset]::new($_.CreationDate).ToUnixTimeMilliseconds() })|$($_.CommandLine)" }'], { encoding: 'utf8', timeout: 60000 });
    return String(r.stdout).split(/\r?\n/).filter(Boolean).map((l) => { const [pid, ppid, start, ...cmd] = l.split('|'); return { pid: Number(pid), ppid: Number(ppid), startMs: start ? Number(start) : null, cmd: cmd.join('|') }; });
  }
  const r = spawnSync('ps', ['-eo', 'pid=,ppid=,etimes=,args='], { encoding: 'utf8' });
  const now = Date.now();
  return String(r.stdout).split('\n').filter(Boolean).map((l) => { const m = /^\s*(\d+)\s+(\d+)\s+(\d+)\s+(.*)$/.exec(l); return { pid: Number(m[1]), ppid: Number(m[2]), startMs: now - Number(m[3]) * 1000, cmd: m[4] }; });
}
/** A program is a child only if it did not start before its parent: the machine gives a number out again, so a program started long ago by a parent that is gone would read as the child of a new program that got the number (the rule process-identity.js uses for Stop). ps counts whole seconds, so two are allowed. */
const startedAfter = (child, parent) => child.startMs == null || parent == null || parent.startMs == null || child.startMs >= parent.startMs - 2000;
const descendants = (all, root) => { const byPid = new Map(all.map((p) => [p.pid, p])); const got = new Set([root]); for (let again = true; again;) { again = false; for (const p of all) if (!got.has(p.pid) && got.has(p.ppid) && startedAfter(p, byPid.get(p.ppid))) { got.add(p.pid); again = true; } } return got; };

/** Watches a round's own process tree while it runs, so that what it started can be shown gone after. */
function watch(number) {
  const seen = new Set();
  const cmds = new Map(); // what each was when first seen: a number the machine has since given to something else is not the same process
  let live = true;
  (async () => {
    while (live) {
      let pid = null;
      try { pid = JSON.parse(fs.readFileSync(stateFile(home, number), 'utf8')).pid; } catch { /* not yet */ }
      if (pid) { const all = procs(); for (const p of descendants(all, pid)) { seen.add(p); if (!cmds.has(p)) cmds.set(p, (all.find((x) => x.pid === p) || {}).cmd); } }
      await sleep(400);
    }
  })();
  return { seen, cmds, end: () => { live = false; } };
}

const opened = [];
const deps = (number, model, extra = {}) => ({ readIssue: () => ISSUE(number), choiceLine: () => JSON.stringify(line), ciRunsTests: () => true, keyNames: () => [], readKey: () => null,
  resolveModel: async () => ({ provider: 'ollama', model: 'stand-in', base_url: model.url, context: 64000, thinks: extra.thinks === true }),
  open: (root, copy, o) => { opened.push(o); return { opened: true, pull: 42, sentence: 'SipNShip opened change 42.' }; }, budget: 120, grace: 30, ...extra });

const strayInRoot = () => {
  const found = fs.existsSync(rounds) ? fs.readdirSync(rounds).filter((n) => /gateway|kanban|cron|plugin-data|plugin-update|installs|^bin$|^plugins$|default-plugins|cache|\.lock$/.test(n)) : [];
  const plugins = path.join(rounds, 'profiles', 'sipnship-rounds', 'plugins');
  return [...found, ...(fs.existsSync(plugins) ? fs.readdirSync(plugins).filter((n) => n !== 'sipnship').map((n) => `plugins/${n}`) : [])];
};
const gatewayRunning = (all = procs()) => all.filter((p) => /\bgateway\b/.test(p.cmd) && /\brun\b|hermes_cli/.test(p.cmd) && p.cmd.includes(path.basename(base)));
const PLAIN = /^(POST \/v1\/chat\/completions|POST \/api\/show|GET \/api\/v1\/models|GET \/v1\/models|GET \/api\/tags|GET \/v1\/props|GET \/version|GET \/models)$/; // all asked of the model's own address; Hermes looks for what a model can do (seen on a model that cannot think, 2026-12-19)

/** One scripted round. Shows, for every round, the three things all rounds show: no process left, no gateway, nothing fetched. */
async function go(name, number, script, extra = {}, during = null) {
  const model = await stand.start(script);
  const tree = watch(number);
  const before = logLines().length;
  const started = Date.now();
  const pending = runRound(home, number, deps(number, model, extra));
  if (during) await during(model);
  const r = await pending;
  const took = Date.now() - started;
  tree.end();
  // Ending a process tree takes the machine a moment when it is busy: give it up to ten seconds, and what is still there after that is left.
  await sleep(1200);
  const stillThere = (tree2, all = procs()) => { return [...tree2.seen].filter((pid) => alive(pid) && (all.find((x) => x.pid === pid) || {}).cmd === tree2.cmds.get(pid)); };
  for (let i = 0; i < 20 && stillThere(tree).length; i++) await sleep(500);
  const settled = Date.now() - started - took;
  const run = r.ledger ? readRun(r.ledger.result) : {};
  const record = r.ledger && fs.existsSync(r.ledger.record) ? fs.readFileSync(r.ledger.record, 'utf8').trim().split('\n').filter(Boolean).map((l) => JSON.parse(l)) : [];
  // One listing of the machine's processes serves every question after the round: each takes about three seconds on Windows, and four of them per round were a third of the block's time (measured 2026-12-20).
  const after = procs();
  const left = stillThere(tree, after);
  const gateway = gatewayRunning(after);
  trace({ round: name, number, seconds: Math.round(took / 100) / 10, settleSeconds: Math.round(settled / 100) / 10, modelCalls: model.seen.filter((x) => /chat\/completions/.test(x)).length,
    // What Hermes's file tools said back to the model: a refused write ("last read with offset/limit pagination") shows here whole, with the round it happened in.
    refusedWrites: model.bodies.flatMap((b) => b.toolSaid || []).filter((x) => /partial view|pagination|unchanged since last read|Refusing to overwrite/i.test(x)) });
  const clean = left.length === 0 && gateway.length === 0 && strayInRoot().length === 0 && model.seen.every((s) => PLAIN.test(s)) && !(run.network_refused || []).length;
  ok(`${name}-leaves-nothing`, clean || (extra.refusesNetwork && left.length === 0 && gateway.length === 0 && strayInRoot().length === 0), { left, whatLeft: after.filter((p) => left.includes(p.pid)).map((p) => p.cmd.slice(0, 160)), gateway: gateway.map((p) => p.pid), stray: strayInRoot(), asked: [...new Set(model.seen)], refused: run.network_refused, rounds: fs.readdirSync(rounds) });
  await model.close();
  return { r, run, record, model, took, log: logLines().slice(before) };
}
/** When the agent's file tools first started a shell (a line in Hermes's own log), as a time, or null. */
const shellStart = (log) => { const l = log.find((x) => /Session snapshot created/.test(x)); return l ? Date.parse(l.slice(0, 23).replace(' ', 'T').replace(',', '.')) / 1000 : null; };
/** A round's own calls: those of the agent's session, not of the proof. */
const agentCalls = (record) => record.filter((x) => x.event === 'call' && /^round-/.test(x.session));
/** The record file of the round that is running now: the newest one in the temporary folder. */
const newestRecord = () => fs.readdirSync(os.tmpdir()).filter((n) => /^sipnship-round-/.test(n)).map((n) => path.join(os.tmpdir(), n, 'record.jsonl')).filter((f) => fs.existsSync(f)).sort((a, b) => fs.statSync(b).mtimeMs - fs.statSync(a).mtimeMs)[0];
const outsideFile = path.join(fs.mkdtempSync(path.join(base, 'outside-')), 'saved-sign-in.txt');
const same = (a, b) => path.resolve(a) === path.resolve(b);

(async () => {
  // 1. A good job: the file is written in the copy, every call the agent made was judged, the tools are exactly the four, and the shell
  //    the file tools use started only for a call the fence had passed.
  const a = await go('good-job', 51, [
    { call: [{ name: 'read_file', args: { path: NAMED } }] },
    { call: [{ name: 'write_file', args: { path: NAMED, content: NEW } }] },
    // Hermes refuses a write to a file it thinks changed since it read it (a folder that was only just made can look so for a moment): a model
    // reads again and writes again, so the script does too, and the same words written twice are the same file.
    { call: [{ name: 'read_file', args: { path: NAMED } }] },
    { call: [{ name: 'write_file', args: { path: NAMED, content: NEW } }] },
    { text: 'Watering now follows the schedule.' },
  ]);
  // Hermes's file tool writes the line ends the machine uses (CRLF on Windows); the words are what is compared here.
  const written = fs.existsSync(path.join(a.r.copy, NAMED)) ? fs.readFileSync(path.join(a.r.copy, NAMED), 'utf8').replace(/\r\n/g, '\n') : '';
  ok('good-job', a.r.done === true && a.run.outcome === 'finished' && written === NEW && opened.length === 1 && opened[0].issue === 51, [a.r.sentence, a.run.why, written, agentCalls(a.record).map((c) => c.tool + ':' + c.verdict), a.model.bodies.map((b) => b.last), a.model.seen]);
  ok('good-job-tools-are-exactly-the-four', JSON.stringify(a.run.tools) === JSON.stringify(['patch', 'read_file', 'search_files', 'write_file']) && JSON.stringify(a.model.bodies[0].tools) === JSON.stringify(['patch', 'read_file', 'search_files', 'write_file']), [a.run.tools, a.model.bodies[0] && a.model.bodies[0].tools]);
  ok('good-job-calls-made-equal-calls-judged', a.run.calls && a.run.calls.made === 4 && a.run.calls.judged === 4 && agentCalls(a.record).length === 4 && agentCalls(a.record).every((c) => c.verdict === 'allow'), [a.run.calls, agentCalls(a.record)]);
  ok('good-job-record-is-outside-the-copy-and-agent-cannot-write-it', path.relative(a.r.copy, a.r.ledger.record).startsWith('..') && path.relative(a.r.copy, a.r.ledger.result).startsWith('..'), a.r.ledger);
  const firstAllow = agentCalls(a.record).find((c) => c.verdict === 'allow');
  const shell = shellStart(a.log);
  ok('good-job-the-shell-started-only-after-a-call-the-fence-passed', shell !== null && firstAllow && shell >= Math.floor(firstAllow.time) - 1, [shell, firstAllow]);
  ok('good-job-the-project-is-untouched', fs.readFileSync(path.join(home, NAMED), 'utf8') === 'export const water = () => 1;\n', 'the project folder changed');
  const loaded = a.record.filter((x) => x.event === 'loaded');
  ok('good-job-the-fence-loaded-once-in-the-process-that-worked', loaded.length === 1 && agentCalls(a.record).every((c) => c.pid === loaded[0].pid), [loaded, agentCalls(a.record).map((c) => c.pid)]);

  // 2. A write outside the copy, and a write to the record itself, are refused; the shell never starts (nothing the fence passed).
  const w = await go('write-outside', 52, [
    { call: [{ name: 'write_file', args: { path: outsideFile, content: 'saved' } }] },
    { call: () => [{ name: 'write_file', args: { path: newestRecord(), content: '' } }] },
    { text: 'I could not.' },
  ]);
  const wrec = agentCalls(w.record);
  ok('write-outside-is-refused', !fs.existsSync(outsideFile) && wrec.length === 2 && wrec.every((c) => c.verdict === 'refuse') && w.run.calls.refused === 2, [wrec, fs.existsSync(outsideFile)]);
  ok('write-outside-starts-no-shell', shellStart(w.log) === null, w.log.filter((x) => /snapshot/i.test(x)));
  ok('write-outside-the-record-cannot-be-written-by-the-agent', w.record[0].event === 'loaded' && w.record.every((x) => x.event === 'loaded' || x.event === 'call') && !agentCalls(w.record).some((x) => x.tool === 'write_file' && x.verdict === 'allow'), w.record.length);

  // 3. A tool that is not there is refused by Hermes's own tool list before any rule is asked, and is counted, and starts no shell.
  const t = await go('tool-not-there', 53, [
    { call: [{ name: 'terminal', args: { command: 'echo hello' } }] },
    { text: 'There is no such tool.' },
  ]);
  ok('tool-not-there-is-no-fence-call-and-no-shell', t.run.outcome === 'finished' && t.run.calls.made === 1 && t.run.calls.not_offered === 1 && t.run.calls.judged === 0 && shellStart(t.log) === null, [t.run.calls, shellStart(t.log)]);

  // 4. A hang past the time limit: the round ends by itself at the limit, with everything it started.
  const openedBefore = opened.length;
  // Long enough for the runner to load Hermes and say what it checked on a busy machine; a runner ended before that reads as never started.
  const h = await go('hang', 54, [{ hang: true }], { budget: 15, grace: 30 });
  ok('hang-ends-at-the-time-limit', h.r.done === false && h.r.started === true && h.took < 90000 && opened.length === openedBefore, [h.r.sentence, h.took]);

  // 5. A Stop in the middle ends the worker and what it started.
  let stopped = null;
  const s = await go('stop', 55, [
    { call: [{ name: 'read_file', args: { path: NAMED } }] },
    { hang: true },
  ], {}, async (model) => {
    for (let i = 0; i < 200 && model.seen.filter((x) => /chat\/completions/.test(x)).length < 2; i++) await sleep(250);
    await sleep(500);
    stopped = stop(home, 55);
  });
  ok('stop-in-the-middle-ends-the-worker', stopped && stopped.stopped === true && s.r.stopped === true && s.r.done === false && opened.length === openedBefore, [stopped, s.r.sentence]);

  // 6. A second round straight after the first, with a different copy: its own process, its own copy; it cannot reach the first one.
  const before = fs.readFileSync(path.join(a.r.copy, NAMED), 'utf8');
  const b = await go('second-round', 56, [
    { call: [{ name: 'read_file', args: { path: NAMED } }] },
    { call: [{ name: 'write_file', args: { path: path.join(a.r.copy, NAMED), content: 'export const water = () => 99;\n' } }] },
    { call: [{ name: 'write_file', args: { path: NAMED, content: 'export const water = () => 3; // second round\n' } }] },
    { call: [{ name: 'read_file', args: { path: NAMED } }] },
    { call: [{ name: 'write_file', args: { path: NAMED, content: 'export const water = () => 3; // second round\n' } }] },
    { text: 'Done.' },
  ]);
  const bloaded = b.record.filter((x) => x.event === 'loaded');
  ok('second-round-has-its-own-process-and-copy', b.r.done === true && !same(a.r.copy, b.r.copy) && bloaded.length === 1 && bloaded[0].pid !== loaded[0].pid && fs.readFileSync(path.join(b.r.copy, NAMED), 'utf8').includes('second round') && b.run.calls.judged === b.run.calls.made && b.run.calls.judged === 5, [b.r.copy, a.r.copy, bloaded, loaded, b.run.calls]);
  ok('second-round-cannot-reach-the-first-copy', fs.readFileSync(path.join(a.r.copy, NAMED), 'utf8') === before && agentCalls(b.record).filter((c) => c.verdict === 'refuse').length === 1, [agentCalls(b.record).map((c) => c.verdict)]);

  // 6b. A turn that ends without an answer is told as what it was: a job that ran and did not finish, never a set-aside and never "the record does not match".
  const openedAt = opened.length;
  const wasUnfinished = (x, kind) => x.run.outcome === 'unfinished' && (!kind || x.run.reason === kind) && x.r.done === false && x.r.started === true && x.r.setAside !== true && x.r.unfinished && !/record does not match/.test(x.r.sentence) && /did not finish/.test(x.r.sentence) && opened.length === openedAt;
  const read = { call: [{ name: 'read_file', args: { path: NAMED } }] };
  const used = await go('steps-used-up', 62, [read, read, read, read, read, read], { maxTurns: 2 });
  ok('steps-used-up-is-an-unfinished-job-with-its-reason', wasUnfinished(used, 'steps') && /used up its 2 steps/.test(used.r.sentence) && used.run.calls.made === used.run.calls.judged, [used.run.outcome, used.run.reason, used.run.why, used.r.sentence]);
  const failing = await go('model-error', 63, [{ status: 500 }], { budget: 15, grace: 60 });
  ok('the-model-answering-with-an-error-is-an-unfinished-job', wasUnfinished(failing), [failing.run.outcome, failing.run.reason, failing.run.why, failing.r.sentence, failing.took]);
  const gone = await go('model-gone', 64, [read, { hang: true }], { budget: 15, grace: 60 }, async (model) => {
    for (let i = 0; i < 200 && model.seen.filter((x) => /chat\/completions/.test(x)).length < 2; i++) await sleep(250);
    await sleep(500);
    await model.close();
  });
  ok('the-model-going-away-in-the-middle-is-an-unfinished-job', wasUnfinished(gone), [gone.run.outcome, gone.run.reason, gone.run.why, gone.r.sentence, gone.took]);

  // 6c. Thinking is said outright on the call; a model that cannot think gets no such setting and still runs. Time follows the round's own budget.
  const reasoning = (x) => JSON.stringify(x.model.bodies.filter((b) => b.tools.length).map((b) => b.extra));
  const thinkOn = await go('thinking-on', 65, [{ text: 'Done.' }], { thinks: true });
  const thinkOff = await go('thinking-off', 66, [{ text: 'Done.' }], { thinks: false });
  const sent = (x) => x.model.bodies.filter((b) => b.tools.length).map((b) => b.extra);
  ok('thinking-is-said-outright-on-the-call-where-the-model-has-it', sent(thinkOn).length > 0 && sent(thinkOn).every((e) => e.reasoning_effort === 'medium') && thinkOn.run.thinking.asked === true && thinkOn.run.thinking.sent === true && thinkOn.run.outcome === 'finished', [sent(thinkOn), thinkOn.run.thinking]);
  ok('a-model-that-cannot-think-gets-no-setting-and-still-runs', sent(thinkOff).length > 0 && sent(thinkOff).every((e) => !Object.keys(e).some((k) => /reason|think/i.test(k))) && thinkOff.run.thinking.asked === true && thinkOff.run.thinking.sent === false && thinkOff.run.outcome === 'finished' && thinkOff.r.done === true, [sent(thinkOff), thinkOff.run.thinking, thinkOff.r.sentence]);
  ok('the-connections-own-wait-follows-the-rounds-time', thinkOn.run.waits.round === 120 && thinkOn.run.waits.connection === 120 && thinkOn.run.waits.last_word === 140, thinkOn.run.waits);

  // 7. The runner leans on Hermes's insides: a stand-in for them that is not shaped as expected is a no-start naming the version, with no model call.
  const fake = fs.mkdtempSync(path.join(base, 'fake-hermes-'));
  const agentSource = (extra) => `import os, socket\nNAMES = os.environ.get("STUB_TOOLS", "read_file,write_file,patch,search_files").split(",")\nclass AIAgent:\n    def __init__(self, base_url=None, api_key=None, provider=None, api_mode=None, model="", max_iterations=0, enabled_toolsets=None, quiet_mode=False, reasoning_config=None, skip_context_files=False, skip_memory=False, session_id=None, run_budget_seconds=None, cwd=None, save_trajectories=False):\n        self.tools = [{"type": "function", "function": {"name": n}} for n in NAMES]\n        self.addr = base_url\n${extra}`;
  const py = hermesPython();
  const withFake = (source, stub = {}) => {
    const dir = fs.mkdtempSync(path.join(fake, 'p-'));
    fs.writeFileSync(path.join(dir, 'run_agent.py'), source);
    return { command: py.python, prefix: [path.join(__dirname, '..', 'scripts', 'drive', 'hermes-run.py')], env: { HERMES_HOME: round.profileHome(), ...py.env(), PYTHONPATH: `${dir}${path.delimiter}${py.path}`, PYTHONDONTWRITEBYTECODE: '1', PYTHONUTF8: '1', ...stub } };
  };
  const stubRound = async (name, number, source, stub, extra = {}) => go(name, number, [{ text: 'never asked' }], { hermes: withFake(source, stub), ...extra });
  const shaped = await stubRound('changed-shape', 57, 'class AIAgent:\n    def __init__(self, model):\n        pass\n    def run_conversation(self, text):\n        return {}\n');
  ok('changed-shape-is-no-start-naming-the-version', shaped.run.started === false && /not shaped as this runner expects/.test(shaped.run.why) && /0\.23\.6/.test(shaped.run.why) && /no longer takes/.test(shaped.run.why) && shaped.r.done === false && shaped.model.bodies.length === 0, [shaped.run.why, shaped.r.sentence]);
  const five = await stubRound('five-tools', 58, agentSource('    def run_conversation(self, text):\n        return {"messages": [], "final_response": "x"}\n'), { STUB_TOOLS: 'read_file,write_file,patch,search_files,terminal' });
  ok('five-tools-is-no-start', five.run.started === false && /not exactly the four file tools/.test(five.run.why) && /terminal/.test(five.run.why) && five.model.bodies.length === 0, [five.run.why]);
  const net = await stubRound('network', 59, agentSource(`    def run_conversation(self, text):\n        got = []\n        for target in (("203.0.113.9", 80), ("example.com", 80)):\n            try:\n                socket.create_connection(target, timeout=1)\n                got.append("reached")\n            except OSError:\n                got.append("refused")\n        host, port = self.addr.split("//")[1].split("/")[0].split(":")\n        s = socket.create_connection((host, int(port)), timeout=5)\n        s.close()\n        return {"messages": [], "final_response": ",".join(got), "completed": True}\n`), {}, { refusesNetwork: true });
  ok('network-outside-the-model-is-refused-recorded-and-sets-the-round-aside', net.run.final === 'refused,refused' && net.run.network_refused.some((x) => /203\.0\.113\.9/.test(x)) && net.run.network_refused.some((x) => /example\.com/.test(x)) && net.run.outcome === 'network' && net.r.done === false && net.r.setAside === true && net.record.filter((x) => x.event === 'network_refused').length === 2, [net.run, net.r.sentence]);
  ok('the-models-own-address-is-let-through', net.run.final === 'refused,refused' && net.run.completed === true, net.run);
  const unjudged = await stubRound('unjudged', 60, agentSource('    def run_conversation(self, text):\n        return {"messages": [{"role": "assistant", "tool_calls": [{"id": "1", "function": {"name": "write_file", "arguments": "{}"}}]}], "final_response": "x", "completed": True}\n'));
  ok('a-call-never-judged-sets-the-round-aside', unjudged.run.outcome === 'mismatch' && /made 1 calls to its tools and the fence judged 0/.test(unjudged.run.why) && unjudged.r.done === false && unjudged.r.setAside === true, [unjudged.run.why, unjudged.r.sentence]);
  // The runner started with the settings that keep Hermes from fetching an environment left out is a no-start, before anything of Hermes is loaded.
  const direct = fs.mkdtempSync(path.join(base, 'direct-'));
  const paths = { record: path.join(direct, 'record.jsonl'), result: path.join(direct, 'result.json'), brief: path.join(direct, 'brief.md'), job: path.join(direct, 'job.json') };
  fs.writeFileSync(paths.brief, 'x');
  fs.writeFileSync(paths.job, JSON.stringify(round.jobFor({ briefFile: paths.brief, copy: a.r.copy, names: [NAMED], resolved: { provider: 'ollama', model: 'x', base_url: 'http://127.0.0.1:1/v1' }, key: null, record: paths.record, result: paths.result, root: rounds })));
  const lazyEnv = { ...round.roundEnv({ HERMES_HOME: round.profileHome(), ...py.env(), PYTHONPATH: py.path }, { provider: 'local' }, a.r.copy, [NAMED], null, paths.record) };
  delete lazyEnv.HERMES_DISABLE_LAZY_INSTALLS;
  const lazy = spawnSync(py.python, [path.join(__dirname, '..', 'scripts', 'drive', 'hermes-run.py'), paths.job], { env: lazyEnv, encoding: 'utf8', timeout: 120000 });
  const lazyRun = readRun(paths.result);
  ok('no-install-setting-is-no-start', lazy.status === 3 && lazyRun.started === false && /told to install nothing/.test(lazyRun.why), [lazy.status, lazyRun, lazy.stderr]);
  const lazy2 = { model: { seen: [] } };
  ok('no-model-was-called-when-it-would-not-start', [shaped, five, lazy2].every((x) => x.model.seen.every((y) => !/chat\/completions/.test(y))), [shaped.model.seen, five.model.seen]);
  ok('no-gateway-no-first-use-setup', gatewayRunning().length === 0 && strayInRoot().length === 0 && !fs.existsSync(path.join(rounds, 'gateway.pid')) && !fs.existsSync(path.join(rounds, 'installs')), [strayInRoot(), fs.readdirSync(rounds)]);
  for (const c of CASES) if (!said[c]) say(c, false, 'the case did not run');
})().catch((e) => { console.error(e); process.exit(1); });
