'use strict';
require('./own-temp');
// What one drive look costs (#3362, specs/025-drive-wake), on Maya's rooftop-garden app: about twenty changes
// held for the builder's read and twenty issues ready. A look that changes nothing reads three conditional
// answers and no more; a look keeps a ceiling for the hour; wakes arriving together are one look; and what a
// look spends is counted under its own name.
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawnSync } = require('child_process');
const { runTick, measuredTick, ticker, shellGate } = require('../wake-tick');

const drive = path.join(__dirname, '..', '..', 'scripts', 'drive');
const hooks = path.join(__dirname, '..', '..', 'hooks', 'scripts');
const sh = (code, env = {}) => spawnSync('sh', ['-c', code], { encoding: 'utf8', env: { ...process.env, ...env } });

test('the gate decides in order: hour nearly spent, nothing moved, allowance low or the drive\'s share used, else go', () => {
  const d = (...a) => sh(`. "${drive}/look-gate-lib.sh"; look_gate_decide "$@"`.replace('"$@"', a.map((x) => `'${x}'`).join(' '))).stdout.split('\t')[0];
  // PREV_FP NOW_FP PREV_AT NOW REMAINING DRIVE_SPENT
  assert.equal(d('a|b|c', 'a|b|c', 1000, 1600, 4000, 0), 'skip');
  assert.equal(d('a|b|c', 'a|b|X', 1000, 1600, 4000, 0), 'go');
  assert.equal(d('a|b|c', 'a|b|c', 1000, 5000, 4000, 0), 'go'); // the last quiet look is old: time-based things get their look
  assert.equal(d('', '', '', 1600, 4000, 0), 'go');
  assert.equal(d('a|b|c', '', 1000, 1600, 4000, 0), 'go'); // a fingerprint that could not be read never skips
  assert.equal(d('a|b|c', 'a|b|X', 1000, 1600, 900, 0), 'skip'); // never takes the last of what agents and the queue need
  assert.equal(d('a|b|c', 'a|b|X', 1000, 1600, 1500, 0), 'light');
  assert.equal(d('a|b|c', 'a|b|X', 1000, 1600, 4000, 1600), 'light');
  assert.equal(d('a|b|c', 'a|b|X', 1000, 1600, '', 0), 'go'); // an allowance that could not be read blocks nothing
});

test('what the drive spent in the hour counts its own calls and the hour\'s change around a model look', () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'gate-log-'));
  const log = path.join(dir, 'history.txt');
  fs.writeFileSync(log, ['C\t9000\tdrive', 'C\t9100\tdrive', 'C\t9100\tagent', 'N\t9200\tdrive-look\t433', 'N\t100\tdrive-look\t999', 'R\t9300\t10\t5000\t12000'].join('\n') + '\n');
  assert.equal(sh(`. "${drive}/look-gate-lib.sh"; look_gate_drive_spent "${log}" 9500`).stdout.trim(), '435');
  // and Cost's own tally by who counts the model look under its own name
  const by = sh(`. "${hooks}/budget-rest-lib.sh"; budget_spend_by_kind "${log}" 0 | sort`).stdout.trim().split('\n');
  assert.deepEqual(by, ['agent\t1', 'drive\t2', 'drive: look\t1432']);
});

// A stand-in gh for the project's own reads: the allowance, then the three fingerprint answers.
function project({ remaining = 4000, sha = 'aaa111' } = {}) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'gate-proj-'));
  const bin = path.join(dir, 'bin');
  fs.mkdirSync(bin);
  fs.writeFileSync(path.join(bin, 'gh'), [
    '#!/bin/sh',
    'echo "$*" >> "$GATE_LOG"',
    'case "$*" in',
    '  *rate_limit*) echo "$GATE_REMAINING" ;;',
    '  *issues?state=all*) echo "77 2026-11-30T20:00:00Z" ;;',
    '  *commits/main*) echo "$GATE_SHA" ;;',
    '  *actions/runs*) echo "9001 completed success" ;;',
    '  *) exit 1 ;;',
    'esac',
  ].join('\n') + '\n', { mode: 0o755 });
  const env = { PATH: `${bin}${path.delimiter}${process.env.PATH}`, SIPNSHIP_HOME: path.join(dir, 'home'), SIPNSHIP_BUDGET_LOG: path.join(dir, 'history.txt'), GATE_LOG: path.join(dir, 'calls.txt'), GATE_REMAINING: String(remaining), GATE_SHA: sha, LOOK_GATE_NOW: '10000' };
  const run = (arg, extra = {}) => spawnSync('sh', [path.join(drive, 'look-gate.sh'), ...arg], { cwd: dir, encoding: 'utf8', env: { ...process.env, ...env, ...extra } });
  const calls = () => (fs.existsSync(env.GATE_LOG) ? fs.readFileSync(env.GATE_LOG, 'utf8').trim().split('\n').length : 0);
  return { dir, env, run, calls };
}

