'use strict';
require('./own-temp');
// A project with a sign-in here and no folder is said to the service, and nothing else is (spec 012).
const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const os = require('os');
const path = require('path');

const { missing, reporter, EVERY_MS } = require('../listen-missing');

function home(state) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'sns-missing-'));
  fs.writeFileSync(path.join(dir, 'tokens.json'), JSON.stringify({ repos: { 1: { fullName: 'maya/rooftop-garden', token: 't1' }, 2: { fullName: 'maya/seed-list', token: 't2' } } }));
  fs.writeFileSync(path.join(dir, 'listen.json'), JSON.stringify(state(dir)));
  return { SIPNSHIP_HOME: dir };
}

test('only a project with no folder is named', () => {
  const env = home((dir) => ({ on: true, roots: { 1: dir } }));
  assert.deepStrictEqual(missing({ env }), [{ repoId: 2, token: 't2' }]);
});

test('a folder that is gone counts, and a listener that is off says nothing', () => {
  assert.strictEqual(missing({ env: home((dir) => ({ on: true, roots: { 1: path.join(dir, 'gone'), 2: dir } })) })[0].repoId, 1);
  assert.deepStrictEqual(missing({ env: home(() => ({ on: false, roots: {} })) }), []);
});

test('it is sent with that project\'s own token, at most every ten minutes, and a failure is swallowed', async () => {
  const env = home((dir) => ({ on: true, roots: { 1: dir } }));
  const sent = [];
  let t = 0;
  const say = reporter({ now: () => t, send: async (url, init) => { sent.push([url, init.headers.authorization, init.method]); throw new Error('offline'); } });
  await say({ env, url: 'https://sipnship.test' });
  await say({ env, url: 'https://sipnship.test' });
  assert.deepStrictEqual(sent, [['https://sipnship.test/v1/repos/2/folder-missing', 'Bearer t2', 'POST']]);
  t = EVERY_MS;
  await say({ env, url: 'https://sipnship.test' });
  assert.strictEqual(sent.length, 2);
});
