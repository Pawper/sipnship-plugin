'use strict';
require('./own-temp');
// Lists of up to four helpers, and a local model failing moving that job to the next one (specs/044-model-providers, "The
// list" and rule 3). Every outside step is a stand-in: no model runs and nothing reaches GitHub. Maya's rooftop-garden app.
const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const path = require('path');
const { hermesTurn } = require('../../scripts/drive/hermes-turn.js');
const { workflowParam, turnFor, driveChoices, hermesNamed, sentLine } = require('../workflow-rules.js');
const { unpaidLine } = require('../paid-month.js');

const scratch = path.resolve(__dirname, '..', '..', '..', '.scratch');
const home = () => { fs.mkdirSync(scratch, { recursive: true }); return fs.mkdtempSync(path.join(scratch, 'sns-longer-lists-')); };
const NOW = Date.parse('2026-12-08T20:00:00Z');
const LOCAL = { harness: 'hermes', provider: 'local', model: 'local' };
const NEBIUS = { harness: 'hermes', provider: 'nebius', model: 'glm-5.3' };
const HAIKU = { harness: 'claude', provider: 'anthropic', model: 'haiku' };
const SONNET = { harness: 'claude', provider: 'anthropic', model: 'sonnet' };
const fixtures = path.resolve(__dirname, '..', '..', 'tests', 'fixtures');
const BASE = JSON.parse(fs.readFileSync(path.join(fixtures, 'workflow-line.txt'), 'utf8').trim());
/** The saved line with small changes on this list. */
const line = (...list) => {
  const [first, second, ...then] = list;
  return JSON.stringify({ v: 1, kinds: { ...BASE.kinds, 'small-change': { first, second, ...(then.length ? { then } : {}) } } });
};
const small = (l) => JSON.parse(l).kinds['small-change'];
const WATER = { number: 37, title: 'Water the herb bed on a schedule', body: 'Touches: packages/garden/src/water.ts\n\nIt should follow the schedule Maya sets.', labels: ['state:ready'], open: true, pull: false };
const LIMIT = "You've hit your weekly limit · resets 10pm (America/Los_Angeles)\n";
const OUT = { usage: { words: LIMIT, resetAt: null, retryAt: NOW + 3600000 } };
const FAILED = { done: false, started: true, unfinished: 'steps', sentence: 'Hermes did not finish the job.' };
const DONE = { done: true, started: true, sentence: 'Opened the change for the herb bed.' };

function world(root, { saved, round, allowed = { nebius: { monthlyLimit: 20 } } }) {
  const w = { rounds: [], notes: [], comments: [] };
  w.d = {
    readLine: () => saved, now: () => NOW, local: async () => undefined, machine: () => 'free',
    approved: () => [37], sent: () => [], readIssue: () => WATER,
    comments: () => w.comments, postNote: (r, n, body) => { w.notes.push(body); w.comments.push(body); },
    lane: () => 90, claim: () => 'token', release: () => {}, stop: () => {},
    runRound: async (r, n, o) => { w.rounds.push(o.choice.provider); return round(o.choice); },
    allowed: () => allowed, paidSync: () => false, keepCopy: () => false, sweep: () => [],
  };
  return w;
}

test('a list of four is kept as one line; five, a repeat and a Hermes helper on a larger change are refused', () => {
  const four = line(HAIKU, LOCAL, NEBIUS, SONNET);
  assert.strictEqual(workflowParam(four), four);
  assert.strictEqual(workflowParam(line(HAIKU, LOCAL, NEBIUS, SONNET, { ...SONNET, model: 'opus' })), undefined);
  assert.strictEqual(workflowParam(line(HAIKU, LOCAL, HAIKU)), undefined);
  const large = JSON.parse(line(HAIKU, SONNET));
  large.kinds['large-change'].then = [LOCAL];
  assert.strictEqual(workflowParam(JSON.stringify(large)), undefined);
});