test('a look that changes nothing reads the allowance and three answers, and the next one is not taken', () => {
  const p = project();
  assert.match(p.run(['check']).stdout, /^go: /);
  p.run(['record']);
  const before = p.calls();
  const out = p.run(['check'], { LOOK_GATE_NOW: '10600' }).stdout;
  assert.match(out, /^skip: nothing changed since the last look 10 minutes ago/);
  assert.equal(p.calls() - before, 4); // the free allowance reading and three answers GitHub keeps for a 304: never a read of a change
  // and nothing in what it printed is a developer note
  assert.doesNotMatch(out, /#\d|fingerprint|sha/i);
});

test('a change moves the look: main, then an old record, each take it', () => {
  const p = project();
  p.run(['record']);
  assert.match(p.run(['check'], { GATE_SHA: 'bbb222', LOOK_GATE_NOW: '10100' }).stdout, /^go: /);
  assert.match(p.run(['check'], { LOOK_GATE_NOW: String(10000 + 2700 + 1) }).stdout, /^go: /);
});

test('with the hour nearly spent the look reads nothing but the allowance, and with it low the look reads less', () => {
  const low = project({ remaining: 600 });
  const out = low.run(['check']).stdout;
  assert.match(out, /^skip: GitHub has 600 requests left this hour/);
  assert.equal(low.calls(), 1);
  assert.match(project({ remaining: 1500 }).run(['check']).stdout, /^light: /);
  const busy = project();
  fs.writeFileSync(busy.env.SIPNSHIP_BUDGET_LOG, Array.from({ length: 1500 }, () => 'C\t9990\tdrive').join('\n') + '\n');
  assert.match(busy.run(['check']).stdout, /^light: the drive has used 1500 requests this hour/);
});

test('a model look\'s spend is counted as the drive\'s, once, and nothing is counted for no spend', () => {
  const p = project();
  p.run(['spent', '433']);
  p.run(['spent', '0']);
  assert.equal(fs.readFileSync(p.env.SIPNSHIP_BUDGET_LOG, 'utf8'), 'N\t10000\tdrive-look\t433\n');
});

// runTick with the gate: what each verdict does to the look.
const gateOf = (verdict, why = 'because') => { const g = { recorded: 0, spent: [], check: async () => ({ verdict, why }), record: async () => { g.recorded += 1; }, spent_: 0 }; g.spent = async (n) => { g.spentN = n; }; return g; };

test('a skipped look starts nothing: no check, no model, and says why', async () => {
  const calls = [];
  const run = async (cmd) => { calls.push(cmd); return { status: 0, stdout: '' }; };
  const r = await runTick({ root: '.', plugin: '/plugin', run, gate: gateOf('skip', 'nothing changed since the last look 9 minutes ago'), look: true });
  assert.deepEqual(calls, []);
  assert.equal(r.model, false);
  assert.match(r.outcome, /nothing changed since the last look/);
});

test('with the allowance low a press runs the quick check instead of the model, and a quiet one is recorded', async () => {
  const seen = [];
  const run = async (cmd, args, o) => { seen.push([cmd, o.env && o.env.WAKE_QUICK]); return { status: 0, stdout: 'nothing: no red change is waiting for an agent\n' }; };
  const g = gateOf('light');
  const r = await runTick({ root: '.', plugin: '/plugin', run, gate: g, look: true, env: {} });
  assert.deepEqual(seen, [['sh', 'yes']]);
  assert.equal(g.recorded, 1);
  assert.equal(r.model, false);
});

test('a look that starts agents is not recorded as quiet, and its spend is counted by who', async () => {
  const budgets = [{ status: 0, stdout: '10\t5000\t100\t5000\n' }, { status: 0, stdout: '12\t5000\t540\t5000\n' }];
  const run = async (cmd) => (cmd === 'gh' ? budgets.shift() : { status: 0, stdout: 'start: 1 goal\n' });
  const g = gateOf('go');
  const r = await measuredTick({ root: '.', plugin: '/plugin', run, gate: g, env: {} });
  assert.equal(g.recorded, 0);
  assert.equal(g.spentN, 440);
  assert.equal(r.model, true);
});

test('the shell gate reads its verdict from the script, and a gate that cannot answer lets the look go', async () => {
  const say = (stdout, status = 0) => async () => ({ status, stdout });
  assert.deepEqual(await shellGate({ root: '.', plugin: '/p', run: say('skip: nothing moved\n') }).check(), { verdict: 'skip', why: 'nothing moved' });
  assert.deepEqual(await shellGate({ root: '.', plugin: '/p', run: say('') }).check(), { verdict: 'go', why: '' });
  assert.deepEqual(await shellGate({ root: '.', plugin: '/p', run: async () => { throw new Error('no sh'); } }).check(), { verdict: 'go', why: '' });
});

test('a landing, a press and the timer arriving together are one look, and one more behind it, never five', async () => {
  let ticks = 0;
  let release;
  const gateOpen = new Promise((r) => { release = r; });
  const t = ticker({ tick: async () => { ticks += 1; await gateOpen; return { outcome: 'done', model: false }; } });
  const first = t.wake('wake');
  await Promise.all([t.wake('wake'), t.wake('look'), t.wake('wake'), t.wake('wake')]);
  release();
  await first;
  assert.equal(ticks, 2);
});

// #3364: a look that finds one change reads that one item, and the headless drive's own reads are counted one by one.
test('the headless drive runs with the look\'s own gh first, so each call it makes is counted under the look\'s name', async () => {
  const { countingEnv } = require('../wake-tick');
  const bin = fs.mkdtempSync(path.join(os.tmpdir(), 'gate-bin-'));
  fs.writeFileSync(path.join(bin, 'gh'), '#!/bin/sh\n', { mode: 0o755 });
  const e = await countingEnv({ plugin: '/plugin', env: { PATH: bin }, kind: 'wake', platform: 'linux' });
  assert.equal(e.SIPNSHIP_REAL_GH, path.join(bin, 'gh'));
  assert.equal(e.SIPNSHIP_LOOK_NAME, 'wake');
  assert.ok(e.PATH.startsWith(path.join('/plugin', 'scripts', 'drive', 'look-gh')));
  // no gh to wrap: nothing set, and the look is measured around instead
  assert.deepEqual(await countingEnv({ plugin: '/p', env: { PATH: path.join(bin, 'none') }, kind: 'look', platform: 'linux' }), {});
});

test('counted reads are not counted twice: the hour\'s drop around a counted look is not added', async () => {
  const bin = fs.mkdtempSync(path.join(os.tmpdir(), 'gate-bin-'));
  fs.writeFileSync(path.join(bin, 'gh'), '#!/bin/sh\n', { mode: 0o755 });
  const budgets = [{ status: 0, stdout: '10\t5000\t100\t5000\n' }, { status: 0, stdout: '12\t5000\t540\t5000\n' }];
  const run = async (cmd) => (cmd === 'gh' ? budgets.shift() : { status: 0, stdout: '' });
  const g = gateOf('go');
  const r = await measuredTick({ root: '.', plugin: '/plugin', run, gate: g, look: true, env: { PATH: bin } });
  assert.equal(r.counted, true);
  assert.equal(g.spentN, undefined);
});

test('a counted call carries the look\'s name, and Cost\'s tally and the gate\'s hour both read it', () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'gate-name-'));
  const log = path.join(dir, 'h.txt');
  const real = path.join(dir, 'gh'); fs.writeFileSync(real, '#!/bin/sh\nexit 0\n', { mode: 0o755 });
  const env = { SIPNSHIP_REAL_GH: real, SIPNSHIP_LOOK_COUNT: '1', SIPNSHIP_LOOK_NAME: 'wake', SIPNSHIP_LOOK_BUDGET_LIB: path.join(hooks, 'budget-rest-lib.sh'), SIPNSHIP_BUDGET_LOG: log };
  for (const a of ['api repos/x/y/issues/4', 'api graphql -f query=q', 'issue view 4', 'api rate_limit', 'auth status']) sh(`sh "${drive}/look-gh/gh" ${a}`, env);
  const lines = fs.readFileSync(log, 'utf8').trim().split('\n').map((l) => l.split('\t'));
  assert.equal(lines.length, 3); // the free reading and a call that touches no network are not counted
  assert.ok(lines.every((l) => l[0] === 'C' && l[2] === 'drive' && l[3] === 'wake'));
  assert.equal(sh(`. "${drive}/look-gate-lib.sh"; look_gate_drive_spent "${log}" ${Number(lines[0][1]) + 5}`).stdout.trim(), '3');
  assert.equal(sh(`. "${hooks}/budget-rest-lib.sh"; budget_spend_by_kind "${log}" 0`).stdout.trim(), 'drive: wake\t3');
});

