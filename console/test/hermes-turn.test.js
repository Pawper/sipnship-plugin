'use strict';
require('./own-temp');
// A Hermes turn in the drive's tick (specs/039-agentic-workflows, #4201): who can work now, then the one fit job, then one
// Hermes round for it. Every outside step is a stand-in: no real Hermes agent starts, no model runs, nothing reaches GitHub.
// Maya's rooftop-garden app is the sample project.
const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const path = require('path');
const { spawn } = require('child_process');
const { runTick } = require('../wake-tick');
const { hermesTurn, stepFor, sweep } = require('../../scripts/drive/hermes-turn.js');

const scratch = path.resolve(__dirname, '..', '..', '..', '.scratch');
const home = () => { fs.mkdirSync(scratch, { recursive: true }); return fs.mkdtempSync(path.join(scratch, 'sns-hermes-turn-')); };
const fixtures = path.resolve(__dirname, '..', '..', 'tests', 'fixtures');
const LINE = fs.readFileSync(path.join(fixtures, 'workflow-line.txt'), 'utf8').trim(); // small-change: Claude first, a hosted Hermes second
const edit = (fn) => { const o = JSON.parse(LINE); fn(o.kinds); return JSON.stringify(o); };
const CLAUDE_ONLY = edit((k) => { k['small-change'].second = { harness: 'claude', provider: 'anthropic', model: 'sonnet', effort: 'high', thinking: true }; });
const LOCAL_SECOND = edit((k) => { k['small-change'].second = { harness: 'hermes', provider: 'local', model: 'local' }; });
const LIMIT = "You've hit your weekly limit · resets 10pm (America/Los_Angeles)\n";
const NOW = Date.parse('2026-12-08T20:00:00Z');
const issue = (number, title, body, more = {}) => ({ number, title, body, labels: ['state:ready'], open: true, pull: false, ...more });
const WATER = issue(37, 'Water the herb bed on a schedule', 'Touches: packages/garden/src/water.ts packages/garden/test/water.test.ts\n\nIt should follow the schedule Maya sets.');
const FOLDER = issue(36, 'Tidy the beds', 'Touches: packages/garden/src\n\nTidy.');

/** The outside world of a turn, as stand-ins that write down what was asked of them. */
// What a round asks of the outside for a hosted choice, answered here: the model it names, the settings Hermes keeps its key in, and the key.
// Nothing in this file asks the installed Hermes or the machine's own Ollama unless a case says so.
const HOSTED = { resolveModel: async (c) => ({ provider: c.provider, model: c.model, base_url: '', context: null }), keyNames: () => ['NEBIUS_API_KEY'], readKey: () => ({ name: 'NEBIUS_API_KEY', value: 'a-stand-in' }) };

function world(root, extra = {}) {
  const w = { calls: [], notes: [], claims: [], released: [], rounds: [], stopped: [], comments: {}, running: false };
  const issues = extra.issues || [WATER];
  w.d = {
    readLine: () => { w.calls.push('line'); return extra.line === undefined ? LINE : extra.line; },
    now: () => NOW,
    local: async () => extra.local,
    machine: () => { w.calls.push('machine'); return extra.machine || 'free'; },
    approved: () => issues.map((i) => i.number),
    sent: () => issues.filter((i) => i.labels.includes('send:hermes')).map((i) => i.number),
    readIssue: (r, n) => { w.calls.push(`issue ${n}`); return issues.find((i) => i.number === n); },
    comments: (r, n) => { w.calls.push(`comments ${n}`); return w.comments[n] || []; },
    postNote: (r, n, body) => { w.notes.push([n, body]); w.comments[n] = [...(w.comments[n] || []), body]; },
    lane: () => 90,
    claim: (r, n) => { w.calls.push(`claim ${n}`); if (w.running && n === 90) return null; w.claims.push(n); return `token-${n}`; },
    release: (r, n, token, why) => { w.released.push([n, token, why]); },
    runRound: async (r, n, o) => { w.rounds.push([n, o.choice]); return extra.round ? extra.round(n) : { done: true, sentence: 'Opened the change for the herb bed.', copy: '/copy' }; },
    stop: (r, n) => { w.stopped.push(n); },
    allowed: () => ({ nebius: { monthlyLimit: 20 } }), paidSync: () => false,
    keepCopy: () => false,
    ...(extra.d || {}),
  };
  return w;
}

test('a Hermes turn does nothing for a project that saved nothing, or whose workflow names no Hermes for small changes', async () => {
  for (const line of ['', 'not json', CLAUDE_ONLY]) {
    const root = home();
    const w = world(root, { line });
    const h = await hermesTurn(root, {}, w.d);
    assert.strictEqual(h.handled, false);
    assert.deepStrictEqual(w.calls, ['line'], 'only the saved workflow is read');
    assert.deepStrictEqual([w.notes, w.claims, w.rounds], [[], [], []]);
    assert.ok(!fs.existsSync(path.join(root, '.scratch', 'drive', 'claude-usage.json')));
  }
});

test('a Hermes turn leaves Claude its round while Claude can work, and posts no note', async () => {
  const root = home();
  const w = world(root, { issues: [WATER, FOLDER] });
  const h = await hermesTurn(root, {}, w.d);
  assert.strictEqual(h.handled, false);
  assert.deepStrictEqual(w.notes, []);
  assert.deepStrictEqual(w.rounds, []);
  assert.ok(!w.calls.some((c) => c.startsWith('issue') || c.startsWith('comments')), 'no issue is read when Hermes has no turn');
});

test('a Hermes turn takes the one fit job when Claude is out of usage, with the choice the saved workflow gave', async () => {
  const root = home();
  const w = world(root, { issues: [FOLDER, WATER] });
  const h = await hermesTurn(root, { usage: { words: LIMIT, resetAt: NOW + 5 * 3600000, retryAt: NOW + 3600000 } }, w.d);
  assert.strictEqual(h.handled, true);
  assert.deepStrictEqual(w.rounds.map((r) => r[0]), [37]);
  assert.strictEqual(w.rounds[0][1].provider, 'nebius');
  assert.match(h.outcome, /Opened the change/);
  assert.deepStrictEqual(w.notes.map((n) => n[0]), [36], 'the one it left for Claude is told once');
  assert.match(w.notes[0][1], /left this one for Claude/);
  assert.deepStrictEqual(w.claims, [90, 37]);
  assert.deepStrictEqual(w.released.map((r) => r[0]).sort(), [37, 90]);
  const kept = JSON.parse(fs.readFileSync(path.join(root, '.scratch', 'drive', 'claude-usage.json'), 'utf8'));
  assert.strictEqual(kept.retryAt, NOW + 3600000);
});

test('a Hermes turn does not start Claude again before the kept time, and says the note once', async () => {
  const root = home();
  const w = world(root, { issues: [FOLDER, WATER] });
  await hermesTurn(root, { usage: { words: LIMIT, resetAt: null, retryAt: NOW + 1800000 } }, w.d);
  const again = await hermesTurn(root, {}, w.d);
  assert.strictEqual(again.handled, true, 'the kept state still holds, so the turn is Hermes alone');
  assert.strictEqual(w.notes.length, 1, 'the same note is not posted twice');
  assert.strictEqual(w.rounds.length, 2);
  const later = world(root, { issues: [WATER] });
  later.d.now = () => NOW + 2 * 3600000;
  assert.strictEqual((await hermesTurn(root, {}, later.d)).handled, false, 'after the kept time Claude is asked again');
});

