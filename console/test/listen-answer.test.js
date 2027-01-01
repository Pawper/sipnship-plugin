'use strict';
require('./own-temp');
const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const path = require('path');
const tokens = require('../tokens');
const listen = require('../listen');
const wake = require('../wake');
const { answer } = require('../listen-answer');

const scratch = path.resolve(__dirname, '..', '..', '..', '.scratch');
const plain = fs.mkdtempSync(path.join(require('os').tmpdir(), 'sns-plain-'));
const home = () => { fs.mkdirSync(scratch, { recursive: true }); return fs.mkdtempSync(path.join(scratch, 'sns-answer-')); };
const sink = () => { const o = { text: '', write: (s) => { o.text += s; } }; return o; };
const TOKEN = 'sns_repo_' + 'a'.repeat(43);

// #7189: a turn-on that turns nothing on says why in the same answer, and both status commands give one answer.
test('turning listening on from a side copy that cannot show the question says why', async () => {
  const env = { SIPNSHIP_HOME: home() };
  tokens.put({ repoId: 4242, fullName: 'maya/rooftop-garden', token: TOKEN, machine: 'maya-desktop' }, env);
  const out = sink();
  assert.strictEqual(await listen.offerOn({ env, out, repo: 'maya/rooftop-garden', window: () => ({ failed: 'it works in a side copy of the project' }) }), false);
  assert.match(out.text, /could not be shown on this screen: it works in a side copy of the project, so nothing was turned on/);
});

test('both status commands give the same answer: not listening, listening, and stepping back for an open session', () => {
  const env = { SIPNSHIP_HOME: home() };
  tokens.put({ repoId: 4242, fullName: 'maya/rooftop-garden', token: TOKEN, machine: 'maya-desktop' }, env);
  const both = () => {
    const w = sink();
    wake.status({ env, out: w, cwd: plain, repoOf: () => 'maya/rooftop-garden' });
    return { wake: w.text, line: answer({ env, entry: tokens.find('maya/rooftop-garden', env) }).line };
  };
  let r = both();
  assert.match(r.line, /not listening for maya\/rooftop-garden/);
  assert.ok(r.wake.includes(r.line));
  listen.writeState({ on: true, roots: { 4242: plain }, can: [], aliveAt: new Date().toISOString() }, env);
  r = both();
  assert.match(r.line, /starts a round here within minutes, with no session open/);
  assert.ok(r.wake.includes(r.line));
  wake.touchSeen(env);
  r = both();
  assert.match(r.line, /a session is open here, so the listener steps back.*runs the drive now/);
  assert.ok(r.wake.includes(r.line));
});