test('a look that goes ahead lists what moved since the last one, and the plan reuses the rest', () => {
  const p = project();
  fs.mkdirSync(path.join(p.dir, '.scratch', 'drive'), { recursive: true });
  fs.writeFileSync(path.join(p.dir, '.scratch', 'drive', 'look-last.txt'), '9000\n');
  const bin = path.join(p.dir, 'bin');
  fs.writeFileSync(path.join(bin, 'gh'), fs.readFileSync(path.join(bin, 'gh'), 'utf8').replace('  *issues?state=all*)', '  *since=*) echo "41 57" ;;\n  *issues?state=all*)'));
  assert.match(p.run(['check']).stdout, /^go: /);
  const f = path.join(p.dir, '.scratch', 'drive', 'look-changed.txt');
  assert.equal(fs.readFileSync(f, 'utf8'), '10000\t41 57\n');
  const ok = (n, now = 10100) => sh(`. "${drive}/look-cache-lib.sh"; look_reuse_ok "${f}" ${now} ${n}`).stdout.trim();
  assert.equal(ok(41), 'no'); // it moved: read afresh
  assert.equal(ok(42), 'yes'); // it did not: its kept answer stands
  assert.equal(ok(42, 12000), 'no'); // a list that old says nothing
  fs.writeFileSync(f, '10000\tall\n');
  assert.equal(ok(42), 'no');
});

