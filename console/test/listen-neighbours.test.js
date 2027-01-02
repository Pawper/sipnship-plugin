'use strict';
require('./own-temp');
// A connected project beside a listened one joins the listener by itself, and a listener that went with the agent app
// is started again by the connection a session keeps (#7361), on Maya's rooftop-garden app's computer.
const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { joinNeighbours, joiner, EVERY_MS } = require('../listen-neighbours');
const { readState, writeState } = require('../listen-state');
const tokens = require('../tokens');
const wake = require('../wake');
const stopped = require('../listen-stopped');

const TOKEN = 'sns_repo_' + 'a'.repeat(43);
const tmp = () => fs.mkdtempSync(path.join(os.tmpdir(), 'sns-beside-'));
const checkout = (base, name) => { const d = path.join(base, name); fs.mkdirSync(path.join(d, '.git'), { recursive: true }); return d; };
const setup = () => {
  const env = { SIPNSHIP_HOME: tmp() };
  const code = tmp();
  for (const [repoId, fullName] of [[1, 'maya/rooftop-garden'], [2, 'maya/seed-swap'], [3, 'maya/elsewhere']]) tokens.put({ repoId, fullName, token: TOKEN, machine: 'maya-desktop' }, env);
  const remote = (d) => `maya/${path.basename(d).replace(/-copy$/, '')}`;
  return { env, code, remote, named: () => [] };
};

test('a connected project whose folder sits beside a listened one joins by itself, once, and a side copy does not', () => {
  const { env, code, remote, named } = setup();
  const garden = checkout(code, 'rooftop-garden');
  fs.mkdirSync(path.join(code, 'elsewhere-copy'));
  fs.writeFileSync(path.join(code, 'elsewhere-copy', '.git'), 'gitdir: x\n');
  const seeds = checkout(code, 'seed-swap');
  writeState({ on: true, roots: { 1: garden }, can: [] }, env);
  assert.deepStrictEqual(joinNeighbours({ env, remote, named }), ['maya/seed-swap']);
  assert.deepStrictEqual(readState(env).roots, { 1: garden, 2: seeds });
  assert.deepStrictEqual(joinNeighbours({ env, remote, named }), []);
});

test('a listener that is off gains no project', () => {
  const { env, code, remote, named } = setup();
  checkout(code, 'seed-swap');
  writeState({ on: false, roots: { 1: checkout(code, 'rooftop-garden') }, can: [] }, env);
  assert.deepStrictEqual(joinNeighbours({ env, remote, named }), []);
});

test('the folders are read at most every ten minutes', () => {
  let at = 0;
  let reads = 0;
  const go = joiner({ now: () => at, join: () => { reads += 1; return []; } });
  go({}); go({});
  at += EVERY_MS;
  go({});
  assert.strictEqual(reads, 2);
});

test('the app closed and opened again: the session connection starts the gone listener once it has been quiet', () => {
  const { env, code } = setup();
  const t0 = Date.parse('2027-01-01T19:20:00Z');
  writeState({ on: true, roots: { 1: checkout(code, 'rooftop-garden') }, can: [], aliveAt: new Date(t0).toISOString() }, env);
  tokens.put({ repoId: 1, fullName: 'maya/rooftop-garden', token: TOKEN, machine: 'maya-desktop' }, env);
  let started = 0;
  let clock = t0;
  let beat;
  const timers = { setTimeout: () => 0, clearTimeout: () => {}, setInterval: (f) => { beat = f; return 1; }, clearInterval: () => {} };
  class Socket { close() {} send() {} }
  wake.touchSeen(env, t0);
  const heal = (o) => stopped.heal({ ...o, runs: () => false, fix: () => {}, start: () => { started += 1; return true; } });
  const running = wake.run({ env, repoId: 1, root: code, Socket, timers, now: () => clock, heal, tick: async () => ({}), localModels: () => {} });
  clock = t0 + 60000;
  beat();
  assert.strictEqual(started, 0);
  clock = t0 + 7 * 60000;
  beat();
  assert.strictEqual(started, 1);
  running.stop();
});
