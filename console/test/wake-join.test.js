'use strict';
require('./own-temp');
// A project joins the listener already on at the machine, with no step (#3326), on Maya's rooftop-garden app.
const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const path = require('path');
const tokens = require('../tokens');
const wake = require('../wake');
const listen = require('../listen');

const scratch = path.resolve(__dirname, '..', '..', '..', '.scratch');
const home = () => { fs.mkdirSync(scratch, { recursive: true }); return fs.mkdtempSync(path.join(scratch, 'sns-join-')); };
const sink = { write: () => {} };
const TOKEN = 'sns_repo_' + 'a'.repeat(43);

function machine() {
  const env = { SIPNSHIP_HOME: home(), SIPNSHIP_URL: 'https://sipnship.test' };
  tokens.put({ repoId: 5150, fullName: 'maya/rooftop-garden', token: TOKEN, machine: "Maya's laptop", connectedAt: '2026-11-04T18:00:00Z' }, env);
  tokens.put({ repoId: 6161, fullName: 'maya/seed-swap', token: 'sns_repo_' + 'b'.repeat(43), machine: "Maya's laptop", connectedAt: '2026-11-04T18:00:00Z' }, env);
  return env;
}

const open = (env, repo, folder) => wake.start({ env, out: sink, repoOf: () => repo, rootOf: (d) => d, cwd: folder, launch: () => {}, Socket: class {} });

test('a second project joins the listener the builder turned on, the first time a session opens in its folder', () => {
  const env = machine();
  listen.writeState({ on: true, roots: { 5150: '/work/rooftop-garden' }, can: [], aliveAt: new Date().toISOString() }, env);
  assert.strictEqual(open(env, 'maya/seed-swap', '/work/seed-swap'), 'started');
  assert.deepStrictEqual(listen.readState(env).roots, { 5150: '/work/rooftop-garden', 6161: '/work/seed-swap' });
});

test('a project the listener already holds keeps its folder', () => {
  const env = machine();
  listen.writeState({ on: true, roots: { 5150: '/work/rooftop-garden' }, can: [] }, env);
  open(env, 'maya/rooftop-garden', '/elsewhere/rooftop-garden');
  assert.strictEqual(listen.readState(env).roots['5150'], '/work/rooftop-garden');
});

test('a listener the builder did not turn on is left off, and nothing is added', () => {
  const env = machine();
  open(env, 'maya/seed-swap', '/work/seed-swap');
  assert.strictEqual(listen.readState(env).on, false);
  assert.deepStrictEqual(listen.readState(env).roots, {});
  assert.strictEqual(wake.joinListener(env, { repoId: 6161 }, '/work/seed-swap'), false);
});