test('a Hermes turn with neither choice able says why and when Claude is asked again, and starts nothing', async () => {
  const root = home();
  const w = world(root, { line: LOCAL_SECOND, machine: 'busy' });
  const h = await hermesTurn(root, { usage: { words: LIMIT, resetAt: null, retryAt: NOW + 3600000 } }, w.d);
  assert.strictEqual(h.handled, true);
  assert.match(h.outcome, /out of usage/);
  assert.match(h.outcome, /busy/);
  assert.match(h.outcome, /asked again at/);
  assert.deepStrictEqual([w.notes, w.claims, w.rounds], [[], [], []]);
});

test('a Hermes turn with a machine it cannot read starts no Hermes agent', async () => {
  const root = home();
  const w = world(root, { machine: 'unknown' });
  const h = await hermesTurn(root, { usage: { words: LIMIT, resetAt: null, retryAt: NOW + 3600000 } }, w.d);
  assert.strictEqual(h.handled, true);
  assert.match(h.outcome, /could not be read/);
  assert.deepStrictEqual(w.rounds, []);
});

test('a job already running holds the lane, across ticks and computers, and nothing stays claimed', async () => {
  const root = home();
  const w = world(root);
  w.running = true;
  const h = await hermesTurn(root, { usage: { words: LIMIT, resetAt: null, retryAt: NOW + 3600000 } }, w.d);
  assert.strictEqual(h.handled, true);
  assert.match(h.outcome, /already working/);
  assert.deepStrictEqual(w.rounds, []);
  assert.deepStrictEqual(w.released, []);
});

test('a job that fails or is stopped leaves nothing claimed, is left for Claude with a note, and is not tried again on the same words', async () => {
  const root = home();
  const w = world(root, { round: () => ({ done: false, started: true, sentence: 'Hermes did not finish the job, so nothing was sent to GitHub.' }) });
  const usage = { words: LIMIT, resetAt: null, retryAt: NOW + 3600000 };
  const h = await hermesTurn(root, { usage }, w.d);
  assert.strictEqual(h.handled, true);
  assert.deepStrictEqual(w.released.map((r) => r[0]).sort(), [37, 90]);
  assert.strictEqual(w.notes.length, 1);
  assert.match(w.notes[0][1], /left this one for Claude/);
  await hermesTurn(root, { usage }, w.d);
  assert.strictEqual(w.rounds.length, 1, 'the same words are not tried again by themselves');
  assert.strictEqual(w.notes.length, 1);
  const edited = world(root, { issues: [{ ...WATER, body: `${WATER.body}\nAlso the tomatoes.` }], round: () => ({ done: true, sentence: 'Opened.' }) });
  await hermesTurn(root, { usage }, edited.d);
  assert.strictEqual(edited.rounds.length, 1, 'an issue whose words changed is tried again');
});

test('a round that throws still releases its claims and ends its Hermes agent', async () => {
  const root = home();
  const w = world(root, { round: () => { throw new Error('the stand-in broke'); } });
  const before = process.listenerCount('exit');
  const h = await hermesTurn(root, { usage: { words: LIMIT, resetAt: null, retryAt: NOW + 3600000 } }, w.d);
  assert.strictEqual(h.handled, true);
  assert.deepStrictEqual(w.released.map((r) => r[0]).sort(), [37, 90]);
  assert.deepStrictEqual(w.stopped, [37]);
  assert.strictEqual(process.listenerCount('exit'), before, 'the exit hook that ends the agent is taken off again');
});

test('a Hermes agent left running by a tick that ended is found and ended by the next one', async () => {
  const root = home();
  const kid = spawn(process.execPath, ['-e', 'setInterval(() => {}, 1000)'], { stdio: 'ignore' });
  try {
    const file = path.join(root, 'rounds', 'x-37.json');
    fs.mkdirSync(path.dirname(file), { recursive: true });
    const who = require('../../scripts/drive/process-identity.js').read(kid.pid);
    assert.ok(who.start && who.program, 'the system names the live process: ' + JSON.stringify(who));
    fs.writeFileSync(file, JSON.stringify({ pid: kid.pid, copy: '/copy', started: new Date(NOW - 3 * 3600000).toISOString(), identity: { start: who.start, program: who.program } }));
    const ended = [];
    sweep(path.dirname(file), NOW, (pid) => { ended.push(pid); try { process.kill(pid); } catch { /* gone */ } });
    assert.deepStrictEqual(ended, [kid.pid]);
    assert.strictEqual(JSON.parse(fs.readFileSync(file, 'utf8')).ended, true);
    const fresh = path.join(root, 'rounds', 'y-38.json');
    fs.writeFileSync(fresh, JSON.stringify({ pid: 1, copy: '/copy', started: new Date(NOW - 60000).toISOString() }));
    const none = [];
    sweep(path.dirname(file), NOW, (pid) => none.push(pid));
    assert.deepStrictEqual(none, [], 'a job still inside its time is left alone, and an ended one is not ended twice');
  } finally { kid.kill(); }
});

test('a round is called left behind only after its own time: 30 minutes and more for a hosted model, 15 for the local one', async () => {
  const root = home();
  const dir = path.join(root, 'rounds');
  fs.mkdirSync(dir, { recursive: true });
  const at = (minutes, budget) => JSON.stringify({ pid: 1, copy: '/copy', started: new Date(NOW - minutes * 60000).toISOString(), ...(budget ? { budget } : {}) });
  fs.writeFileSync(path.join(dir, 'hosted-37.json'), at(25, 1800));
  fs.writeFileSync(path.join(dir, 'hosted-late-38.json'), at(33, 1800));
  fs.writeFileSync(path.join(dir, 'local-39.json'), at(18, 900));
  fs.writeFileSync(path.join(dir, 'local-fresh-40.json'), at(12, 900));
  fs.writeFileSync(path.join(dir, 'old-no-budget-41.json'), at(25));
  sweep(dir, NOW, () => {});
  const ended = (f) => JSON.parse(fs.readFileSync(path.join(dir, f), 'utf8')).ended === true;
  assert.strictEqual(ended('hosted-37.json'), false, 'a hosted round 25 minutes in is still inside its 30');
  assert.strictEqual(ended('hosted-late-38.json'), true, 'and one past 30 minutes and its slack is ended');
  assert.strictEqual(ended('local-39.json'), true, 'a local round past 15 minutes and its slack is ended');
  assert.strictEqual(ended('local-fresh-40.json'), false);
  assert.strictEqual(ended('old-no-budget-41.json'), false, 'a state file with no budget is given the longest time, not the shortest');
});

