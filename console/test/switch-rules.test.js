'use strict';
// The switch rules on this computer (spec 044-model-providers, rules 1 and 4), on Maya's rooftop-garden app: the usage is
// read from the look's own run, only when a rule asks for it, and a small change goes to the other helper past the line.
require('./own-temp');
const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { stepFor } = require('../../scripts/drive/hermes-turn.js');
const { runTick, exec } = require('../wake-tick.js');
const { readRun, runLine, keptReading, switchWhy, readsUsage, HOUR } = require('../usage-words.js');

const NOW = Date.parse('2026-12-08T20:00:00Z');
const RESET = NOW + 3 * 24 * HOUR;
const event = (info) => JSON.stringify({ type: 'rate_limit_event', rate_limit_info: info });
const weekly = event({ rateLimitType: 'seven_day', utilization: 0.8, resetsAt: RESET / 1000, isUsingOverage: false });
const result = JSON.stringify({ type: 'result', is_error: false, result: 'Watering dates are fixed.' });
const printed = ['{"type":"system"}', weekly, '{"type":"assistant","message":{}}', result, ''].join('\n');
const home = () => fs.mkdtempSync(path.join(os.tmpdir(), 'sns-switch-'));
const keep = (root, name, value) => { fs.mkdirSync(path.join(root, '.scratch', 'drive'), { recursive: true }); fs.writeFileSync(path.join(root, '.scratch', 'drive', name), JSON.stringify(value)); };

test('a printed run reads back as its words and its usage', () => {
  const run = readRun(`a warning on the error stream\n${printed}`, NOW);
  assert.strictEqual(run.text, 'a warning on the error stream\nWatering dates are fixed.');
  assert.deepStrictEqual([run.weekly.fraction, run.weekly.resetAt, run.credits.on], [0.8, RESET, false]);
  assert.strictEqual(readRun('plain words', NOW).text, 'plain words');
  assert.deepStrictEqual(printed.split('\n').filter(Boolean).filter(runLine), [weekly, result]);
});

test('a long run keeps its usage and result behind everything said on the way', async () => {
  const talk = `for (let i = 0; i < 3000; i++) console.log(JSON.stringify({ type: 'assistant', text: 'x'.repeat(1000) })); console.log(${JSON.stringify(weekly)}); process.stdout.write(${JSON.stringify(result)});`;
  const r = await exec(process.execPath, ['-e', talk], { keep: runLine });
  assert.deepStrictEqual(r.stdout.split('\n').filter(Boolean), [weekly, result]);
});

test('a reading stays until its own reset, an hour when it gave none, and a later run without one leaves it', () => {
  const kept = keptReading(null, readRun(printed, NOW), NOW);
  const after = keptReading(kept, readRun(result, NOW), NOW + HOUR);
  assert.strictEqual(switchWhy({ usageLine: 75 }, after, NOW + 2 * HOUR), "Claude's weekly usage is past 75%");
  assert.strictEqual(switchWhy({ usageLine: 75 }, after, RESET + 1), '');
  const credits = keptReading(null, readRun(event({ isUsingOverage: true }), NOW), NOW);
  assert.strictEqual(switchWhy({ usedUp: 'next' }, credits, NOW + HOUR - 1), 'Your Claude plan is used up');
  assert.strictEqual(switchWhy({ usedUp: 'next' }, credits, NOW + HOUR), '');
  assert.strictEqual(keptReading(credits, readRun(event({ isUsingOverage: false }), NOW), NOW).credits, undefined);
  assert.deepStrictEqual([{}, undefined, { usageLine: 75 }, { usedUp: 'next' }].map(readsUsage), [false, false, true, true]);
});

test('a look asks for the usage only when a rule needs it, and keeps what it read', async () => {
  for (const [rules, asked] of [[{}, false], [{ usageLine: 75 }, true]]) {
    const root = home();
    keep(root, 'switch-rules.json', rules);
    const calls = [];
    const run = async (cmd, args, o) => {
      if (cmd !== 'claude') return { status: 0, stdout: 'start: a look was asked for\n' };
      calls.push([args.includes('stream-json'), Boolean(o.keep)]);
      return { status: 0, stdout: asked ? printed : 'Watering dates are fixed.' };
    };
    const hermes = { ...stepFor(root), before: async () => ({ before: '' }), after: async (r) => { calls.push(r.stdout); return null; } };
    await runTick({ root, plugin: path.resolve(__dirname, '..', '..'), run, env: {}, platform: 'linux', look: true, hermes });
    assert.deepStrictEqual(calls, [[asked, asked], 'Watering dates are fixed.']);
    assert.strictEqual(fs.existsSync(path.join(root, '.scratch', 'drive', 'claude-weekly.json')), asked);
  }
});

