'use strict';
// What one look spends of GitHub's hourly budgets, measured (specs/025-drive-wake, "What a failed look spends"),
// on Maya's rooftop-garden app. GitHub's rate_limit reading costs nothing against either budget, so reading it
// before and after a look gives the look's real cost rather than a bound.
const test = require('node:test');
const assert = require('node:assert');
const { measuredTick, budgetUsed, spentBetween, spentWords } = require('../wake-tick');

const RESET = 1764137520;
const reading = (graphql, rest, reset = RESET) => ({ status: 0, stdout: `${graphql}\t${reset}\t${rest}\t${reset}\n` });

test('a look that runs the drive and fails partway is measured by the budget read before and after it', async () => {
  const budgets = [reading(1200, 310), reading(1263, 318)];
  const calls = [];
  const run = async (cmd, args) => {
    calls.push(cmd === 'gh' ? `gh ${args[1]}` : cmd);
    if (cmd === 'gh') return budgets.shift();
    return cmd === 'sh' ? { status: 0, stdout: 'start: 1 goal\n' } : { status: 1, stdout: 'the board read failed' };
  };
  const r = await measuredTick({ root: '.', plugin: '/plugin', run });
  assert.deepStrictEqual(calls, ['gh rate_limit', 'sh', 'claude', 'gh rate_limit']);
  assert.match(r.outcome, /did not finish its look/);
  assert.deepStrictEqual(r.github, { graphql: 63, rest: 8 });
  assert.strictEqual(spentWords(r.github), '; GitHub spent: 63 GraphQL points, 8 REST calls');
});

test('a budget whose hour reset during the look is left out, never guessed, and an unreadable one leaves no figure', async () => {
  assert.deepStrictEqual(spentBetween({ graphql: 4900, graphqlReset: RESET, rest: 10, restReset: RESET }, { graphql: 12, graphqlReset: RESET + 3600, rest: 14, restReset: RESET }), { rest: 4 });
  const run = async (cmd) => (cmd === 'gh' ? { status: 1, stdout: '' } : { status: 0, stdout: 'nothing: no reply yet\n' });
  const r = await measuredTick({ root: '.', plugin: '/plugin', run });
  assert.strictEqual(r.github, undefined);
  assert.strictEqual(spentWords(r.github), '');
});

test('the budget is read from gh rate_limit, and anything but four numbers is no reading', async () => {
  let asked;
  assert.deepStrictEqual(await budgetUsed('.', async (cmd, args) => { asked = [cmd, ...args.slice(0, 2)]; return reading(7, 2); }), { graphql: 7, graphqlReset: RESET, rest: 2, restReset: RESET });
  assert.deepStrictEqual(asked, ['gh', 'api', 'rate_limit']);
  assert.strictEqual(await budgetUsed('.', async () => ({ status: 0, stdout: 'not json' })), undefined);
});