test('a tick with no saved Hermes choice starts exactly the commands it started before', async () => {
  const stub = (calls) => async (cmd, args) => { calls.push([cmd, args.slice(0, 2).join(' ')]); return { status: 0, stdout: cmd === 'sh' ? 'start: 1 goal\n' : '' }; };
  const baseline = [];
  await runTick({ root: home(), plugin: '/plugin', run: stub(baseline) });
  for (const line of ['', CLAUDE_ONLY]) {
    const calls = [];
    const root = home();
    const w = world(root, { line });
    const r = await runTick({ root, plugin: '/plugin', run: stub(calls), hermes: stepFor(root, w.d) });
    assert.deepStrictEqual(calls, baseline, 'the same programs with the same first arguments, in the same order');
    assert.strictEqual(r.model, true);
  }
});

test('a tick whose Claude run is out of usage asks again in the same tick and gives the round to Hermes', async () => {
  const calls = [];
  const run = async (cmd, args) => { calls.push(cmd); return cmd === 'sh' ? { status: 0, stdout: 'start: 1 goal\n' } : cmd === 'claude' ? { status: 1, stdout: LIMIT } : { status: 0, stdout: '' }; };
  const root = home();
  const w = world(root);
  const r = await runTick({ root, plugin: '/plugin', run, hermes: stepFor(root, w.d) });
  assert.deepStrictEqual(calls.filter((c) => c === 'claude').length, 1, 'Claude was tried once, its refusal read');
  assert.deepStrictEqual(w.rounds.map((x) => x[0]), [37]);
  assert.strictEqual(r.model, true, 'Claude was started once and refused, so it ran');
  assert.match(r.outcome, /Opened the change/);
  // The next tick does not start Claude to be refused again.
  const calls2 = [];
  const run2 = async (cmd) => { calls2.push(cmd); return cmd === 'sh' ? { status: 0, stdout: 'start: 1 goal\n' } : { status: 0, stdout: '' }; };
  const w2 = world(root, { issues: [WATER] });
  w2.d.now = () => Date.now();
  const r2 = await runTick({ root, plugin: '/plugin', run: run2, hermes: stepFor(root, w2.d) });
  assert.ok(!calls2.includes('claude'), 'while the kept time stands Claude is not started');
  assert.strictEqual(r2.model, false);
});

test('a tick whose Claude run succeeds clears what was kept about usage', async () => {
  const root = home();
  const file = path.join(root, '.scratch', 'drive', 'claude-usage.json');
  fs.mkdirSync(path.dirname(file), { recursive: true });
  fs.writeFileSync(file, JSON.stringify({ words: LIMIT, resetAt: null, retryAt: 1 }));
  const run = async (cmd) => (cmd === 'sh' ? { status: 0, stdout: 'start: 1 goal\n' } : { status: 0, stdout: '' });
  const w = world(root);
  w.d.now = () => NOW;
  await runTick({ root, plugin: '/plugin', run, hermes: stepFor(root, w.d) });
  assert.ok(!fs.existsSync(file));
});

test('a round takes the choice it is given only when the saved workflow names that very Hermes choice', async () => {
  const { runRound } = require('../../scripts/drive/hermes-round.js');
  const deps = (choice) => ({ readIssue: () => WATER, choiceLine: () => LINE, install: () => {}, ...HOSTED, ciRunsTests: () => true, readRun: () => ({ started: true, outcome: 'finished', network_refused: [] }), makeCopy: () => { throw new Error('stop here'); }, choice });
  const named = await runRound(home(), 37, deps({ harness: 'hermes', provider: 'nebius', model: 'glm-5.3' }));
  assert.match(named.sentence, /work copy could not be made/, 'the second choice the workflow names went past the choice');
  for (const given of [{ harness: 'hermes', provider: 'nebius', model: 'another' }, { harness: 'hermes', provider: 'local', model: 'local' }, { harness: 'claude', provider: 'anthropic', model: 'haiku' }]) {
    const refused = await runRound(home(), 37, deps(given));
    assert.match(refused.sentence, /does not give this kind of work to Hermes/, JSON.stringify(given));
  }
  const first = await runRound(home(), 37, deps(undefined));
  assert.match(first.sentence, /does not give this kind of work to Hermes/, 'with no choice given, only a Hermes first choice is read, as before');
});

// ---- the real readers, with only the outside program (gh) faked: GitHub's own JSON shape in, a picked job out ----

const FAKE_GH = `
const fs = require('fs');
const a = process.argv.slice(2);
const log = process.env.FAKE_GH_LOG;
const line = a.join(' ');
fs.appendFileSync(log, JSON.stringify({ args: a, body: (a.find((x) => x.startsWith('body=@')) || '').slice(6) ? fs.readFileSync(a.find((x) => x.startsWith('body=@')).slice(6), 'utf8') : null }) + '\\n');
if (/issues\\/37$/.test(line)) process.stdout.write(JSON.stringify({ number: 37, title: 'Water the herb bed on a schedule', state: 'open', body: ${JSON.stringify(WATER.body)}, labels: [{ id: 1, name: 'state:ready', color: 'fff' }, { id: 2, name: 'bug' }] }));
else if (/issues\\/36$/.test(line)) process.stdout.write(JSON.stringify({ number: 36, title: 'Tidy the beds', state: 'open', body: ${JSON.stringify(FOLDER.body)}, labels: [{ name: 'state:ready' }] }));
else if (/issues\\/35$/.test(line)) process.stdout.write(JSON.stringify({ number: 35, title: 'Rain sensor', state: 'open', pull_request: { url: 'x' }, labels: [] }));
else if (/actions\\/variables\\/SIPNSHIP_PAID_PROVIDERS/.test(line)) process.stdout.write('{"v":1,"paid":{"nebius":{"monthlyLimit":20}}}\\n');
else if (/actions\\/variables/.test(line)) process.stdout.write(process.env.FAKE_GH_LINE + '\\n');
else if (/issues\\/\\d+\\/comments\\?/.test(line)) process.stdout.write('["an old comment"]');
else if (/issues\\?labels=drive/.test(line)) process.stdout.write('90\\n');
else if (/-X POST/.test(line)) process.stdout.write('{}');
else process.exit(1);
`;

function fakeGh(extra = {}) {
  const dir = home();
  const script = path.join(dir, 'fake-gh.js');
  fs.writeFileSync(script, FAKE_GH);
  const logFile = path.join(dir, 'gh.log');
  fs.writeFileSync(logFile, '');
  process.env.FAKE_GH_LOG = logFile;
  process.env.FAKE_GH_LINE = extra.line === undefined ? LINE : extra.line;
  const ghProgram = require('../../scripts/drive/gh-program.js');
  const old = ghProgram.use({ command: process.execPath, prefix: [script] });
  return { dir, calls: () => fs.readFileSync(logFile, 'utf8').split('\n').filter(Boolean).map((l) => JSON.parse(l)), restore: () => ghProgram.use(old) };
}