const claude = (model) => ({ harness: 'claude', provider: 'anthropic', model });
const nebius = { harness: 'hermes', provider: 'nebius', model: 'glm-5.3' };
const pair = (first, second) => ({ first, second });
const LINE = JSON.stringify({ v: 1, kinds: {
  coordinate: pair(claude('haiku'), claude('sonnet')), 'small-change': pair(claude('haiku'), nebius), 'large-change': pair(claude('opus'), claude('sonnet')),
  review: pair(claude('sonnet'), claude('opus')), summarise: pair(claude('haiku'), claude('sonnet')),
} });
const WATER = { number: 37, title: 'Water the herb bed on a schedule', body: 'Touches: packages/garden/src/water.ts packages/garden/test/water.test.ts\n\nIt should follow the schedule Maya sets.', labels: ['state:ready'], open: true, pull: false };

function world(issue) {
  const rounds = [];
  const d = {
    readLine: () => LINE, now: () => NOW, local: async () => undefined, machine: () => 'free', approved: () => [issue.number],
    sent: () => [], readIssue: () => issue, comments: () => [], postNote: () => {}, lane: () => 90, claim: () => 'tok', release: () => {},
    runRound: async (r, n, o) => { rounds.push(o.choice.provider); return { done: true, started: true, cost: 0.1, sentence: 'Opened the change for the herb bed.' }; },
    stop: () => {}, sweep: () => [], keepCopy: () => false, allowed: () => ({ nebius: { monthlyLimit: 20 } }), paidSync: () => true,
  };
  return { d, rounds };
}

test('past the line a small change goes to the other helper, and an issue sent to Claude stays', async () => {
  for (const [sent, expected] of [[[], ['nebius']], [['send:claude'], []]]) {
    const root = home();
    keep(root, 'switch-rules.json', { usageLine: 75 });
    keep(root, 'claude-weekly.json', { weekly: { fraction: 0.8, resetAt: RESET, at: NOW } });
    const w = world({ ...WATER, labels: [...WATER.labels, ...sent] });
    const h = await stepFor(root, w.d).turn({});
    assert.strictEqual(h.handled, false, 'Claude still has its round');
    assert.deepStrictEqual(w.rounds, expected);
  }
});

test('a provider that says its limit is reached is left alone for an hour at most, and the job goes to the next helper', async () => {
  const nebiusFirst = JSON.stringify({ ...JSON.parse(LINE), kinds: { ...JSON.parse(LINE).kinds, 'small-change': pair(nebius, claude('haiku')) } });
  for (const [resetsAt, held] of [[null, HOUR], [NOW + 60000, 60000], [NOW + 5 * HOUR, HOUR]]) {
    const root = home();
    const w = world(WATER);
    let clock = NOW;
    const notes = [];
    const d = { ...w.d, readLine: () => nebiusFirst, now: () => clock, postNote: (r, n, body) => notes.push(body),
      runRound: async (r, n, o) => { w.rounds.push(o.choice.provider); return { done: false, started: true, cost: 0, sentence: 'Hermes did not finish the job: the provider says its limit is reached.', limit: { resetsAt } }; } };
    const first = await stepFor(root, d).turn({});
    assert.strictEqual(first.handled, false, 'Claude takes the round');
    assert.match(first.said, /Nebius is not asked again until /);
    clock = NOW + held - 1;
    assert.deepStrictEqual(await stepFor(root, d).turn({}), { handled: false });
    assert.deepStrictEqual([w.rounds, notes], [['nebius'], []]);
    clock = NOW + held;
    await stepFor(root, d).turn({});
    assert.deepStrictEqual(w.rounds, ['nebius', 'nebius'], 'the job was not counted as failed');
  }
});

test('the last reported usage goes to the project with the paid jobs report', () => {
  const root = home();
  fs.mkdirSync(path.join(root, '.git'));
  keep(root, 'claude-weekly.json', { weekly: { fraction: 0.8, resetAt: RESET, at: NOW } });
  const sent = [];
  const child = require('../child');
  const spawnSync = child.spawnSync;
  child.spawnSync = (cmd, args, o) => { sent.push(JSON.parse(o.input)); return { status: 1, stdout: '' }; };
  try {
    delete require.cache[require.resolve('../../scripts/drive/hermes-turn.js')];
    require('../../scripts/drive/hermes-turn.js').real.paidSync(root, NOW);
  } finally {
    child.spawnSync = spawnSync;
  }
  assert.deepStrictEqual(sent.map((s) => s.usage), [{ fraction: 0.8, resetAt: RESET, at: NOW }]);
});
