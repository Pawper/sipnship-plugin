'use strict';
require('./own-temp');
const test = require('node:test');
const assert = require('assert');
const fs = require('fs');
const os = require('os');
const path = require('path');
const names = require('../set-up-names');
const tokens = require('../tokens');

const sink = () => { const s = { text: '', write: (t) => { s.text += t; } }; return s; };
const home = () => ({ SIPNSHIP_HOME: fs.mkdtempSync(path.join(os.tmpdir(), 'names-')) });
const projects = path.resolve(os.tmpdir());
const REMOTES = { 'rooftop-garden': 'maya/rooftop-garden', 'compost-log': 'maya/compost-log', 'work-thing': 'acme/work-thing', 'no-plugin': 'maya/no-plugin' };

// Maya's projects folder, the service and gh, as data.
function world() {
  const sent = [];
  const asked = [];
  const io = {
    readdir: () => Object.keys(REMOTES),
    exists: (p) => !(p.includes('no-plugin') && p.endsWith('rules.txt')),
    remote: (p) => { asked.push(path.basename(p)); return REMOTES[path.basename(p)]; },
    exec: (cmd, args) => ({ status: 0, stdout: args[1] === 'user' ? 'maya\n' : args[0] === 'auth' ? 'gho_x\n' : '' }),
    fetch: async (url, init = {}) => {
      if (init.method === 'PUT') { sent.push(JSON.parse(init.body)); return { status: 200 }; }
      return { status: 200, json: async () => ({ repos: [{ fullName: 'maya/rooftop-garden' }] }) };
    },
  };
  return { io, sent, asked };
}

const connected = (env) => tokens.put({ repoId: 1, fullName: 'maya/rooftop-garden', token: `sns_repo_${'a'.repeat(43)}`, machine: 'desk' }, env);
const yes = (env) => names.turnOn({ env, out: sink(), folders: [projects], window: () => true });

test('nothing is sent until a Yes in the window, and No is kept as No', async () => {
  const env = home(); connected(env);
  const w = world();
  assert.strictEqual(names.turnOn({ env, out: sink(), folders: [projects], window: () => false }), false);
  assert.strictEqual(await names.pass({ env, io: w.io }), false);
  assert.deepStrictEqual(w.sent, []);
  assert.strictEqual(names.offerAtConnect({ env, out: sink(), cwd: path.join(projects, 'x'), window: () => { throw new Error('asked twice'); } }), false);
});

test('the window says what is sent and where it looks', () => {
  let shown;
  names.turnOn({ env: home(), out: sink(), folders: [projects], window: (a) => { shown = a; return false; } });
  assert.ok(shown.sentence.startsWith(names.SENTENCE));
  assert.ok(shown.sentence.includes(projects));
});

test('sends only her own projects that hold the rules file and are not added, names alone', async () => {
  const env = home(); connected(env); yes(env);
  const w = world();
  assert.strictEqual(await names.pass({ env, io: w.io }), true);
  assert.deepStrictEqual(w.sent, [{ machine: 'desk', names: ['maya/compost-log'] }]);
  assert.ok(!w.asked.includes('no-plugin'), 'a folder without the rules file is not looked into');
});

test('a pass is at most hourly, and turning it off sends an empty list once', async () => {
  const env = home(); connected(env); yes(env);
  const w = world();
  assert.strictEqual(await names.maybePass({ env, io: w.io, now: 10 * 3600000 }), true);
  assert.strictEqual(await names.maybePass({ env, io: w.io, now: 10 * 3600000 + 1000 }), false);
  await names.turnOff({ env, out: sink(), io: w.io });
  assert.deepStrictEqual(w.sent[1], { machine: 'desk', names: [] });
  assert.strictEqual(await names.pass({ env, io: w.io }), false);
});

test('a machine connected to nothing sends nothing', async () => {
  const env = home(); yes(env);
  const w = world();
  assert.strictEqual(await names.pass({ env, io: w.io }), false);
  assert.deepStrictEqual(w.sent, []);
});