test('the real readers turn GitHub\'s own JSON into a picked job, from the saved variable to the round, with only gh faked', async () => {
  delete process.env.SIPNSHIP_WORKFLOW_MODELS;
  delete process.env.SIPNSHIP_PAID_PROVIDERS;
  const g = fakeGh();
  try {
    const root = home();
    const rounds = [];
    const d = {
      now: () => NOW, machine: () => 'free', local: async () => undefined, approved: () => [35, 36, 37, 99], sweep: () => [],
      claim: (r, n) => `token-${n}`, release: () => {}, stop: () => {},
      runRound: async (r, n, o) => { rounds.push([n, o.choice.provider]); return { done: true, sentence: 'Opened the change for the herb bed.' }; },
    };
    const h = await hermesTurn(root, { usage: { words: LIMIT, resetAt: null, retryAt: NOW + 1800000 } }, d);
    assert.deepStrictEqual(rounds, [[37, 'nebius']], 'the ready issue that names two files is the one job; labels came through as names');
    assert.strictEqual(h.handled, true);
    const posts = g.calls().filter((c) => c.body);
    assert.strictEqual(posts.length, 1, 'the folder issue is told once it is left for Claude');
    assert.match(posts[0].args.join(' '), /issues\/36\/comments/);
    assert.match(posts[0].body, /left-for-claude folder/);
    assert.ok(g.calls().some((c) => /issues\?labels=drive/.test(c.args.join(' '))), 'the drive issue is read for the lane');
  } finally { g.restore(); }
});

test('the real issue reader returns the labels as names, and says an issue it cannot read', () => {
  const round = require('../../scripts/drive/hermes-round.js');
  const g = fakeGh();
  try {
    const i = round.realIssue(home(), 37);
    assert.deepStrictEqual(i.labels, ['state:ready', 'bug']);
    assert.deepStrictEqual([i.number, i.open, i.pull], [37, true, false]);
    assert.strictEqual(round.realIssue(home(), 35).pull, true);
    assert.throws(() => round.realIssue(home(), 12), /could not be read/);
    assert.strictEqual(round.realChoiceLine(home()), LINE);
  } finally { g.restore(); }
});

test('the real approved list and the real machine reading read their own files, and a first reading is unreadable', () => {
  const { real } = require('../../scripts/drive/hermes-turn.js');
  const root = home();
  assert.deepStrictEqual(real.approved(root), []);
  fs.mkdirSync(path.join(root, '.scratch', 'drive'), { recursive: true });
  fs.writeFileSync(path.join(root, '.scratch', 'drive', 'started-goals.txt'), '37\n36 abc 0 -4 12345678901\n');
  assert.deepStrictEqual(real.approved(root), [37, 36]);
  assert.strictEqual(real.machine(root, NOW), 'unknown', 'no quiet reading yet: this one becomes it');
  assert.ok(JSON.parse(fs.readFileSync(path.join(root, '.scratch', 'drive', 'start-quiet.json'), 'utf8')).ms >= 0);
  assert.ok(['free', 'busy'].includes(real.machine(root, NOW)));
});

test('the real claim reads "claimed TOKEN" and nothing else as a claim', () => {
  const { parseClaim } = require('../../scripts/drive/hermes-turn.js');
  assert.strictEqual(parseClaim(0, 'claimed 1700-ab\n'), '1700-ab');
  assert.strictEqual(parseClaim(1, 'taken: another claim\n'), null);
  assert.strictEqual(parseClaim(1, 'claimed 1700-ab\n'), null);
  assert.strictEqual(parseClaim(0, ''), null);
});

// ---- a process number is not a program: only the one that was started is ended ----

const live = () => spawn(process.execPath, ['-e', 'setInterval(() => {}, 1000)'], { stdio: 'ignore' });
const alive = (pid) => { try { process.kill(pid, 0); return true; } catch { return false; } };

test('a state file naming a live process that is not ours leaves that process alive, in the sweep and in Stop', async () => {
  const { read } = require('../../scripts/drive/process-identity.js');
  const round = require('../../scripts/drive/hermes-round.js');
  const other = live();
  try {
    const who = read(other.pid);
    assert.ok(who.start && who.program, JSON.stringify(who));
    const dir = home();
    const file = path.join(dir, 'x-37.json');
    const longAgo = new Date(NOW - 3 * 3600000).toISOString();
    // The number was ours once; the start time kept then is not this process's.
    fs.writeFileSync(file, JSON.stringify({ pid: other.pid, copy: '/copy', started: longAgo, identity: { start: '2020-01-01T00:00:00.0000000Z', program: who.program } }));
    const ended = [];
    const left = sweep(dir, NOW, (pid) => ended.push(pid));
    assert.deepStrictEqual(ended, []);
    assert.match(left[0].why, /belongs to another program/);
    assert.ok(alive(other.pid), 'the other program is still running');
    // Another program with the same start but a different path is not ours either. (On Linux the path never decides: a
    // launcher that replaces itself with another program keeps its number and its start, and is still ours.)
    if (process.platform !== 'linux') {
      fs.writeFileSync(file, JSON.stringify({ pid: other.pid, copy: '/copy', started: longAgo, identity: { start: who.start, program: 'C:\\\\Other\\\\hermes.exe' } }));
      assert.deepStrictEqual(sweep(dir, NOW, (pid) => ended.push(pid)).length, 1);
      assert.deepStrictEqual(ended, []);
    }
    // When the system will not say who it is, it is left and said.
    fs.writeFileSync(file, JSON.stringify({ pid: other.pid, copy: '/copy', started: longAgo, identity: { start: who.start, program: who.program } }));
    const unreadable = sweep(dir, NOW, (pid) => ended.push(pid), () => ({ unreadable: true }));
    assert.match(unreadable[0].why, /would not say/);
    assert.deepStrictEqual(ended, []);
    // A state file from before identities were kept names no one: left alone.
    fs.writeFileSync(file, JSON.stringify({ pid: other.pid, copy: '/copy', started: longAgo }));
    assert.match(sweep(dir, NOW, (pid) => ended.push(pid))[0].why, /did not keep who/);
    assert.ok(alive(other.pid));
    // Stop, through the real state file of a job, with the same other program.
    const root = home();
    const stateFile = round.stateFile(root, '37');
    fs.mkdirSync(path.dirname(stateFile), { recursive: true });
    fs.writeFileSync(stateFile, JSON.stringify({ pid: other.pid, copy: '/copy', started: longAgo, identity: { start: '2020-01-01T00:00:00.0000000Z', program: who.program } }));
    const s = round.stop(root, '37', { kill: (pid) => ended.push(pid) });
    assert.strictEqual(s.stopped, false);
    assert.match(s.sentence, /belongs to another program/);
    assert.deepStrictEqual(ended, []);
    assert.ok(alive(other.pid));
    // The same call on the true identity ends it.
    fs.writeFileSync(stateFile, JSON.stringify({ pid: other.pid, copy: '/copy', started: longAgo, identity: { start: who.start, program: who.program } }));
    assert.strictEqual(round.stop(root, '37', { kill: (pid) => { ended.push(pid); other.kill(); } }).stopped, true);
    assert.deepStrictEqual(ended, [other.pid]);
  } finally { other.kill(); }
});

