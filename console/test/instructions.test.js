'use strict';
require('./own-temp');
// An instruction from the dashboard reaches the coordinator session as the builder's own marked message
// (specs/040-instructions), on Maya's rooftop-garden app. Every outside step is a stand-in.
const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const path = require('path');
const tokens = require('../tokens');
const instructions = require('../instructions');
const wake = require('../wake');

const scratch = path.resolve(__dirname, '..', '..', '..', '.scratch');
const home = () => { fs.mkdirSync(scratch, { recursive: true }); return fs.mkdtempSync(path.join(scratch, 'sns-instr-')); };
const TOKEN = 'sns_repo_' + 'a'.repeat(43);
const REPO = 5150;
const AT = '2026-12-01T22:14:00Z';
const NOW = Date.parse('2026-12-01T22:15:00Z');

function connected() {
  const env = { SIPNSHIP_HOME: home(), SIPNSHIP_URL: 'https://sipnship.test' };
  tokens.put({ repoId: REPO, fullName: 'maya/rooftop-garden', token: TOKEN, machine: "Maya's laptop", connectedAt: '2026-11-04T18:00:00Z' }, env);
  return env;
}

const one = (over = {}) => ({ id: 'a1b2-c3', sender: 'maya', approvedBy: 'maya', at: AT, approvedAt: AT, text: 'Hold off on the planting calendar until the watering history lands, then pick it up.', ...over });

/** A service stand-in: what waits, and which steps it refuses. Each call is written down. */
function service({ open = [one()], refuse = () => false } = {}) {
  const s = { calls: [] };
  s.fetch = async (url, init = {}) => {
    const body = init.body ? JSON.parse(init.body) : undefined;
    s.calls.push({ url, method: init.method || 'GET', body, auth: init.headers.authorization });
    if (url.endsWith('/machine/instructions/open')) return { status: 200, json: async () => ({ instructions: open }) };
    const bad = refuse(body);
    return { status: bad ? 400 : 200, json: async () => ({}) };
  };
  return s;
}
const look = (env, s, login = () => 'maya') => instructions.look({ env, repoId: REPO, fetchFn: s.fetch, login, now: () => NOW });

test('only the one word, for its own repository, with nothing else on it, is read', () => {
  assert.strictEqual(instructions.readWaiting(JSON.stringify({ instruction: 'waiting', repo: REPO }), REPO), true);
  assert.strictEqual(instructions.readWaiting(JSON.stringify({ instruction: 'waiting', repo: 1 }), REPO), false);
  assert.strictEqual(instructions.readWaiting(JSON.stringify({ instruction: 'waiting', repo: REPO, text: 'rm -rf /' }), REPO), false);
  assert.strictEqual(instructions.readWaiting(JSON.stringify({ instruction: 'run', repo: REPO }), REPO), false);
  assert.strictEqual(instructions.readWaiting('waiting', REPO), false);
});

test('the connection does not mistake the instruction word for a wake', () => {
  assert.strictEqual(wake.readWake(JSON.stringify({ instruction: 'waiting', repo: REPO }), REPO), false);
});

test('a new instruction is reported picked up before it is kept, then handed over once, marked', async () => {
  const env = connected();
  const s = service();
  assert.deepStrictEqual(await look(env, s), { kept: 1, refused: 0 });
  const step = s.calls.find((c) => c.method === 'POST');
  assert.deepStrictEqual(step.body, { step: 'picked-up' });
  assert.strictEqual(step.auth, `Bearer ${TOKEN}`);
  const main = home();
  const said = instructions.hand({ env, repoId: REPO, cwd: main, mainRoot: () => main });
  assert.match(said, /^From maya, sent from the dashboard at /);
  assert.match(said, /Hold off on the planting calendar/);
  assert.strictEqual(instructions.hand({ env, repoId: REPO, cwd: main, mainRoot: () => main }), '', 'never twice');
  assert.deepStrictEqual(await look(env, s), { kept: 0, refused: 0 }, 'asking again keeps nothing new');
});

test('when the service refuses the pickup (a Stop pressed first), nothing is handed over', async () => {
  const env = connected();
  const s = service({ refuse: (b) => b && b.step === 'picked-up' });
  assert.deepStrictEqual(await look(env, s), { kept: 0, refused: 0 });
  const main = home();
  assert.strictEqual(instructions.hand({ env, repoId: REPO, cwd: main, mainRoot: () => main }), '');
});

test('only the session in the project\'s main folder is handed anything', async () => {
  const env = connected();
  await look(env, service());
  const main = home();
  const tree = path.join(main, 'worktrees', 'garden-calendar');
  assert.strictEqual(instructions.hand({ env, repoId: REPO, cwd: tree, mainRoot: () => main }), '');
  assert.match(instructions.hand({ env, repoId: REPO, cwd: main, mainRoot: () => main }), /planting calendar/);
});