test('a read of one item is kept and answered from the keep only while the item is off the changed list', () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'gate-reuse-'));
  const f = path.join(dir, 'changed.txt');
  const bin = path.join(dir, 'bin'); fs.mkdirSync(bin);
  fs.writeFileSync(path.join(bin, 'fake'), '#!/bin/sh\necho x >> "$FAKE_LOG"\necho "body of $1"\n', { mode: 0o755 });
  const env = { SIPNSHIP_HOME: path.join(dir, 'home'), LOOK_CHANGED_FILE: f, FAKE_LOG: path.join(dir, 'log') };
  const get = (n) => sh(`. "${drive}/look-cache-lib.sh"; cd "${dir}"; look_reuse_get ${n} sh "${path.join(bin, 'fake')}" ${n}`, env).stdout.trim();
  const reads = () => (fs.existsSync(env.FAKE_LOG) ? fs.readFileSync(env.FAKE_LOG, 'utf8').trim().split('\n').length : 0);
  fs.writeFileSync(f, `${Math.floor(Date.now() / 1000)}\t7\n`);
  assert.equal(get(5), 'body of 5'); assert.equal(reads(), 1); // nothing kept yet: read
  assert.equal(get(5), 'body of 5'); assert.equal(reads(), 1); // 5 did not move: no read
  assert.equal(get(7), 'body of 7'); assert.equal(get(7), 'body of 7'); assert.equal(reads(), 3); // 7 moved: read each time
});
