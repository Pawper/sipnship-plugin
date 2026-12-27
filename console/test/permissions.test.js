'use strict';
require('./own-temp');
// Tests for the permissions step: the merge with rules already there, the
// default answers, and the refusal without a terminal.

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const path = require('path');
const p = require('../permissions');

const fx = path.join(__dirname, '..', '..', 'tests', 'fixtures', 'permissions');

test('merges with the rules already there, never replacing them', () => {
  const existing = JSON.parse(fs.readFileSync(path.join(fx, 'existing-settings.json'), 'utf8'));
  const merged = p.mergeSettings(existing, ['Bash(sh scripts/pr-open.sh:*)', 'Bash(sh scripts/ci/merge-queue.sh:*)']);
  assert.equal(merged.model, 'kept');
  assert.deepEqual(merged.permissions.deny, ['Bash(curl:*)']);
  assert.deepEqual(merged.permissions.allow, ['Bash(npm test:*)', 'Bash(sh scripts/pr-open.sh:*)', 'Bash(sh scripts/ci/merge-queue.sh:*)']);
  assert.deepEqual(existing.permissions.allow, ['Bash(npm test:*)', 'Bash(sh scripts/pr-open.sh:*)']);
});

test('starts the file when there is none', () => {
  assert.deepEqual(p.mergeSettings(undefined, ['Bash(sh status/check.sh:*)']), { permissions: { allow: ['Bash(sh status/check.sh:*)'] } });
});

test('the permissions step asks in plain words: every grant defaults to yes, y and yes in any case are accepted', () => {
  for (const r of p.RULES) {
    assert.equal(p.answer(r, ''), true);
    for (const typed of ['y', 'Y', 'yes', 'YES', ' Yes ']) assert.equal(p.answer(r, typed), true);
    for (const typed of ['n', 'no', 'NO']) assert.equal(p.answer(r, typed), false);
  }
});

test('the questions use the same sentences as the app, and show no command', () => {
  const sentences = p.RULES.slice().sort((a, b) => a.show - b.show).map((r) => r.sentence);
  assert.deepEqual(sentences, ['Land finished changes through the queue', 'Open and check pull requests', 'File issues and set their state', 'Start a deploy', 'Tidy up ended work', 'Build the status page']);
  for (const r of p.RULES) assert.ok(!/Bash\(/.test(r.sentence + r.line));
});

test('a failed pull request says in one plain line what to tap, with no error line', async () => {
  const dir = fs.mkdtempSync(path.join(require('os').tmpdir(), 'perm-'));
  let said = '';
  const { PassThrough } = require('stream');
  const stdin = new PassThrough(); stdin.isTTY = true;
  const stdout = new PassThrough(); stdout.isTTY = true;
  stdout.on('data', (d) => { said += d; });
  const io = { stdin, stdout, stderr: { write(s) { said += s; } } };
  const done = p.run(dir, io);
  for (let i = 0; i < 6; i++) { await new Promise((r) => setTimeout(r, 30)); stdin.write('\n'); }
  assert.equal(await done, 0);
  assert.match(said, /tap "Compare & pull request"/);
  assert.doesNotMatch(said, /Commit \.claude|open one yourself/);
});

test('the rules match the template file', () => {
  const tpl = JSON.parse(fs.readFileSync(path.join(__dirname, '..', '..', 'templates', '.claude', 'settings.json'), 'utf8'));
  assert.deepEqual(p.RULES.flatMap((r) => r.allow).sort(), tpl.permissions.allow.slice().sort());
});

test('refuses without a terminal, with the plain sentence and the command', async () => {
  assert.equal(p.refusal(true), null);
  assert.match(p.refusal(false), /not allowed to grant itself permissions/);
  let said = '';
  const io = { stdin: { isTTY: false }, stdout: { isTTY: false, write() {} }, stderr: { write(s) { said += s; } } };
  assert.equal(await p.run(fx, io), 2);
  assert.equal(said, p.WHY + '\n');
  assert.ok(said.includes(p.COMMAND));
});