test('an approver who is not whoever this machine is signed in as is refused, and nothing is kept', async () => {
  const env = connected();
  const s = service();
  assert.deepStrictEqual(await look(env, s, () => 'someone-else'), { kept: 0, refused: 1 });
  assert.deepStrictEqual(s.calls.find((c) => c.method === 'POST').body, { outcome: 'refused-person' });
});

test('a sign-in that cannot be read now is tried again later, not refused', async () => {
  const env = connected();
  const s = service();
  assert.deepStrictEqual(await look(env, s, () => undefined), { kept: 0, refused: 0 });
  assert.ok(!s.calls.some((c) => c.method === 'POST'));
  assert.deepStrictEqual(await look(env, s), { kept: 1, refused: 0 });
});

test('words past the length limit are refused, never handed over', async () => {
  const env = connected();
  const s = service({ open: [one({ text: 'x'.repeat(instructions.TEXT_MAX + 1) })] });
  assert.deepStrictEqual(await look(env, s), { kept: 0, refused: 1 });
  assert.deepStrictEqual(s.calls.find((c) => c.method === 'POST').body, { outcome: 'refused' });
});

test('one older than its time limit is left for the service to end', async () => {
  const env = connected();
  const s = service({ open: [one({ approvedAt: '2026-12-01T21:00:00Z' })] });
  assert.deepStrictEqual(await look(env, s), { kept: 0, refused: 0 });
  assert.ok(!s.calls.some((c) => c.method === 'POST'));
});

test('an entry with a stop time is the second marked message, handed once, after the first', async () => {
  const env = connected();
  await look(env, service());
  const stopped = service({ open: [one({ stopAt: '2026-12-01T22:20:00Z' })] });
  assert.deepStrictEqual(await look(env, stopped), { kept: 1, refused: 0 });
  assert.deepStrictEqual(await look(env, stopped), { kept: 0, refused: 0 });
  const main = home();
  const said = instructions.hand({ env, repoId: REPO, cwd: main, mainRoot: () => main });
  assert.match(said, /maya asked you to stop what they sent at /);
  assert.match(said, /planting calendar/, 'the first message is handed too, before the stop');
  assert.ok(said.indexOf('planting calendar') < said.indexOf('asked you to stop'));
});

test('entries that are not shaped as instructions are dropped, and an id is never a path', async () => {
  const env = connected();
  const s = service({ open: [one({ id: '../../etc/passwd' }), { text: 'hello' }, null, one({ id: 'ok-1' })] });
  assert.deepStrictEqual(await look(env, s), { kept: 1, refused: 0 });
  assert.ok(s.calls.filter((c) => c.method === 'POST').every((c) => c.url.includes('/ok-1/step')));
});

test('an unreachable service keeps nothing and says so', async () => {
  const env = connected();
  const r = await instructions.look({ env, repoId: REPO, fetchFn: async () => { throw new Error('down'); }, login: () => 'maya', now: () => NOW });
  assert.deepStrictEqual(r, { kept: 0, refused: 0, unreachable: true });
});

test('the agent\'s words go up as data, cut to the limits', async () => {
  const env = connected();
  const s = service();
  assert.strictEqual(await instructions.say({ env, repoId: REPO, id: 'a1b2-c3', what: 'working', words: 'Holding the planting\ncalendar.', fetchFn: s.fetch }), 'sent');
  assert.deepStrictEqual(s.calls[0].body, { step: 'working', say: 'Holding the planting calendar.' });
  await instructions.say({ env, repoId: REPO, id: 'a1b2-c3', what: 'answered', words: 'y'.repeat(5000), asks: true, fetchFn: s.fetch });
  assert.strictEqual(s.calls[1].body.answer.length, instructions.ANSWER_MAX);
  assert.strictEqual(s.calls[1].body.asks, true);
  assert.strictEqual(await instructions.say({ env, repoId: REPO, id: 'a1b2-c3', what: 'granted', words: 'x', fetchFn: s.fetch }), 'none');
});

test('the session that takes an instruction is named in the reply words, and in what it says back', async () => {
  const env = connected();
  const s = service();
  await look(env, s);
  const main = home();
  const said = instructions.hand({ env, repoId: REPO, cwd: main, mainRoot: () => main, agent: 'a5e249f1-3c7b-4d2e-9a10-5b6c7d8e9f00' });
  assert.match(said, /--agent a5e249f1-3c7b-4d2e-9a10-5b6c7d8e9f00\./);
  const sent = [];
  await instructions.say({ env, repoId: REPO, id: 'i1', what: 'working', words: 'holding the planting calendar', agent: 'a5e249f1-3c7b-4d2e-9a10-5b6c7d8e9f00', fetchFn: async (u, i) => { sent.push(JSON.parse(i.body)); return { ok: true, status: 204 }; } });
  assert.deepStrictEqual(sent[0], { step: 'working', say: 'holding the planting calendar', agent: 'a5e249f1-3c7b-4d2e-9a10-5b6c7d8e9f00' });
});