test('a place after the second takes the work, and is read for what the drive and a round may use', () => {
  const l = line(HAIKU, SONNET, NEBIUS);
  const t = turnFor(l, 'small-change', { outOfUsage: true, machine: 'free' });
  assert.deepStrictEqual([t.who, t.choice.provider, t.why], ['third', 'nebius', 'Claude is out of usage']);
  assert.strictEqual(hermesNamed(l, 'small-change', NEBIUS).provider, 'nebius');
  assert.strictEqual(driveChoices(line(LOCAL, NEBIUS, SONNET)).dispatch, 'sonnet');
  assert.strictEqual(turnFor(l, 'small-change', { machine: 'free', moveOff: 'past the line' }).who, 'third');
  assert.strictEqual(turnFor(l, 'small-change', { outOfUsage: true, machine: 'free', paidWhy: () => 'Nebius is not allowed yet' }).who, 'none');
});

test('a sent issue keeps the rest of the list, and a paid place nobody allowed is taken off it', () => {
  assert.deepStrictEqual(small(sentLine(line(HAIKU, SONNET, LOCAL), 'small-change', 'hermes')), { first: LOCAL, second: SONNET });
  assert.deepStrictEqual(small(unpaidLine(line(HAIKU, NEBIUS, SONNET, LOCAL))), { first: HAIKU, second: SONNET, then: [LOCAL] });
});

test('a job the local model does not finish goes to the next entry, and the next job tries the local model again', async () => {
  const root = home();
  const w = world(root, { saved: line(LOCAL, NEBIUS), round: (c) => (c.provider === 'local' ? FAILED : DONE) });
  const first = await hermesTurn(root, OUT, w.d);
  assert.match(first.outcome, /goes to the next helper/);
  assert.match(w.notes[0], /local model on your computer could not finish/);
  await hermesTurn(root, {}, w.d);
  assert.deepStrictEqual(w.rounds, ['local', 'nebius']);
  const next = world(root, { saved: line(LOCAL, NEBIUS), round: () => DONE });
  next.d.approved = () => [38];
  next.d.readIssue = () => ({ ...WATER, number: 38 });
  await hermesTurn(root, {}, next.d);
  assert.deepStrictEqual(next.rounds, ['local']);
});

test('a local model that cannot start moves the job on too, but never to a paid helper nobody allowed', async () => {
  const unready = (c) => (c.provider === 'local' ? { done: false, unready: true, sentence: 'The local model could not be told.' } : DONE);
  const root = home();
  const w = world(root, { saved: line(LOCAL, NEBIUS), round: unready });
  await hermesTurn(root, OUT, w.d);
  await hermesTurn(root, {}, w.d);
  assert.deepStrictEqual(w.rounds, ['local', 'nebius']);
  assert.deepStrictEqual(w.notes, [], 'nothing ran, so the issue is told nothing');
  // With Nebius not allowed there is no entry that can take it: nothing is spent and the local model is tried again.
  const off = home();
  const o = world(off, { saved: line(LOCAL, NEBIUS), round: unready, allowed: {} });
  await hermesTurn(off, OUT, o.d);
  await hermesTurn(off, {}, o.d);
  assert.deepStrictEqual(o.rounds, ['local', 'local']);
});

test('with Claude next on the list, a job the local model failed is left to Claude', async () => {
  const root = home();
  const w = world(root, { saved: line(LOCAL, HAIKU), round: () => FAILED });
  assert.strictEqual((await hermesTurn(root, {}, w.d)).handled, false);
  assert.strictEqual((await hermesTurn(root, {}, w.d)).handled, false);
  assert.deepStrictEqual(w.rounds, ['local']);
});

test('a job set aside, and a local model with nothing after it, are left as they were', async () => {
  const aside = home();
  const a = world(aside, { saved: line(LOCAL, NEBIUS), round: () => ({ done: false, started: true, setAside: true, sentence: 'Set aside.' }) });
  await hermesTurn(aside, OUT, a.d);
  await hermesTurn(aside, {}, a.d);
  assert.deepStrictEqual(a.rounds, ['local', 'local']);
  const last = home();
  const b = world(last, { saved: line(HAIKU, LOCAL), round: () => FAILED });
  await hermesTurn(last, OUT, b.d);
  await hermesTurn(last, {}, b.d);
  assert.deepStrictEqual(b.rounds, ['local']);
  assert.match(b.notes[0], /will not be tried again/);
});
