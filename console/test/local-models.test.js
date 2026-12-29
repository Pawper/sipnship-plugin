'use strict';
require('./own-temp');
// specs/045-local-models: what the computer reads of itself and sends. Every outside thing is a stand-in: no real
// graphics card, model server or service is asked.

const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const os = require('os');
const path = require('path');
const tokens = require('../tokens');
const local = require('../local-models');

const GB = 1024 ** 3;
const system = {
  cpus: () => Array.from({ length: 8 }, () => ({ model: 'A processor', times: { user: 10, nice: 0, sys: 0, idle: 90, irq: 0 } })),
  totalmem: () => 64 * GB,
  freemem: () => 20.1 * GB,
};
const card = async () => 'RTX 4070, 12282, 9728, 4\n';
const installed = { models: [{ name: 'qwen3:8b' }, { name: 'qwen2.5-coder:14b' }] };
const running = { models: [{ name: 'qwen3:8b', size: 9.4 * GB, size_vram: 9.4 * GB }] };

function service({ server = true } = {}) {
  const sent = [];
  const asked = [];
  const fetchFn = async (url, init) => {
    asked.push(url);
    if (url.endsWith('/api/tags')) { if (!server) throw new Error('refused'); return { ok: true, json: async () => installed }; }
    if (url.endsWith('/api/ps')) return { ok: true, json: async () => running };
    sent.push({ url, token: init.headers.authorization, body: JSON.parse(init.body) });
    return { ok: true };
  };
  return { sent, asked, fetchFn };
}

function connected() {
  const env = { SIPNSHIP_HOME: fs.mkdtempSync(path.join(os.tmpdir(), 'local-models-')), SIPNSHIP_URL: 'http://service.test' };
  tokens.put({ repoId: 7, fullName: 'maya/rooftop-garden', token: `sns_repo_${'a'.repeat(43)}`, machine: 'desk' }, env);
  return env;
}

test('a job the drive holds for room is read from this project, only while its note is fresh', async () => {
  const root = require('fs').mkdtempSync(require('path').join(require('os').tmpdir(), 'ss-waiting-'));
  require('fs').mkdirSync(require('path').join(root, '.scratch', 'drive'), { recursive: true });
  require('fs').writeFileSync(require('path').join(root, '.scratch', 'drive', 'local-waiting.json'), JSON.stringify({ title: 'Show the next watering day on each bed', why: 'Waiting for room: a local helper is already working.', at: 1000000 }));
  const { read } = require('../local-models');
  const look = (more) => read({ env: {}, fetchFn: async () => ({ ok: true, json: async () => ({ models: [] }) }), tool: async () => '', platform: 'linux', ...more });
  assert.deepStrictEqual((await look({ root, now: 1000000 + 60000 })).waiting, { title: 'Show the next watering day on each bed', why: 'Waiting for room: a local helper is already working.' });
  assert.strictEqual((await look({ root, now: 1000000 + 31 * 60000 })).waiting, undefined);
  assert.strictEqual((await look({ now: 1000000 })).waiting, undefined);
});

test('the card, memory and models are sent as figures and names, with what a loaded model takes', async () => {
  const env = connected();
  const s = service();
  assert.strictEqual(await local.report({ env, repo: 'maya/rooftop-garden', fetchFn: s.fetchFn, tool: card, system, platform: 'win32', now: 1000000 }), 'sent');
  assert.strictEqual(s.sent[0].url, 'http://service.test/v1/repos/7/local-models');
  assert.deepStrictEqual(s.sent[0].body, {
    card: { name: 'RTX 4070', totalGb: 12, usedGb: 9.5, busyPercent: 0 },
    cores: 8,
    freeSystemGb: 20,
    models: [{ name: 'qwen3:8b', takesGb: 9.4, onCardGb: 9.4 }, { name: 'qwen2.5-coder:14b' }],
  });
});

test('at most once a minute, and only when the reading changed', async () => {
  const env = connected();
  const s = service();
  const go = (now, tool = card) => local.report({ env, repoId: 7, fetchFn: s.fetchFn, tool, system, platform: 'win32', now });
  await go(1000000);
  assert.strictEqual(await go(1030000), 'too soon');
  assert.strictEqual(await go(1400000), 'unchanged');
  assert.strictEqual(await go(1800000, async () => 'RTX 4070, 12282, 1024, 4\n'), 'sent');
  assert.strictEqual(s.sent.length, 2);
});

test('a computer with no local model server, or no connection, sends nothing', async () => {
  const s = service({ server: false });
  assert.strictEqual(await local.report({ env: connected(), repoId: 7, fetchFn: s.fetchFn, tool: card, system, now: 1000000 }), 'no local model server');
  assert.strictEqual(await local.report({ env: connected(), repoId: 8, fetchFn: s.fetchFn, tool: card, system, now: 1000000 }), 'not connected');
  assert.strictEqual(s.sent.length, 0);
});

test('only this computer is asked for models, and a shared memory is the card', async () => {
  assert.strictEqual(local.serverAddress({ OLLAMA_HOST: '10.0.0.9:11434' }), 'http://127.0.0.1:11434');
  assert.strictEqual(local.serverAddress({ OLLAMA_HOST: '0.0.0.0:12000' }), 'http://127.0.0.1:12000');
  const s = service();
  const body = await local.read({ env: {}, fetchFn: s.fetchFn, system, platform: 'darwin', arch: 'arm64' });
  assert.deepStrictEqual(body.card, { name: 'A processor', totalGb: 64, usedGb: 44 });
  assert.strictEqual(local.readCard(''), undefined);
});

test('the processor share is the average since a reading about a minute old, and nothing without one', () => {
  const at = (ms, idle, total) => ({ at: ms, idle, total });
  assert.strictEqual(local.busyShare(at(0, 0, 0), at(60000, 5, 100)), 100);
  assert.strictEqual(local.busyShare(undefined, at(60000, 5, 100)), undefined);
  assert.strictEqual(local.busyShare(at(0, 0, 0), at(3600000, 5, 100)), undefined);
});

test('a saved trial goes with the reading while the model is the one tried, and is dropped when its file changes', async () => {
  const env = connected();
  const job = { job: 'code', thinking: false, runs: [true, true, true] };
  fs.writeFileSync(path.join(env.SIPNSHIP_HOME, 'models.json'), JSON.stringify({ models: { 'qwen3:8b': { takesGb: 9.4, onCardGb: 9.4, helperSystemGb: 1.2, digest: 'abc', jobs: [job] } } }));
  const tagged = (digest) => async (url) => {
    if (url.endsWith('/api/tags')) return { ok: true, json: async () => ({ models: [{ name: 'qwen3:8b', digest }] }) };
    return { ok: true, json: async () => ({ models: [] }) };
  };
  const same = await local.read({ env, fetchFn: tagged('abc'), tool: card, system, platform: 'win32' });
  assert.deepStrictEqual(same.models, [{ name: 'qwen3:8b', trial: { takesGb: 9.4, onCardGb: 9.4, helperSystemGb: 1.2, jobs: [job] } }]);
  const changed = await local.read({ env, fetchFn: tagged('def'), tool: card, system, platform: 'win32' });
  assert.deepStrictEqual(changed.models, [{ name: 'qwen3:8b' }]);
});