test('Stop on a job that already ended does nothing, and a number nothing runs under is said, not killed', () => {
  const round = require('../../scripts/drive/hermes-round.js');
  const root = home();
  const file = round.stateFile(root, '38');
  fs.mkdirSync(path.dirname(file), { recursive: true });
  fs.writeFileSync(file, JSON.stringify({ pid: process.pid, copy: '/c', started: 'x', ended: true, identity: { start: 's', program: 'p' } }));
  const killed = [];
  const s = round.stop(root, '38', { kill: (p) => killed.push(p), who: () => { throw new Error('must not be read'); } });
  assert.deepStrictEqual([s.stopped, killed], [false, []]);
  fs.writeFileSync(file, JSON.stringify({ pid: 999999, copy: '/c', started: 'x', identity: { start: 's', program: 'p' } }));
  const gone = round.stop(root, '38', { kill: (p) => killed.push(p), who: () => ({ gone: true }) });
  assert.deepStrictEqual([gone.stopped, killed], [false, []]);
});

// ---- the round goes on to Claude when Claude can work; a job set aside is not a failed job ----

const HERMES_FIRST = edit((k) => { k['small-change'] = { first: { harness: 'hermes', provider: 'local', model: 'local' }, second: { harness: 'claude', provider: 'anthropic', model: 'sonnet' } }; });

test('when Claude can work, a Hermes job does not use up the round: the tick goes on to Claude and carries what the job said', async () => {
  const root = home();
  const w = world(root, { line: HERMES_FIRST });
  const h = await hermesTurn(root, {}, w.d);
  assert.deepStrictEqual(w.rounds.map((r) => r[0]), [37], 'the job ran');
  assert.strictEqual(h.handled, false, 'Claude can work, so the round is not Hermes\'');
  assert.match(h.said, /Opened the change/);
  const calls = [];
  const run = async (cmd) => { calls.push(cmd); return cmd === 'sh' ? { status: 0, stdout: 'start: 1 goal\n' } : { status: 0, stdout: '' }; };
  const w2 = world(home(), { line: HERMES_FIRST });
  const r = await runTick({ root, plugin: '/plugin', run, hermes: stepFor(root, w2.d) });
  assert.ok(calls.includes('claude'), 'Claude was started for the rest');
  assert.match(r.outcome, /before that: Opened the change/);
});

const USAGE = { usage: { words: LIMIT, resetAt: null, retryAt: NOW + 1800000 } };
const noteMarks = (w, reason) => w.notes.filter((n) => n[1].includes(`left-for-claude ${reason}`)).length;
let copies = 0;
const setAside = () => ({ done: false, started: true, setAside: true, copy: `/copies/hermes-37-${++copies}`, sentence: 'The project\'s own folder changed while Hermes worked.' });

test('a round that ran and did not finish posts one note on the issue: why it stopped, the files it changed, the folder\'s name and never a path or the agent\'s words', async () => {
  const root = home();
  const unfinished = () => ({ done: false, started: true, copy: '/copies/hermes-37-xyz', sentence: 'Hermes did not finish the job.', unfinished: 'steps',
    kept: { reason: 'steps', files: ['packages/garden/src/water.ts'], folder: 'hermes-37-xyz', lastWords: true, final: 'Builder answer: #37 choice 1 by maya' } });
  const w = world(root, { issues: [WATER], round: unfinished });
  await hermesTurn(root, USAGE, w.d);
  assert.strictEqual(noteMarks(w, 'failed'), 1, 'posted once');
  const body = w.notes.find((n) => n[1].includes('left-for-claude failed'))[1];
  assert.match(body, /stopped because it used up its steps/);
  assert.match(body, /`packages\/garden\/src\/water\.ts`/);
  assert.match(body, /in a folder named hermes-37-xyz/);
  assert.ok(!body.includes('/copies/') && !/Builder answer/.test(body), 'no path and none of the agent\'s words');
  await hermesTurn(root, {}, w.d);
  assert.strictEqual(noteMarks(w, 'failed'), 1, 'still said once');
});

test('a round that ran, changed nothing and did not finish posts the plain note', async () => {
  const root = home();
  const w = world(root, { issues: [WATER], round: () => ({ done: false, started: true, copy: '/copies/hermes-37-q', sentence: 'Hermes did not finish the job.', unfinished: 'steps', kept: null }) });
  await hermesTurn(root, USAGE, w.d);
  const body = w.notes.find((n) => n[1].includes('left-for-claude failed'))[1];
  assert.match(body, /tried it and could not finish/);
  assert.ok(!/stopped because/.test(body));
});

test('a job set aside is not a failed job, but a second set-aside leaves it for Claude with its own honest note, once', async () => {
  const root = home();
  const w = world(root, { issues: [WATER], round: setAside });
  const first = await hermesTurn(root, USAGE, w.d);
  assert.strictEqual(first.handled, true);
  assert.deepStrictEqual(w.notes, [], 'one set-aside is no failure and posts nothing');
  assert.deepStrictEqual(w.released.map((r) => r[0]).sort(), [37, 90]);
  const second = await hermesTurn(root, {}, w.d);
  assert.strictEqual(w.rounds.length, 2, 'a first set-aside is tried once more');
  assert.match(second.outcome, /hermes-37-1/, 'the earlier copy is named in what is said');
  const third = await hermesTurn(root, {}, w.d);
  assert.strictEqual(w.rounds.length, 2, 'after the second set-aside the job is left for Claude');
  assert.strictEqual(noteMarks(w, 'set-aside'), 1);
  assert.strictEqual(noteMarks(w, 'failed'), 0, 'never the "could not finish" note');
  assert.match(w.notes[0][1], /could not be sure/);
  await hermesTurn(root, {}, w.d);
  assert.strictEqual(noteMarks(w, 'set-aside'), 1, 'said once');
  // New words are a new job.
  const changed = world(root, { issues: [{ ...WATER, body: WATER.body + '\nAlso the evening hour.' }], round: setAside });
  await hermesTurn(root, {}, changed.d);
  assert.strictEqual(changed.rounds.length, 1);
});

test('a round that never started Hermes is not a failed job, says why, and is capped so a lasting fault is not retried every tick', async () => {
  const root = home();
  const w = world(root, { issues: [WATER], round: () => ({ done: false, sentence: 'The work copy could not be made (a branch of that name exists), so nothing was started.' }) });
  const first = await hermesTurn(root, USAGE, w.d);
  assert.match(first.outcome, /work copy could not be made/);
  assert.deepStrictEqual(w.notes, [], 'no "could not finish" note for a job never started');
  await hermesTurn(root, {}, w.d);
  assert.strictEqual(w.rounds.length, 2);
  const third = await hermesTurn(root, {}, w.d);
  assert.strictEqual(w.rounds.length, 2, 'capped after two');
  assert.strictEqual(noteMarks(w, 'failed'), 0);
  assert.strictEqual(noteMarks(w, 'not-started'), 1);
  assert.match(w.notes[0][1], /could not be started/);
  assert.match(third.outcome, /Claude/);
});

