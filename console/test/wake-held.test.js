'use strict';
require('./own-temp');
// A wake that stepped back because the project's own drive run was going is not lost: the connection holds that one wake and
// takes it again, as a wake (so the check runs and the approved list is real), once that run has ended. Every outside step is
// a stand-in: no model runs, nothing reaches GitHub. Maya's rooftop-garden app is the sample project.
const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const path = require('path');
const { spawnSync } = require('child_process');
const { runTick, ticker } = require('../wake-tick');

const scratch = path.resolve(__dirname, '..', '..', '..', '.scratch');
const home = () => { fs.mkdirSync(scratch, { recursive: true }); return fs.mkdtempSync(path.join(scratch, 'sns-held-')); };
const withWorkflow = (root) => { fs.mkdirSync(path.join(root, '.github', 'workflows'), { recursive: true }); fs.writeFileSync(path.join(root, '.github', 'workflows', 'drive-wake.yml'), 'name: Drive wake\n'); return root; };
const MIN = 60000;

/** A run stand-in that writes down each command, with a runner run 555 going or not. */
function outside({ runner = true, check = 'nothing: no goal is approved' } = {}) {
  const o = { calls: [], runner };
  o.run = async (cmd, args) => {
    o.calls.push([cmd, ...args]);
    if (cmd === 'gh') return { status: 0, stdout: o.runner ? '555\n' : '0\n' };
    if (cmd === 'sh') return { status: 0, stdout: `${check}\n` };
    return { status: 0, stdout: '' };
  };
  return o;
}

test('a wake that steps back for the project\'s own run says which run it is holding for', async () => {
  const root = withWorkflow(home());
  const o = outside();
  const r = await runTick({ root, plugin: '/plugin', run: o.run });
  assert.match(r.outcome, /run 555/);
  assert.strictEqual(r.held.runId, 555);
  assert.ok(!o.calls.some((c) => c[0] === 'sh' && /wake-check/.test(c[1] || '')), 'the check did not run while that run goes');
  assert.ok(!o.calls.some((c) => c[0] === 'claude'));
});

test('a project with no drive-wake.yml runs exactly the commands it ran before, and asks GitHub nothing', async () => {
  const root = home();
  const o = outside({ runner: false });
  const r = await runTick({ root, plugin: '/plugin', run: o.run });
  assert.deepStrictEqual(o.calls.map((c) => c[0]), ['sh'], 'only the check');
  assert.match(String(o.calls[0][1]), /wake-check\.sh$/);
  assert.strictEqual(r.held, undefined);
});

test('a look never steps back and is never held', async () => {
  const root = withWorkflow(home());
  const o = outside();
  const r = await runTick({ root, plugin: '/plugin', run: o.run, look: true });
  assert.strictEqual(r.held, undefined);
  assert.ok(!o.calls.some((c) => c[0] === 'gh'));
});

/** A clock and a held tick: the first wake steps back for run 555, which ends when `over` is set. */
function held() {
  const h = { at: 0, kinds: [], asked: 0, over: false, notes: [] };
  const t = ticker({
    now: () => h.at,
    note: (l) => h.notes.push(l),
    tick: async (kind) => {
      h.kinds.push(kind);
      if (h.kinds.length === 1) return { outcome: 'the project\'s own wake (run 555) is already working on it', model: false, held: { runId: 555, ended: async () => { h.asked += 1; return h.over; } } };
      return { outcome: 'nothing to start: no goal is approved', model: false };
    },
  });
  return { h, t };
}

test('a held wake asks about its one run no more than once every two minutes, and is taken again as a wake once it ended', async () => {
  const { h, t } = held();
  await t.wake('wake');
  assert.deepStrictEqual(h.kinds, ['wake']);
  for (const at of [30000, 60000, 90000, 119000]) { h.at = at; await t.retry(); }
  assert.strictEqual(h.asked, 0, 'not asked inside the first two minutes');
  h.at = 2 * MIN; await t.retry();
  assert.strictEqual(h.asked, 1);
  h.at = 2 * MIN + 30000; await t.retry(); h.at = 3 * MIN; await t.retry();
  assert.strictEqual(h.asked, 1, 'and not again inside the next two');
  assert.deepStrictEqual(h.kinds, ['wake'], 'the run still goes, so nothing was taken');
  h.over = true; h.at = 4 * MIN + 1; await t.retry();
  assert.strictEqual(h.asked, 2);
  assert.deepStrictEqual(h.kinds, ['wake', 'wake'], 'taken again as a wake, not a look');
  h.at = 10 * MIN; await t.retry();
  assert.strictEqual(h.asked, 2, 'one held wake is taken once and no longer held');
  assert.deepStrictEqual(h.kinds, ['wake', 'wake']);
});

