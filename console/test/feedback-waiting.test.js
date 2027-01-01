'use strict';
require('./own-temp');
// Feedback that does not arrive is kept on the computer and sent later, and the
// tool says so. Written as Maya's rooftop-garden app.

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { handle } = require('../mcp');
const tokens = require('../tokens');
const waiting = require('../feedback-waiting');

const REPO = 'maya/rooftop-garden';
const TOKEN = `sns_repo_${'a'.repeat(43)}`;

const answer = (status, say) => async (url, init) => {
  answer.sent.push({ url, init });
  return { ok: status >= 200 && status < 300, status, json: async () => ({ say }) };
};
answer.sent = [];

function computer() {
  const env = { SIPNSHIP_HOME: fs.mkdtempSync(path.join(os.tmpdir(), 'waiting-')) };
  tokens.put({ repoId: 7, fullName: REPO, token: TOKEN, machine: 'Maya\'s laptop' }, env);
  return env;
}
const kept = (env) => (fs.existsSync(waiting.folder(env)) ? fs.readdirSync(waiting.folder(env)) : []);
const say = (env, fetchFn, words = 'The status line was hard to read.') => handle({ jsonrpc: '2.0', id: 1, method: 'tools/call', params: { name: 'feedback', arguments: { repo: REPO, words } } }, { env, fetchFn });
const sendAll = (env, fetchFn) => waiting.send({ env, fetchFn, base: 'https://sipnship.dev', tokenFor: (r) => tokens.find(r, env)?.token });

test('a report that cannot be sent is kept once, and the answer says so', async () => {
  const env = computer();
  for (const fetchFn of [answer(401, 'You are signed out.'), async () => { throw new Error('offline'); }]) {
    const r = await say(env, fetchFn);
    assert.match(r.result.content[0].text, /kept on this computer and will be sent later/);
    assert.deepEqual(r.result.structuredContent, { sent: false, kept: true });
  }
  assert.equal(kept(env).length, 1);
});

test('what is kept is sent later with this computer\'s connection, and then gone', async () => {
  const env = computer();
  await say(env, answer(503, 'SipNShip is unreachable.'));
  assert.equal(await sendAll(env, answer(503, 'Still away.')), 0);
  assert.equal(kept(env).length, 1);
  answer.sent.length = 0;
  assert.equal(await sendAll(env, answer(201, 'Received.')), 1);
  assert.equal(answer.sent[0].url, `https://sipnship.dev/v1/repos/${REPO}/feedback`);
  assert.equal(answer.sent[0].init.headers.authorization, `Bearer ${TOKEN}`);
  assert.equal(JSON.parse(answer.sent[0].init.body).words, 'The status line was hard to read.');
  assert.deepEqual(kept(env), []);
});

test('words the service can never take are not kept', async () => {
  const env = computer();
  const r = await say(env, answer(400, 'Say what happened.'));
  assert.equal(r.result.isError, true);
  assert.deepEqual(kept(env), []);
});