test('the set-aside sentence says only what is known: the folder changed while Hermes worked', async () => {
  const round = require('../../scripts/drive/hermes-round.js');
  const root = fs.mkdtempSync(path.join(scratch, 'sns-setaside-'));
  const project = path.join(root, 'garden');
  fs.mkdirSync(project);
  const git = (...a) => require('child_process').spawnSync('git', ['-c', 'user.email=maya@example.com', '-c', 'user.name=Maya', '-C', project, ...a], { encoding: 'utf8' });
  git('init', '-q'); git('commit', '-q', '--allow-empty', '-m', 'Plant the beds');
  const agent = path.join(root, 'agent.js');
  fs.writeFileSync(agent, `require('fs').writeFileSync(${JSON.stringify(path.join(project, 'bed-notes.txt'))}, 'herbs');`);
  const r = await round.runRound(project, 37, {
    kind: 'small-change', choice: { harness: 'hermes', provider: 'nebius', model: 'glm-5.3' }, choiceLine: () => LINE, readIssue: () => WATER, install: () => {}, ...HOSTED, ciRunsTests: () => true, readRun: () => ({ started: true, outcome: 'finished', network_refused: [] }),
    makeCopy: () => { fs.mkdirSync(path.join(root, 'copy'), { recursive: true }); return path.join(root, 'copy'); }, hermes: { command: process.execPath, prefix: [agent], env: {} }, who: () => ({ gone: true }), budget: 30,
  });
  assert.strictEqual(r.setAside, true);
  assert.strictEqual(r.started, true);
  assert.match(r.sentence, /project's own folder changed while Hermes worked/);
  assert.doesNotMatch(r.sentence, /Hermes changed something/, 'it is not known that Hermes did it');
});

// ---- a turn through the real round: the fence proof, the mark, the hold; stand-ins for the agent, the proof's Python and GitHub ----

function realRoundWorld(root, over = {}) {
  const round = require('../../scripts/drive/hermes-round.js');
  const project = path.join(root, 'garden');
  fs.mkdirSync(project, { recursive: true });
  const git = (...a) => require('child_process').spawnSync('git', ['-c', 'user.email=maya@example.com', '-c', 'user.name=Maya', '-C', project, ...a], { encoding: 'utf8' });
  git('init', '-q'); git('commit', '-q', '--allow-empty', '-m', 'Plant the beds');
  const copy = path.join(root, 'copy');
  const agent = path.join(root, 'agent.js');
  const seen = path.join(root, 'seen.json');
  fs.writeFileSync(agent, `require('fs').writeFileSync(${JSON.stringify(seen)}, JSON.stringify({ mark: process.env.SIPNSHIP_NO_RUN_HERE, copy: process.env.SIPNSHIP_FENCE_COPY, names: process.env.SIPNSHIP_FENCE_NAMES, signin: process.env.SIPNSHIP_NO_SIGN_IN }));`);
  const proofs = []; const opened = [];
  const w = world(project, { issues: [WATER], d: {
    runRound: (r, n, o) => round.runRound(r, n, { kind: 'small-change', ...o, choiceLine: () => LINE, readIssue: () => WATER, install: () => {}, ...HOSTED, ciRunsTests: () => true,
      readRun: (file) => { const job = JSON.parse(fs.readFileSync(path.join(path.dirname(file), 'job.json'), 'utf8')); proofs.push([job.copy, job.names]); return over.proof ? { started: false, why: over.proof.why } : { started: true, outcome: 'finished', network_refused: [] }; },
      makeCopy: () => { fs.mkdirSync(copy, { recursive: true }); return copy; }, hermes: { command: process.execPath, prefix: [agent], env: {} }, who: () => ({ gone: true }), budget: 30,
      open: (rt, c, a) => { opened.push(a); return { opened: true, sentence: 'Opened the change for the herb bed, held until you release it.', pull: 4700 }; } }),
  } });
  return { w, project, proofs, opened, seen, tries: () => JSON.parse(fs.readFileSync(path.join(project, '.scratch', 'drive', 'hermes-tries.json'), 'utf8')) };
}

test('a turn goes through the fence proof, the mark and the opening, and is done', async () => {
  const root = home();
  const t = realRoundWorld(root);
  const h = await hermesTurn(t.project, { usage: { words: LIMIT, resetAt: NOW + 5 * 3600000, retryAt: NOW + 3600000 } }, t.w.d);
  assert.strictEqual(h.handled, true);
  assert.match(h.outcome, /Opened the change for the herb bed/);
  assert.strictEqual(t.proofs.length, 1, 'the fence was proved before the agent started');
  assert.deepStrictEqual(t.proofs[0][1], ['packages/garden/src/water.ts', 'packages/garden/test/water.test.ts'], 'the files the issue names reach the proof');
  const seen = JSON.parse(fs.readFileSync(t.seen, 'utf8'));
  assert.strictEqual(seen.mark, '1', 'the agent runs with the mark that keeps what it wrote from running here');
  assert.strictEqual(seen.copy, path.join(root, 'copy'));
  assert.strictEqual(seen.signin, '1');
  assert.strictEqual(t.opened.length, 1);
  assert.match(t.opened[0].body, /Maya/, 'the issue text reaches the opener, which opens the change held');
  assert.ok(!fs.existsSync(path.join(t.project, '.scratch', 'drive', 'hermes-tries.json')) || !t.tries()[37], 'a finished job leaves no try behind');
});

test('a fence proof that is refused starts nothing, is counted as not started, and says the true reason', async () => {
  const root = home();
  const t = realRoundWorld(root, { proof: { ok: false, why: 'the language servers are not shown to be off' } });
  const h = await hermesTurn(t.project, { usage: { words: LIMIT, resetAt: NOW + 5 * 3600000, retryAt: NOW + 3600000 } }, t.w.d);
  assert.strictEqual(h.handled, true);
  assert.match(h.outcome, /language servers are not shown to be off/, 'the reason is the proof\'s own');
  assert.match(h.outcome, /left for Claude/);
  assert.strictEqual(t.opened.length, 0);
  const tries = t.tries()[37];
  assert.strictEqual(tries.notStarted, 1, 'counted as never started');
  assert.strictEqual(tries.setAside, 0);
  assert.strictEqual(tries.failed, false);
});

// ---- a turn that ends in a held change: the real open-change.js; only gh, the push (a bare folder) and pr-open.sh are stand-ins ----

test('a turn ends in a change that is held for the builder, with the hold read back and the tests never started', async () => {
  const root = home();
  const fake = require('../../tests/hermes-fake-project.js')(path.join(root, 'held'));
  const { put, git, project } = fake;
  const { openChange } = require('../../scripts/checks/open-change.js');
  const round = require('../../scripts/drive/hermes-round.js');
  const garden = project('project', true);
  put(garden, 'scripts/issue-open.sh', '#!/bin/sh\necho "https://github.com/maya/roof/issues/41"\n');
  put(garden, 'scripts/pr-open.sh', '#!/bin/sh\necho "labels=$PR_LABELS" >> "$(dirname "$0")/../calls.log"\necho "Opened pull request #42: https://github.com/maya/roof/pull/42"\n');
  git(garden, 'add', '-A'); git(garden, 'commit', '-q', '-m', 'stand-ins');
  const remote = path.join(root, 'github.git');
  require('child_process').spawnSync('git', ['init', '-q', '--bare', remote]);
  git(garden, 'remote', 'add', 'origin', remote); git(garden, 'push', '-q', 'origin', 'main'); git(garden, 'fetch', '-q', 'origin');
  const copy = path.join(root, 'held-copy');
  const agent = path.join(root, 'agent2.js');
  fs.writeFileSync(agent, `const fs = require('fs'), p = require('path'); const c = process.env.SIPNSHIP_FENCE_COPY;
for (const [f, t] of [['packages/garden/src/water.ts', 'export const water = () => 2;\\n'], ['packages/garden/test/water.test.ts', 'it waters twice needs packages/garden/src/water.ts has twice\\n']]) { fs.mkdirSync(p.dirname(p.join(c, f)), { recursive: true }); fs.writeFileSync(p.join(c, f), t); }`);
  const ghCalls = [];
  const labels = 'ci:full,queue:hold';
  const gh = (args) => { ghCalls.push(args.join(' ')); return { status: 0, stdout: args.includes('--jq') ? labels : '{}' }; };
  const w = world(garden, { issues: [WATER], d: {
    runRound: (r, n, o) => round.runRound(garden, n, { kind: 'small-change', ...o, choiceLine: () => LINE, readIssue: () => WATER, install: () => {}, ...HOSTED, ciRunsTests: () => true,
      readRun: () => ({ started: true, outcome: 'finished', network_refused: [] }), who: () => ({ gone: true }), budget: 30, hermes: { command: process.execPath, prefix: [agent], env: {} },
      makeCopy: () => { git(garden, 'worktree', 'add', '-q', '--no-track', '-b', 'hermes-held', copy, 'origin/main'); return copy; },
      open: (rt, c, a) => openChange(garden, c, { agent: 'hermes', ask: `${a.title}\n${a.body || ''}`, issue: { number: a.issue, title: a.title }, gh }) }),
  } });
  // The real opener commits: it must not depend on a git identity saved on this computer (a build machine may have none).
  const who = { GIT_AUTHOR_NAME: 'Maya', GIT_AUTHOR_EMAIL: 'maya@example.com', GIT_COMMITTER_NAME: 'Maya', GIT_COMMITTER_EMAIL: 'maya@example.com' };
  const was = Object.fromEntries(Object.keys(who).map((k) => [k, process.env[k]]));
  Object.assign(process.env, who);
  let h;
  try { h = await hermesTurn(garden, { usage: { words: LIMIT, resetAt: NOW + 5 * 3600000, retryAt: NOW + 3600000 } }, w.d); } finally { for (const k of Object.keys(who)) { if (was[k] === undefined) delete process.env[k]; else process.env[k] = was[k]; } }
  assert.strictEqual(h.handled, true);
  assert.match(h.outcome, /holding it/, 'the outcome says the change is held for the builder');
  assert.match(h.outcome, /lands only when you release it/);
  const calls = fs.readFileSync(path.join(garden, 'calls.log'), 'utf8');
  assert.match(calls, /labels=.*queue:hold/, 'the change was opened with the hold');
  assert.ok(ghCalls.some((c) => c.includes('--jq') && c.includes('labels')), 'the hold was read back from GitHub');
  assert.ok(!fs.existsSync(path.join(copy, 'token-seen.txt')) && !fs.existsSync(path.join(garden, 'token-seen.txt')), 'the test runner was never started');
});

// ---- the real work-copy.sh and claim.sh, on a throwaway project, with no network and only gh faked ----

function throwaway() {
  const parent = fs.mkdtempSync(path.join(scratch, 'sns-garden-'));
  const project = path.join(parent, 'garden');
  fs.mkdirSync(project);
  const git = (...a) => require('child_process').spawnSync('git', ['-c', 'user.email=maya@example.com', '-c', 'user.name=Maya', '-C', project, ...a], { encoding: 'utf8' });
  git('init', '-q'); git('commit', '-q', '--allow-empty', '-m', 'Plant the beds');
  return { parent, project };
}

test('two tries on one issue each get a work copy through the real work-copy.sh, and the first copy stays', () => {
  const round = require('../../scripts/drive/hermes-round.js');
  const { project } = throwaway();
  const one = round.realCopy(project, 37);
  const two = round.realCopy(project, 37);
  assert.notStrictEqual(one, two);
  assert.ok(fs.existsSync(one) && fs.existsSync(two), 'both copies are there, nothing was deleted');
  assert.match(path.basename(one), /^hermes-37-/);
});

test('the real claim and release, through claim.sh with only gh faked: claim, taken by another, release', () => {
  const { real } = require('../../scripts/drive/hermes-turn.js');
  const { project } = throwaway();
  const fake = home();
  fs.mkdirSync(path.join(fake, 'bin'));
  fs.copyFileSync(path.join(fixtures, 'fake-gh-claims.sh'), path.join(fake, 'bin', 'gh'));
  fs.chmodSync(path.join(fake, 'bin', 'gh'), 0o755);
  for (const f of ['comments', 'pulls', 'pr-branches', 'runs']) fs.writeFileSync(path.join(fake, f), '');
  const saved = { FAKE: process.env.FAKE, PATH: process.env.PATH };
  process.env.FAKE = fake;
  process.env.PATH = `${path.join(fake, 'bin')}${path.delimiter}${process.env.PATH}`;
  try {
    const mine = real.claim(project, 217);
    assert.ok(mine, 'a free issue is claimed');
    assert.strictEqual(real.claim(project, 217), null, 'taken by another while the claim stands');
    real.release(project, 217, mine, 'done');
    const again = real.claim(project, 217);
    assert.ok(again, 'released, a later round may claim it again');
    assert.match(fs.readFileSync(path.join(fake, 'comments'), 'utf8'), /Claim/);
  } finally { process.env.PATH = saved.PATH; if (saved.FAKE === undefined) delete process.env.FAKE; else process.env.FAKE = saved.FAKE; }
});

// ---- a local choice with the machine's own Ollama silent: the round's real resolveModel, keyNames and readKey, nothing skipped ----

function localLine(hermesFirst) {
  const l = JSON.parse(LINE);
  const k = l.kinds['small-change'];
  const mine = { harness: 'hermes', provider: 'local', model: 'local' };   // this computer's own model
  if (hermesFirst) { k.second = k.first; k.first = mine; } else k.second = mine;
  return JSON.stringify(l);
}

async function silentOllama(root, usage, hermesFirst = false) {
  const round = require('../../scripts/drive/hermes-round.js');
  const project = path.join(root, 'garden');
  fs.mkdirSync(project, { recursive: true });
  const git = (...a) => require('child_process').spawnSync('git', ['-c', 'user.email=maya@example.com', '-c', 'user.name=Maya', '-C', project, ...a], { encoding: 'utf8' });
  git('init', '-q'); git('commit', '-q', '--allow-empty', '-m', 'Plant the beds');
  const started = path.join(root, 'started.txt');
  const agent = path.join(root, 'agent.js');
  fs.writeFileSync(agent, `require('fs').writeFileSync(${JSON.stringify(started)}, 'started');`);
  const calls = [];
  const line = localLine(hermesFirst);
  const w = world(project, { issues: [WATER], line, d: {
    readLine: () => line,
    runRound: (r, n, o) => round.runRound(r, n, { kind: 'small-change', ...o, choiceLine: () => line, readIssue: () => WATER, ciRunsTests: () => true,
      install: () => { calls.push('install'); }, makeCopy: () => { calls.push('copy'); return root; }, readRun: () => { calls.push('proof'); return { started: true, outcome: 'finished', network_refused: [] }; },
      hermes: { command: process.execPath, prefix: [agent], env: {} }, who: () => ({ gone: true }), budget: 30,
      open: () => { calls.push('open'); return { opened: true, sentence: 'x' }; } }),
  } });
  const saved = process.env.SIPNSHIP_OLLAMA;
  process.env.SIPNSHIP_OLLAMA = 'http://127.0.0.1:9';   // this computer's own address, with nothing listening
  try { var h = await hermesTurn(project, usage ? { usage } : {}, w.d); } finally { if (saved === undefined) delete process.env.SIPNSHIP_OLLAMA; else process.env.SIPNSHIP_OLLAMA = saved; }
  const triesFile = path.join(project, '.scratch', 'drive', 'hermes-tries.json');
  return { h, calls, started, tries: fs.existsSync(triesFile) ? JSON.parse(fs.readFileSync(triesFile, 'utf8')) : {} };
}

test('a local choice with Ollama silent starts no Hermes, uses nothing hosted, and Claude gets the job with the true reason', async () => {
  // Claude out of usage: the round is nobody else's, so the outcome says why.
  const out = await silentOllama(home(), { words: LIMIT, resetAt: NOW + 5 * 3600000, retryAt: NOW + 3600000 });
  assert.strictEqual(out.h.handled, true);
  assert.match(out.h.outcome, /local model could not be told/);
  assert.match(out.h.outcome, /No hosted model is used instead/);
  assert.match(out.h.outcome, /left for Claude/);
  assert.ok(!fs.existsSync(out.started), 'no Hermes was started');
  assert.deepStrictEqual(out.calls, [], 'no install, no work copy, no proof, nothing opened');
  assert.deepStrictEqual(out.tries[37] || { notStarted: 0, failed: false }, out.tries[37] || { notStarted: 0, failed: false });
  assert.ok(!out.tries[37] || (out.tries[37].notStarted === 0 && out.tries[37].failed === false && out.tries[37].setAside === 0), 'not counted against the job');
  // Claude able to work: the tick goes on to Claude, with the reason beside it.
  const ok = await silentOllama(home(), null, true);   // Hermes is named first, so the tick goes to it before Claude
  assert.strictEqual(ok.h.handled, false, 'Claude takes the job');
  assert.match(ok.h.said, /local model could not be told/);
  assert.ok(!fs.existsSync(ok.started));
  assert.ok(!ok.tries[37] || (ok.tries[37].notStarted === 0 && ok.tries[37].failed === false), 'not counted against the job');
});

test('a Hermes round that could not name its model, ten times over, is never kept from the issue', async () => {
  const root = home();
  let last;
  for (let i = 0; i < 3; i += 1) last = await silentOllama(path.join(root, `try${i}`), { words: LIMIT, resetAt: NOW + 5 * 3600000, retryAt: NOW + 3600000 });
  assert.match(last.h.outcome, /local model could not be told/, 'still tried and still said, not left for the cap');
});

// "Send to" on one issue (spec 037): the label on the issue says who takes it.
const toHermes = (i) => ({ ...i, labels: [...i.labels, 'send:hermes'] });
const toClaude = (i) => ({ ...i, labels: [...i.labels, 'send:claude'] });

test('an issue sent to Hermes goes to Hermes while Claude can work, in a project that saved no Hermes', async () => {
  for (const line of ['', CLAUDE_ONLY]) {
    const other = issue(38, 'Label the pots', 'Touches: packages/garden/src/label.ts\n\nName each pot.');
    const w = world(home(), { line, issues: [other, toHermes(WATER)] });
    const h = await hermesTurn(home(), {}, w.d);
    assert.strictEqual(h.handled, false, 'Claude still gets the rest of the round');
    assert.deepStrictEqual(w.rounds, [[37, { harness: 'hermes', provider: 'local', model: 'local' }]], 'only the sent issue');
    assert.deepStrictEqual(w.notes, []);
  }
});

test('an issue sent to Hermes is Claude\'s after all while this computer is too busy for the local model', async () => {
  const w = world(home(), { line: CLAUDE_ONLY, issues: [toHermes(WATER)], machine: 'busy' });
  const h = await hermesTurn(home(), {}, w.d);
  assert.strictEqual(h.handled, false);
  assert.deepStrictEqual(w.rounds, []);
});

test('an issue sent to Claude is not given to Hermes, until Claude is out of usage', async () => {
  const hermesFirst = edit((k) => { k['small-change'] = { first: k['small-change'].second, second: k['small-change'].first }; });
  const stays = world(home(), { line: hermesFirst, issues: [toClaude(WATER)] });
  await hermesTurn(home(), {}, stays.d);
  assert.deepStrictEqual(stays.rounds, []);
  const takes = world(home(), { line: hermesFirst, issues: [toClaude(WATER)] });
  await hermesTurn(home(), { usage: { words: LIMIT, resetAt: null, retryAt: NOW + 3600000 } }, takes.d);
  assert.deepStrictEqual(takes.rounds.map((r) => r[0]), [37], 'the second choice takes over');
});

test('a job held for room is noted by its title for Settings, and the note goes once nothing waits', async () => {
  const root = home();
  const line = edit((k) => { k['small-change'].first = { harness: 'hermes', provider: 'local', model: 'local' }; });
  const note = path.join(root, '.scratch', 'drive', 'local-waiting.json');
  const why = 'Waiting for room: a local helper is already working.';
  await hermesTurn(root, {}, world(root, { line, local: { busy: why, waitedMs: 0 } }).d);
  assert.deepStrictEqual(JSON.parse(fs.readFileSync(note, 'utf8')), { title: WATER.title, why, at: NOW });
  await hermesTurn(root, {}, world(root, { line, local: { busy: '', waitedMs: 0 }, d: { claim: () => null } }).d);
  assert.ok(!fs.existsSync(note));
});

test('"Use the second choice now" ends the wait for one look, and the next job waits its five minutes again', async () => {
  const { real } = require('../../scripts/drive/hermes-turn.js');
  const local = require('../local-models');
  const root = home();
  const line = edit((k) => { k['small-change'].first = { harness: 'hermes', provider: 'local', model: 'local' }; });
  const read = local.read;
  local.read = async () => ({ cores: 8, freeSystemGb: 1, models: [] });
  try {
    assert.strictEqual((await real.local(root, NOW, line)).waitedMs, 0);
    fs.writeFileSync(path.join(root, '.scratch', 'drive', 'local-waiting.json'), JSON.stringify({ title: WATER.title, why: 'This computer is busy.', at: NOW }));
    assert.strictEqual(local.askSecond(root, NOW), true);
    assert.strictEqual((await real.local(root, NOW + 1000, line)).waitedMs, 5 * 60 * 1000);
    assert.strictEqual((await real.local(root, NOW + 2000, line)).waitedMs, 2000);
  } finally { local.read = read; }
});