test('a wake held for a run that never ends is given up after the run\'s own time limit, and the log says so', async () => {
  const { h, t } = held();
  await t.wake('wake');
  h.at = 100 * MIN + 1; await t.retry();
  assert.ok(h.notes.some((l) => /gave up/.test(l) && /555/.test(l)));
  const asked = h.asked;
  h.at = 130 * MIN; await t.retry();
  assert.strictEqual(h.asked, asked, 'nothing is asked after giving up');
  assert.deepStrictEqual(h.kinds, ['wake']);
});

test('a press that arrives while one is held replaces it: at most one held wake, never two taken', async () => {
  const { h, t } = held();
  await t.wake('wake');
  h.at = MIN; await t.wake('wake');
  assert.deepStrictEqual(h.kinds, ['wake', 'wake']);
  h.over = true; h.at = 10 * MIN; await t.retry();
  assert.deepStrictEqual(h.kinds, ['wake', 'wake'], 'the second press found the runner free, so nothing is held any more');
});

test('a held wake taken again after the run ended well starts no model when nothing is approved any more', async () => {
  const root = withWorkflow(home());
  const o = outside({ runner: true });
  const t = ticker({ now: () => o.at || 0, tick: (kind) => runTick({ root, plugin: '/plugin', run: o.run, look: kind === 'look' }), lockPath: undefined });
  await t.wake('wake');
  assert.ok(t.held, 'the wake is held');
  o.runner = false; o.at = 3 * MIN;
  t.held.ended = async () => true;
  await t.retry();
  assert.ok(o.calls.some((c) => c[0] === 'sh' && /wake-check/.test(c[1] || '')), 'the check ran as a wake');
  assert.ok(!o.calls.some((c) => c[0] === 'claude'), 'nothing approved, no model');
});

test('the real REST read for the held run asks one run by its number and reads "completed" as ended', async () => {
  const { runEnded } = require('../wake-held');
  const seen = [];
  const mk = (stdout, status = 0) => async (cmd, args) => { seen.push([cmd, ...args]); return { status, stdout }; };
  assert.strictEqual(await runEnded('/p', 555, mk('completed\n')), true);
  assert.strictEqual(await runEnded('/p', 555, mk('in_progress\n')), false);
  assert.strictEqual(await runEnded('/p', 555, mk('', 1)), false, 'a read that failed is not an end');
  assert.match(seen[0].join(' '), /^gh api repos\/\{owner\}\/\{repo\}\/actions\/runs\/555 --jq \.status/);
});

test('a round the runner already started is not started twice: the second starter is turned away by the claim', () => {
  const dir = home();
  const project = path.join(dir, 'garden');
  fs.mkdirSync(project);
  const git = (...a) => spawnSync('git', ['-c', 'user.email=maya@example.com', '-c', 'user.name=Maya', '-C', project, ...a], { encoding: 'utf8' });
  git('init', '-q'); git('commit', '-q', '--allow-empty', '-m', 'Plant the beds');
  fs.mkdirSync(path.join(dir, 'bin'));
  fs.copyFileSync(path.join(__dirname, '..', '..', 'tests', 'fixtures', 'fake-gh-claims.sh'), path.join(dir, 'bin', 'gh'));
  fs.chmodSync(path.join(dir, 'bin', 'gh'), 0o755);
  for (const f of ['comments', 'pulls', 'pr-branches', 'runs']) fs.writeFileSync(path.join(dir, f), '');
  const claim = (...a) => spawnSync('sh', [path.join(__dirname, '..', '..', 'scripts', 'drive', 'claim.sh'), ...a], { cwd: project, encoding: 'utf8', env: { ...process.env, FAKE: dir, PATH: `${path.join(dir, 'bin')}${path.delimiter}${process.env.PATH}` } }).stdout.trim();
  assert.strictEqual(claim('217', 'claim', 'runner-1'), 'claimed runner-1', 'the runner\'s agent claims the issue as it starts');
  assert.match(claim('217', 'claim', 'wake-2'), /^taken: another starter claimed it \(runner-1\)/, 'the held wake, taken later, is turned away');
});

// ---- after review: a waiting wake goes first, a look keeps the held one, and the held wake survives a restart ----

