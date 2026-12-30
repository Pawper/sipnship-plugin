'use strict';
require('./own-temp');
const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const os = require('os');
const path = require('path');
const agent = require('../../scripts/drive/model-trial-agent.js');

const folder = () => fs.mkdtempSync(path.join(os.tmpdir(), 'trial-agent-test-'));

test('the trial agent is told its prompt as given, with file tools only', () => {
  const brief = agent.briefOf("Say which one issue should start next for Maya's rooftop garden.");
  assert.match(brief, /read, search, write and patch files here, and nothing else/);
  assert.ok(brief.includes("Say which one issue should start next for Maya's rooftop garden."));
});

test('its job names the local model outright, the empty folder as the copy, and no key or hosted money', () => {
  const dir = folder();
  const resolved = { provider: 'ollama', model: 'qwen3:8b', base_url: 'http://127.0.0.1:11434/v1' };
  const { job } = agent.jobOf({ folder: dir, copy: path.join(dir, 'work'), resolved, thinking: true, root: dir });
  assert.strictEqual(job.model, 'qwen3:8b');
  assert.strictEqual(job.provider, 'ollama');
  assert.strictEqual(job.copy, path.join(dir, 'work'));
  assert.strictEqual(job.key, '');
  assert.strictEqual(job.money_limit, 0);
  assert.strictEqual(job.thinking, true);
  assert.deepStrictEqual(job.names, ['garden.js']);
  assert.ok(job.budget < 300, 'the agent stops before the trial does');
  assert.ok(path.dirname(job.record) === dir && path.dirname(job.result) === dir, 'record and result sit outside the work folder');
});

test('its answer is what the runner finally said, and only when the runner finished its turn', () => {
  const dir = folder();
  const file = path.join(dir, 'result.json');
  fs.writeFileSync(file, JSON.stringify({ started: true, outcome: 'finished', final: '#14 Add the watering reminder' }));
  assert.deepStrictEqual(agent.answerOf(file), { answered: true, final: '#14 Add the watering reminder', why: '' });
  fs.writeFileSync(file, JSON.stringify({ started: true, outcome: 'unfinished', reason: 'steps', why: 'it used its steps', final: 'partly' }));
  assert.strictEqual(agent.answerOf(file).answered, false);
  assert.strictEqual(agent.answerOf(path.join(dir, 'none.json')).answered, false);
});
