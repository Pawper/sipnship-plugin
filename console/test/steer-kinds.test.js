'use strict';
const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const path = require('path');
const { perform, RELEASE_SCRIPT } = require('../listen-kinds');
const instructions = require('../instructions');

const scratch = path.resolve(__dirname, '..', '..', '..', '.scratch');
const home = () => { fs.mkdirSync(scratch, { recursive: true }); return fs.mkdtempSync(path.join(scratch, 'sns-steer-')); };
const NOW = Date.parse('2026-11-02T22:15:00Z');
const ctxFor = (env, exec) => ({ root: scratch, fullName: 'maya/rooftop-garden', repoId: 5150, env, exec, step: async () => {}, now: () => NOW, login: () => 'maya' });

test('cut-release runs the release script once and names the version it opened', async () => {
  const calls = [];
  const exec = (cmd, args) => { calls.push([cmd, args]); return { status: 0, stdout: 'release: opened pull request #2151 for 0.43.55 (issue #2150)\n' }; };
  const r = await perform('cut-release', '', ctxFor({ SIPNSHIP_HOME: home() }, exec));
  assert.deepStrictEqual(r, { outcome: 'done', facts: { version: '0.43.55' } });
  assert.deepStrictEqual(calls, [['sh', [RELEASE_SCRIPT]]]);
});

test('cut-release says it failed when nothing was released', async () => {
  const exec = () => ({ status: 0, stdout: 'release: nothing to release\n' });
  const r = await perform('cut-release', '', ctxFor({ SIPNSHIP_HOME: home() }, exec));
  assert.deepStrictEqual(r, { outcome: 'failed', facts: {} });
});

test('hand-off keeps one fixed marked message for the coordinator, once, with no reply help', async () => {
  const env = { SIPNSHIP_HOME: home() };
  const r = await perform('hand-off', '', ctxFor(env, () => ({ status: 0, stdout: '' })));
  assert.strictEqual(r.outcome, 'done');
  assert.strictEqual(instructions.waiting(env, 5150).length, 1);
  const text = instructions.hand({ env, repoId: 5150 });
  assert.match(text, /^From maya, sent from the dashboard at /);
  assert.match(text, /Hand off: stop starting new work/);
  assert.doesNotMatch(text, /instruction say/);
  assert.strictEqual(instructions.hand({ env, repoId: 5150 }), '');
});

test('stop-instruction cancels one not yet taken, and asks once for one already taken', async () => {
  const env = { SIPNSHIP_HOME: home() };
  const dir = path.join(env.SIPNSHIP_HOME, 'instructions', '5150');
  fs.mkdirSync(path.join(dir, 'kept'), { recursive: true });
  fs.writeFileSync(path.join(dir, 'handed.json'), JSON.stringify({ 'i-1': 'text', 'i-2': 'text' }));
  fs.writeFileSync(path.join(dir, 'kept', 'i-1.json'), JSON.stringify({ name: 'i-1', id: 'i-1', text: 'x' }));
  assert.strictEqual((await perform('stop-instruction', 'i-1', ctxFor(env, null))).outcome, 'done');
  assert.strictEqual(instructions.waiting(env, 5150).length, 0);
  assert.strictEqual((await perform('stop-instruction', 'i-2', ctxFor(env, null))).outcome, 'done');
  assert.match(instructions.hand({ env, repoId: 5150 }), /maya asked you to stop/);
  assert.strictEqual(instructions.stopOne({ env, repoId: 5150, id: 'i-2' }), 'asked');
  assert.strictEqual((await perform('stop-instruction', 'nope', ctxFor(env, null))).outcome, 'failed');
});

test('use-second moves the job waiting for room once, and nothing when none waits', async () => {
  const root = home();
  const ctx = { ...ctxFor({ SIPNSHIP_HOME: home() }, null), root };
  const local = require('../local-models');
  assert.strictEqual((await perform('use-second', '', ctx)).outcome, 'failed');
  assert.strictEqual(local.takeSecond(root, NOW), false);
  fs.mkdirSync(path.join(root, '.scratch', 'drive'), { recursive: true });
  fs.writeFileSync(path.join(root, '.scratch', 'drive', 'local-waiting.json'), JSON.stringify({ title: 'Show the next watering day on each bed', why: 'This computer is busy.', at: NOW }));
  assert.strictEqual((await perform('use-second', '', ctx)).outcome, 'done');
  assert.strictEqual(local.takeSecond(root, NOW), true);
  assert.strictEqual(local.takeSecond(root, NOW), false);
});

test('try-model runs the trial on the one model named, never while busy, and is done only when a result was saved', async () => {
  const env = { SIPNSHIP_HOME: home() };
  const file = path.join(env.SIPNSHIP_HOME, 'models.json');
  const runs = [];
  const save = (at) => () => { fs.writeFileSync(file, JSON.stringify({ models: { 'qwen3:8b': { at, jobs: [] } } })); };
  const base = ctxFor(env, null);
  const trial = (busy, onRun) => ({ ...base, busy: async () => busy, runTrial: async (args) => { runs.push(args); if (onRun) onRun(); return true; } });
  assert.strictEqual((await perform('try-model', 'qwen3:8b', trial('This computer is busy.'))).outcome, 'failed');
  assert.strictEqual(runs.length, 0);
  assert.strictEqual((await perform('try-model', 'qwen3:8b', trial(''))).outcome, 'failed');
  assert.strictEqual((await perform('try-model', 'qwen3:8b', trial('', save(NOW + 5)))).outcome, 'done');
  assert.strictEqual((await perform('try-model', 'qwen3:8b', trial('', save(NOW - 5)))).outcome, 'failed');
  const args = runs[0];
  assert.ok(args[0].endsWith('model-trial.sh') && args.includes('--jobs') && args[args.length - 1] === 'qwen3:8b');
  assert.ok(args[args.indexOf('--run') + 1].includes('model-trial-agent.js'));
});

test('install-model and remove-model ask only the model server on this computer, for the one model named', async () => {
  const calls = [];
  const fetch = async (url, init) => { calls.push([url, init.method, JSON.parse(init.body)]); return { ok: true }; };
  const ctx = { ...ctxFor({ SIPNSHIP_HOME: home(), OLLAMA_HOST: 'elsewhere.example:11434' }, null), fetch };
  assert.strictEqual((await perform('install-model', 'qwen3:8b', ctx)).outcome, 'done');
  assert.strictEqual((await perform('remove-model', 'qwen3:8b', ctx)).outcome, 'done');
  assert.deepStrictEqual(calls, [
    ['http://127.0.0.1:11434/api/pull', 'POST', { model: 'qwen3:8b', stream: false }],
    ['http://127.0.0.1:11434/api/delete', 'DELETE', { model: 'qwen3:8b' }],
  ]);
  const refused = { ...ctx, fetch: async () => ({ ok: false }) };
  assert.strictEqual((await perform('install-model', 'qwen3:8b', refused)).outcome, 'failed');
});