test('a pending wake is taken before the held one is asked about, and its own result decides what is held after', async () => {
  const { h, t } = held();
  await t.wake('wake');
  assert.ok(t.held);
  t.pending = true; // a press arrived while another look held the lock
  h.at = 5 * MIN; await t.retry();
  assert.deepStrictEqual(h.kinds, ['wake', 'wake'], 'the waiting wake was taken at once');
  assert.strictEqual(h.asked, 0, 'the held run was not asked about first');
  assert.strictEqual(t.held, null, 'that wake found nothing in the way, so nothing is held any more');
});

test('the signed-out wait applies to a pending wake and to a held one', async () => {
  const { h, t } = held();
  await t.wake('wake');
  t.signedOutAt = 3 * MIN; t.pending = true; h.over = true;
  h.at = 5 * MIN; await t.retry();
  assert.deepStrictEqual(h.kinds, ['wake'], 'ten minutes have not passed since the sign-out: neither is taken');
  assert.strictEqual(h.asked, 0);
  h.at = 14 * MIN; await t.retry();
  assert.deepStrictEqual(h.kinds, ['wake', 'wake'], 'after the wait the pending wake goes first');
});

test('a look that ends while a wake is held neither drops nor replaces it', async () => {
  const { h, t } = held();
  await t.wake('wake');
  const before = t.held;
  h.at = MIN; await t.wake('look');
  assert.strictEqual(t.held, before);
  assert.deepStrictEqual(h.kinds, ['wake', 'look']);
});

test('a held wake is kept in the wake folder, read at start with its first time, and removed once taken or given up', async () => {
  const { fileStore, restore, HELD_MAX_MS } = require('../wake-held');
  const dir = home();
  const file = path.join(dir, '7.held');
  const a = held();
  a.t.store = fileStore(file, '/p', async () => ({ status: 0, stdout: a.h.over ? 'completed\n' : 'in_progress\n' }));
  await a.t.wake('wake');
  assert.deepStrictEqual(JSON.parse(fs.readFileSync(file, 'utf8')), { runId: 555, since: 0 });
  // The connection restarts: a new ticker reads it, and the time counts from the first hold.
  const b = held();
  b.t.store = fileStore(file, '/p', async () => ({ status: 0, stdout: 'in_progress\n' }));
  b.h.at = 50 * MIN; restore(b.t, b.t.store);
  assert.strictEqual(b.t.held.runId, 555);
  assert.strictEqual(b.t.held.since, 0, 'counted from the first hold, not from the restart');
  b.h.at = HELD_MAX_MS + 1; await b.t.retry();
  assert.ok(!fs.existsSync(file), 'given up: the file is gone');
  assert.ok(b.h.notes.some((l) => /gave up/.test(l)));
  // Taken: the file is removed too.
  const c = held();
  c.t.store = fileStore(file, '/p', async () => ({ status: 0, stdout: 'completed\n' }));
  await c.t.wake('wake');
  assert.ok(fs.existsSync(file));
  c.h.over = true; c.h.at = 3 * MIN; await c.t.retry();
  assert.deepStrictEqual(c.h.kinds, ['wake', 'wake']);
  assert.ok(!fs.existsSync(file), 'taken again: the file is gone');
  // After a restart the run is asked about through the store's own read, and ending it takes the wake.
  const d = held();
  fs.writeFileSync(file, JSON.stringify({ runId: 555, since: 0 }));
  d.t.store = fileStore(file, '/p', async () => ({ status: 0, stdout: 'completed\n' }));
  restore(d.t, d.t.store);
  d.h.kinds.push('earlier', 'earlier'); d.h.at = 5 * MIN; await d.t.retry();
  assert.strictEqual(d.h.kinds.length, 3, 'taken as a wake');
  assert.ok(!fs.existsSync(file));
});

test('a held-wake file that cannot be read is no held wake, and its name cannot be taken for the pid or release file', () => {
  const { fileStore, restore } = require('../wake-held');
  const dir = home();
  for (const bad of ['', 'not json', '{"runId":"x"}', '{"runId":0,"since":1}', '[1]']) {
    fs.writeFileSync(path.join(dir, '7.held'), bad);
    const t = { held: null };
    restore(t, fileStore(path.join(dir, '7.held'), '/p', async () => ({})));
    assert.strictEqual(t.held, null, JSON.stringify(bad));
  }
  const wakeSource = fs.readFileSync(path.join(__dirname, '..', 'wake.js'), 'utf8');
  assert.match(wakeSource, /\.held`/, 'wake.js names the file with a .held ending');
  assert.ok(!/readdirSync\([^)]*wake/.test(wakeSource), 'nothing lists the wake folder, so no listing can mistake it');
  for (const other of ['.pid', '.release', '.refused']) assert.ok(!'7.held'.endsWith(other));
});
