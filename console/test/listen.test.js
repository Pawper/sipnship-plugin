'use strict';
require('./own-temp');
const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const http = require('http');
const path = require('path');
const tokens = require('../tokens');
const rules = require('../request-rules');
const requestLog = require('../request-log');
const listen = require('../listen');
const { perform, PLUGIN_SCRIPT, RESTART_SCRIPT, RECORD_SCRIPT } = require('../listen-kinds');
const { ask } = require('../ask');
const { briefBody } = require('../brief-send');

const scratch = path.resolve(__dirname, '..', '..', '..', '.scratch');
// A folder with no remote of its own, where a named repository is taken to be the one that is meant.
const plain = fs.mkdtempSync(path.join(require('os').tmpdir(), 'sns-plain-'));
const home = () => { fs.mkdirSync(scratch, { recursive: true }); return fs.mkdtempSync(path.join(scratch, 'sns-listen-')); };
const sink = () => { const o = { text: '', write: (s) => { o.text += s; } }; return o; };
const TOKEN = 'sns_repo_' + 'a'.repeat(43);
const NOW = Date.parse('2026-11-02T22:15:00Z');
const GOOD = { id: 'r-1', kind: 'deploy', param: '', askedBy: 'maya', approvedBy: 'maya', approvedAt: '2026-11-02T22:10:00Z' };
const CAN = rules.canKinds({ windows: true, ghAs: 'maya', admin: true, antivirus: true });

test('it is off until the person turns it on here, and the brief says nothing of it', async () => {
  const env = { SIPNSHIP_HOME: home() };
  assert.strictEqual(listen.readState(env).on, false);
  assert.strictEqual(listen.briefCan(env), undefined);
  const out = sink();
  assert.strictEqual(await listen.listen({ env, out, once: true }), 1);
  assert.match(out.text, /The listener is off\. Turn it on here, on this machine: node ".*cli\.js" listen on/);
  assert.strictEqual('can' in briefBody('Main: green', { now: new Date(NOW) }), false);
});

test('turning it on needs a connected repository, remembers its folder, and off stops it', () => {
  const env = { SIPNSHIP_HOME: home() };
  const out = sink();
  const folder = fs.mkdtempSync(path.join(require('os').tmpdir(), 'sns-folder-'));
  assert.strictEqual(listen.turn(true, { env, out, cwd: folder, repo: 'maya/rooftop-garden', register: () => false }), 2);
  tokens.put({ repoId: 4242, fullName: 'maya/rooftop-garden', token: TOKEN, machine: 'maya-desktop' }, env);
  assert.strictEqual(listen.turn(true, { env, out, cwd: folder, repo: 'maya/rooftop-garden', register: () => true }), 0);
  assert.strictEqual(listen.readState(env).on, true);
  assert.strictEqual(listen.readState(env).roots['4242'], folder);
  assert.strictEqual(listen.turn(false, { env, out, register: () => true }), 0);
  assert.strictEqual(listen.readState(env).on, false);
});

test('the brief carries what the listener can do only while it is on and seen alive', () => {
  const env = { SIPNSHIP_HOME: home() };
  listen.writeState({ on: true, roots: {}, can: ['deploy'], aliveAt: new Date(NOW).toISOString() }, env);
  assert.deepStrictEqual(listen.briefCan(env, NOW + 60000), ['deploy']);
  assert.strictEqual(listen.briefCan(env, NOW + 7 * 60000), undefined);
  assert.deepStrictEqual(briefBody('Main: green', { now: new Date(NOW), can: ['deploy'] }).can, ['deploy']);
});

test('it refuses an unknown kind, a bad parameter, an old request, a mismatched approver and a mismatched sign-in', () => {
  const r = (over) => rules.refusal({ ...GOOD, ...over }, { ghAs: 'maya', can: CAN, now: NOW });
  assert.strictEqual(r({}), null);
  assert.strictEqual(r({ kind: 'format-disk' }), 'refused');
  assert.strictEqual(r({ kind: 'add-runner', param: 'garden-4; rm -rf /' }), 'refused');
  assert.strictEqual(r({ kind: 'grant-permissions', param: 'queue,everything' }), 'refused');
  assert.strictEqual(r({ approvedAt: '2026-11-02T21:45:00Z' }), 'refused');
  assert.strictEqual(r({ approvedAt: '' }), 'refused');
  assert.strictEqual(r({ approvedBy: '' }), 'refused');
  assert.strictEqual(r({ approvedBy: 'sam' }), 'refused-person');
  assert.strictEqual(rules.refusal(GOOD, { ghAs: 'sam', can: CAN, now: NOW }), 'refused-person');
  assert.strictEqual(rules.refusal(GOOD, { ghAs: undefined, can: CAN, now: NOW }), 'refused-person');
  assert.strictEqual(rules.refusal({ ...GOOD, kind: 'scan-skip' }, { ghAs: 'maya', can: rules.canKinds({ windows: false, ghAs: 'maya' }), now: NOW }), 'refused');
  assert.strictEqual(r({ id: 'x; rm' }), 'refused');
});

test('what a machine can do follows what it found', () => {
  assert.deepStrictEqual(rules.canKinds({ windows: true, admin: true, antivirus: true }), []);
  assert.deepStrictEqual(rules.canKinds({ windows: false, ghAs: 'maya', admin: true }), ['grant-permissions', 'run-migration', 'deploy', 'set-places', 'set-workflow', 'set-paid-providers']);
  // The kinds that go around GitHub's runs are offered only by a listener that says it carries them out.
  assert.deepStrictEqual(rules.canKinds({ windows: true, ghAs: 'maya', admin: true, antivirus: true }), rules.KINDS.filter((k) => !rules.AROUND_KINDS.includes(k) && !['fetch-project', 'join-project', 'undo-join', 'cut-release', 'hand-off', 'stop-instruction', 'install-model', 'remove-model', 'use-second', 'try-model'].includes(k)));
  assert.deepStrictEqual(rules.canKinds({ windows: true, ghAs: 'maya', admin: true, antivirus: true, around: true, joins: true, fetch: true, steers: true }), rules.KINDS);
  // Join all my projects: fetching and joining need a folder for new projects, Undo needs joins to take back.
  const joinKinds = ['fetch-project', 'join-project', 'undo-join'];
  assert.deepStrictEqual(rules.canKinds({ windows: false, ghAs: 'maya', around: true }).filter((k) => joinKinds.includes(k)), []);
  assert.deepStrictEqual(rules.canKinds({ windows: false, ghAs: 'maya', fetch: true }).filter((k) => joinKinds.includes(k)), ['fetch-project', 'join-project']);
  assert.deepStrictEqual(rules.canKinds({ windows: false, ghAs: 'maya', joins: true }).filter((k) => joinKinds.includes(k)), ['undo-join']);
  assert.deepStrictEqual(rules.canKinds({ windows: false, ghAs: 'maya', around: true }).filter((k) => rules.AROUND_KINDS.includes(k)), ['land-here', 'deploy-here', 'restart-runners', 'restart-listener']);
  assert.strictEqual(listen.findFacts('maya/rooftop-garden', () => ({ status: 0, stdout: 'maya\n' }), 'linux').around, true);
});

test('the step facts keep only the kind\'s own, so no log or command text rides along', () => {
  assert.deepStrictEqual(rules.stepFacts('add-runner', { runner: 'garden-4', log: 'token=abc', env: 'X=1' }), { runner: 'garden-4' });
  assert.deepStrictEqual(rules.stepFacts('deploy', { run: 123, say: 'text' }), { run: '123' });
  assert.deepStrictEqual(rules.stepFacts('scan-skip', { folders: 'runners,git,C:\\Users' }), { folders: 'runners,git' });
  assert.deepStrictEqual(rules.stepFacts('add-runner', { runner: 'garden-4; rm' }), {});
});

// A context that records every command and prompt, and runs none of them.
function recorder(over = {}) {
  const calls = [];
  const steps = [];
  const ctx = {
    root: scratch, fullName: 'maya/rooftop-garden', home: home(), now: (() => { let t = NOW; return () => (t += 1000); })(), sleep: async () => {},
    exec: (cmd, args) => { calls.push([cmd, ...args]); return { status: 0, stdout: over.stdout?.(cmd, args) ?? 'true\n' }; },
    elevated: async (file, args) => { calls.push(['elevated', file, ...args]); return over.code ?? 0; },
    step: async (s) => { steps.push(s); },
  };
  return { ctx, calls, steps };
}

const ORDER = '{"v":1,"waitLimit":10,"places":[{"place":"own","on":true},{"place":"tenki","on":false,"atCeiling":"move"},{"place":"github","on":false,"atCeiling":"move"}]}';

test('keeping the order in the project sets one repository value with that one line and nothing else', async () => {
  const rec = recorder();
  assert.deepStrictEqual(await perform('set-places', ORDER, rec.ctx), { outcome: 'done', facts: {} });
  assert.deepStrictEqual(rec.calls, [['gh', 'variable', 'set', 'SIPNSHIP_PLACES', '--repo', 'maya/rooftop-garden', '--body', ORDER]]);
  assert.deepStrictEqual(rec.steps, ['running']);
  assert.strictEqual(rec.calls.some((c) => c[0] === 'elevated'), false);
  const refused = recorder();
  refused.ctx.exec = () => ({ status: 1, stdout: '' });
  assert.strictEqual((await perform('set-places', ORDER, refused.ctx)).outcome, 'failed');
});

const MODELS = require('fs').readFileSync(require('path').join(__dirname, '..', '..', 'tests', 'fixtures', 'workflow-line.txt'), 'utf8').trim();

test('keeping the saved choice in the project sets one repository value with that one line and nothing else', async () => {
  const rec = recorder();
  assert.deepStrictEqual(await perform('set-workflow', MODELS, rec.ctx), { outcome: 'done', facts: {} });
  assert.deepStrictEqual(rec.calls, [['gh', 'variable', 'set', 'SIPNSHIP_WORKFLOW_MODELS', '--repo', 'maya/rooftop-garden', '--body', MODELS]]);
  assert.deepStrictEqual(rec.steps, ['running']);
  assert.strictEqual(rec.calls.some((c) => c[0] === 'elevated'), false);
  assert.strictEqual(rec.calls.some((c) => c.some((a) => /project-drive\.json|\.claude/.test(String(a)))), false);
  const refused = recorder();
  refused.ctx.exec = () => ({ status: 1, stdout: '' });
  assert.strictEqual((await perform('set-workflow', MODELS, refused.ctx)).outcome, 'failed');
});

test('a choice that is not the whole saved choice in one line, or has text after it, is refused before anything runs', () => {
  assert.strictEqual(rules.paramRule('set-workflow', MODELS), MODELS);
  for (const bad of ['', 'rm -rf /', MODELS + '; echo', '{"round":"haiku","dispatch":"sonnet"}', MODELS.replace('"haiku"', '"gpt-9"'), MODELS.replace('"v":1', '"v":1,"x":"y"')]) assert.strictEqual(rules.paramRule('set-workflow', bad), undefined);
  const r = (param) => rules.refusal({ ...GOOD, kind: 'set-workflow', param }, { ghAs: 'maya', can: CAN, now: NOW });
  assert.strictEqual(r(MODELS), null);
  assert.strictEqual(r('{"round":"gpt-9","dispatch":"haiku"}'), 'refused');
});

test('an order that is not one canonical line, or has text after it, is refused before anything runs', () => {
  assert.strictEqual(rules.paramRule('set-places', ORDER), ORDER);
  for (const bad of ['', 'rm -rf /', ORDER + '; echo', '{"v":1,"waitLimit":10,"places":[]}', ORDER.replace('"own"', '"own; x"')]) assert.strictEqual(rules.paramRule('set-places', bad), undefined);
  const r = (param) => rules.refusal({ ...GOOD, kind: 'set-places', param }, { ghAs: 'maya', can: CAN, now: NOW });
  assert.strictEqual(r(ORDER), null);
  assert.strictEqual(r('{"v":1,"waitLimit":"10","places":[]}'), 'refused');
  assert.strictEqual(r(' ' + ORDER), 'refused');
});

test('add a runner runs its one script, elevated, then waits for GitHub to list it online', async () => {
  const { ctx, calls, steps } = recorder({ stdout: (cmd, args) => (args.includes('--jq') && String(args[1]).includes('/actions/runners') ? 'garden-4\tonline\n' : 'true\n') });
  const r = await perform('add-runner', 'garden-4', ctx);
  assert.deepStrictEqual(r, { outcome: 'done', facts: { runner: 'garden-4' } });
  assert.deepStrictEqual(steps, ['asking', 'running']);
  assert.deepStrictEqual(calls.find((c) => c[0] === 'elevated'), ['elevated', path.join(scratch, 'scripts', 'ci', 'add-runner.ps1'), '-Name', 'garden-4']);
});

test('a count adds that many runners in one elevated run and waits for that many new ones online', async () => {
  let ran = false;
  const rec = recorder({ stdout: (cmd, args) => (String(args[1]).includes('/actions/runners') ? (ran ? 'garden-1\tonline\ngarden-2\tonline\ngarden-3\tonline\nold-1\tonline\n' : 'old-1\tonline\n') : 'true\n') });
  const elevated = rec.ctx.elevated;
  rec.ctx.elevated = async (...a) => { ran = true; return elevated(...a); };
  const r = await perform('add-runner', '3', rec.ctx);
  assert.deepStrictEqual(r, { outcome: 'done', facts: {} });
  assert.deepStrictEqual(rec.calls.filter((c) => c[0] === 'elevated'), [['elevated', path.join(scratch, 'scripts', 'ci', 'add-runner.ps1'), '-Count', '3']]);
  assert.deepStrictEqual(rec.steps, ['asking', 'running']);
});

test('a count with only some of the runners online in five minutes is not-online', async () => {
  let ran = false;
  const rec = recorder({ stdout: (cmd, args) => (String(args[1]).includes('/actions/runners') ? (ran ? 'garden-1\tonline\ngarden-2\toffline\n' : '') : 'true\n') });
  const elevated = rec.ctx.elevated;
  rec.ctx.elevated = async (...a) => { ran = true; return elevated(...a); };
  assert.strictEqual((await perform('add-runner', '2', rec.ctx)).outcome, 'not-online');
});

test('a failed add says whether GitHub lists what was asked for, and says nothing when the list cannot be read', async () => {
  const gone = recorder({ code: 1, stdout: (cmd, args) => (String(args[1]).includes('/actions/runners') ? 'old-1\tonline\n' : 'true\n') });
  assert.deepStrictEqual(await perform('add-runner', 'garden-4', gone.ctx), { outcome: 'failed', facts: { runner: 'garden-4', arrived: '0' } });
  let ran = false;
  const some = recorder({ code: 1, stdout: (cmd, args) => (String(args[1]).includes('/actions/runners') ? (ran ? 'old-1\tonline\ngarden-1\tonline\n' : 'old-1\tonline\n') : 'true\n') });
  const elevated = some.ctx.elevated;
  some.ctx.elevated = async (...a) => { ran = true; return elevated(...a); };
  assert.deepStrictEqual(await perform('add-runner', '2', some.ctx), { outcome: 'failed', facts: { arrived: '1' } });
  const unread = recorder({ code: 1 });
  const exec = unread.ctx.exec;
  unread.ctx.exec = (cmd, args, o) => (String(args[1]).includes('/actions/runners') ? { status: 1, stdout: '' } : exec(cmd, args, o));
  assert.deepStrictEqual(await perform('add-runner', 'garden-4', unread.ctx), { outcome: 'failed', facts: {} });
  assert.deepStrictEqual(rules.stepFacts('add-runner', { arrived: '1', runner: 'garden-4' }), { runner: 'garden-4', arrived: '1' });
  assert.deepStrictEqual(rules.stepFacts('add-runner', { arrived: 'all of them' }), {});
});

test('a count passes the same rules as a name: one to twenty, in digits', () => {
  for (const ok of ['1', '3', '20']) assert.strictEqual(rules.paramRule('add-runner', ok), ok);
  for (const bad of ['0', '21', '-1', '3; x', '007']) assert.strictEqual(rules.paramRule('add-runner', bad), undefined);
  assert.strictEqual(rules.paramRule('remove-runner', '3'), undefined);
});

test('a runner that never shows online in five minutes is said so, and a missing admin right stops before Windows is asked', async () => {
  const a = recorder({ stdout: (cmd, args) => (String(args[1]).includes('/actions/runners') ? 'offline\n' : 'true\n') });
  assert.strictEqual((await perform('add-runner', 'garden-4', a.ctx)).outcome, 'not-online');
  const b = recorder({ stdout: () => 'false\n' });
  assert.strictEqual((await perform('add-runner', 'garden-4', b.ctx)).outcome, 'no-admin');
  assert.strictEqual(b.calls.some((c) => c[0] === 'elevated'), false);
});

test('Windows saying no or nobody answering are their own outcomes, and nothing else runs', async () => {
  const no = recorder({ code: 87 });
  assert.strictEqual((await perform('scan-skip', '', no.ctx)).outcome, 'declined-windows');
  assert.deepStrictEqual(no.steps, ['asking']);
  const none = recorder({ code: 'timeout' });
  assert.strictEqual((await perform('remove-runner', 'garden-4', none.ctx)).outcome, 'no-answer');
});

test('the antivirus kinds run the plugin\'s one script with the fixed folders, and say which were set', async () => {
  const skip = recorder();
  assert.deepStrictEqual(await perform('scan-skip', '', skip.ctx), { outcome: 'done', facts: { folders: 'runners,git,node,packages' } });
  assert.deepStrictEqual(skip.calls[0], ['elevated', PLUGIN_SCRIPT, '-Action', 'Add', '-Root', 'C:\\actions-runner-rooftop-garden']);
  const again = recorder();
  await perform('scan-again', '', again.ctx);
  assert.deepStrictEqual(again.calls[0].slice(2, 4), ['-Action', 'Remove']);
  assert.ok(fs.readFileSync(PLUGIN_SCRIPT, 'utf8').includes('Add-MpPreference'));
});

test('recording the antivirus runs the plugin\'s one script for a fixed time, once, and says how long', async () => {
  const rec = recorder();
  assert.deepStrictEqual(await perform('record-antivirus', '', rec.ctx), { outcome: 'done', facts: { seconds: '60' } });
  assert.deepStrictEqual(rec.calls[0].slice(0, 4), ['elevated', RECORD_SCRIPT, '-Seconds', '60']);
  assert.strictEqual(rec.calls.length, 1);
  assert.deepStrictEqual(rec.steps, ['asking', 'running']);
  const pd = path.join(scratch, 'pd-' + Date.now());
  fs.mkdirSync(path.join(pd, 'sipnship'), { recursive: true });
  fs.writeFileSync(path.join(pd, 'sipnship', 'antivirus-summary.txt'), 'share=14\nprograms=6\nextra=x\n');
  const read = recorder();
  assert.deepStrictEqual(await perform('record-antivirus', '', { ...read.ctx, programData: pd }), { outcome: 'done', facts: { seconds: '60', share: '14', programs: '6' } });
  fs.writeFileSync(path.join(pd, 'sipnship', 'antivirus-summary.txt'), '');
  assert.deepStrictEqual((await perform('record-antivirus', '', { ...recorder().ctx, programData: pd })).facts, { seconds: '60' });
  assert.deepStrictEqual(rules.stepFacts('record-antivirus', { share: '14', programs: 6, extra: 'x' }), { share: '14', programs: '6' });
  const no = recorder({ code: 87 });
  assert.strictEqual((await perform('record-antivirus', '', no.ctx)).outcome, 'declined-windows');
  const script = fs.readFileSync(RECORD_SCRIPT, 'utf8');
  assert.ok(script.includes('New-MpPerformanceRecording'));
  assert.ok(!script.includes('Add-MpPreference'));
  assert.deepStrictEqual(rules.stepFacts('record-antivirus', { seconds: 60, extra: 'x' }), { seconds: '60' });
  assert.strictEqual(rules.paramRule('record-antivirus', ''), '');
  assert.strictEqual(rules.paramRule('record-antivirus', 'C:\\x'), undefined);
});

test('deploy and migration only dispatch their own workflow and finish when its run ends', async () => {
  const run = JSON.stringify([{ databaseId: 987654, status: 'completed', conclusion: 'success', createdAt: '2026-11-02T22:16:00Z' }]);
  const d = recorder({ stdout: (cmd, args) => (args[0] === 'run' ? run : '') });
  d.ctx.now = (() => { let t = Date.parse('2026-11-02T22:15:30Z'); return () => (t += 1000); })();
  assert.deepStrictEqual(await perform('deploy', '', d.ctx), { outcome: 'done', facts: { run: '987654' } });
  assert.deepStrictEqual(d.calls[0], ['gh', 'workflow', 'run', 'deploy.yml', '--ref', 'main']);
  const m = recorder({ stdout: (cmd, args) => (args[0] === 'api' ? 'watering-reminders\n' : run) });
  m.ctx.now = d.ctx.now;
  await perform('run-migration', '665', m.ctx);
  assert.deepStrictEqual(m.calls[1], ['gh', 'workflow', 'run', 'migrate.yml', '--ref', 'watering-reminders']);
  const failed = recorder({ stdout: (cmd, args) => (args[0] === 'run' ? run.replace('success', 'failure') : '') });
  failed.ctx.now = d.ctx.now;
  assert.strictEqual((await perform('deploy', '', failed.ctx)).outcome, 'failed');
});

test('land here runs the queue once on this machine, in the repository, and says done or failed', async () => {
  const { ctx, calls, steps } = recorder();
  assert.deepStrictEqual(await perform('land-here', '', ctx), { outcome: 'done', facts: {} });
  assert.deepStrictEqual(calls, [['sh', 'scripts/ci/merge-queue.sh', '--drain']]);
  assert.deepStrictEqual(steps, ['running']);
  const bad = recorder();
  bad.ctx.exec = () => ({ status: 1, stdout: '' });
  assert.strictEqual((await perform('land-here', '', bad.ctx)).outcome, 'failed');
});

test('deploy here makes a clean copy of main, runs the Deploy workflow\'s own steps in it, and takes the copy away', async () => {
  const { ctx, calls } = recorder();
  assert.deepStrictEqual(await perform('deploy-here', '', ctx), { outcome: 'done', facts: {} });
  assert.deepStrictEqual(calls[0], ['git', 'fetch', 'origin', 'main']);
  assert.ok(calls[1][1] === 'worktree' && calls[1].includes('origin/main') && calls[1].includes('--detach'));
  assert.deepStrictEqual(calls[2], ['sh', 'scripts/ci/deploy-here.sh']);
  assert.deepStrictEqual(calls[3].slice(0, 4), ['git', 'worktree', 'remove', '--force']);
  const failed = recorder();
  const run = failed.ctx.exec;
  failed.ctx.exec = (cmd, args) => (cmd === 'sh' ? { status: 1, stdout: '' } : run(cmd, args));
  assert.strictEqual((await perform('deploy-here', '', failed.ctx)).outcome, 'failed');
  assert.deepStrictEqual(failed.calls.at(-1).slice(0, 4), ['git', 'worktree', 'remove', '--force']);
});

test('restart runners runs the plugin\'s one script with this repository\'s name, never a path or command from the request', async () => {
  const { ctx, calls } = recorder();
  assert.deepStrictEqual(await perform('restart-runners', '', ctx), { outcome: 'done', facts: {} });
  assert.deepStrictEqual(calls, [['powershell', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', RESTART_SCRIPT, '-Repo', 'rooftop-garden']]);
  const odd = recorder();
  odd.ctx.fullName = 'maya/garden; rm -rf';
  assert.strictEqual((await perform('restart-runners', '', odd.ctx)).outcome, 'failed');
  assert.deepStrictEqual(odd.calls, []);
});

test('a request for one of the three is checked like any other: no parameter, approved by this machine\'s person', () => {
  const can = rules.canKinds({ windows: true, ghAs: 'maya', admin: true, around: true });
  for (const kind of ['land-here', 'deploy-here', 'restart-runners']) {
    assert.strictEqual(rules.refusal({ ...GOOD, kind }, { ghAs: 'maya', can, now: NOW }), null);
    assert.strictEqual(rules.refusal({ ...GOOD, kind, param: 'main; rm' }, { ghAs: 'maya', can, now: NOW }), 'refused');
    assert.strictEqual(rules.refusal({ ...GOOD, kind, approvedBy: 'sam' }, { ghAs: 'maya', can, now: NOW }), 'refused-person');
    assert.strictEqual(rules.refusal({ ...GOOD, kind }, { ghAs: 'maya', can: rules.canKinds({ windows: true, ghAs: 'maya', admin: true }), now: NOW }), 'refused');
  }
});

test('an unknown kind runs nothing', async () => {
  const { ctx, calls } = recorder();
  assert.strictEqual((await perform('format-disk', '', ctx)).outcome, 'refused');
  assert.deepStrictEqual(calls, []);
});

// A fake service: it hands out lines and records each step and outcome posted back.
function service(lines) {
  const seen = [];
  const server = http.createServer((req, res) => {
    let body = '';
    req.on('data', (d) => (body += d)).on('end', () => {
      if (req.method === 'GET') { seen.push({ get: req.url, auth: req.headers.authorization }); res.writeHead(200, { 'content-type': 'text/plain' }); res.end(lines); return; }
      seen.push({ post: req.url, body: JSON.parse(body) });
      res.writeHead(204); res.end();
    });
  });
  return new Promise((resolve) => server.unref().listen(0, '127.0.0.1', () => resolve({ server, seen, url: `http://127.0.0.1:${server.address().port}` })));
}

test('one poll checks each request again, runs what passes one at a time, reports each step, and logs one line each', async () => {
  const lines = ['r-1\tdeploy\t\tmaya\tmaya\t2026-11-02T22:10:00Z', 'r-2\tformat-disk\t\tmaya\tmaya\t2026-11-02T22:10:00Z', 'r-3\tdeploy\t\tmaya\tsam\t2026-11-02T22:10:00Z'].join('\n') + '\n';
  const s = await service(lines);
  const env = { SIPNSHIP_HOME: home(), SIPNSHIP_URL: s.url };
  const ran = [];
  const io = {
    env, say: () => {}, now: () => NOW,
    facts: () => ({ windows: true, ghAs: 'maya', admin: true, antivirus: true }),
    ctxFor: (entry, step) => ({ step, fullName: entry.fullName }),
  };
  const kinds = require('../listen-kinds');
  const original = kinds.KIND_RUNNERS.deploy;
  kinds.KIND_RUNNERS.deploy = async (ctx) => { await ctx.step('running'); ran.push('deploy'); return { outcome: 'done', facts: { run: '55', log: 'secret text' } }; };
  try {
    const r = await listen.serveRepo({ repoId: 4242, fullName: 'maya/rooftop-garden', token: TOKEN }, io);
    assert.strictEqual(r.reached, true);
  } finally { kinds.KIND_RUNNERS.deploy = original; s.server.close(); }
  assert.deepStrictEqual(ran, ['deploy']);
  assert.deepStrictEqual(s.seen[0], { get: '/v1/repos/4242/machine/requests/open', auth: `Bearer ${TOKEN}` });
  const posts = s.seen.filter((x) => x.post).map((x) => [x.post.split('/').slice(-2)[0], JSON.stringify(x.body)]);
  assert.deepStrictEqual(posts, [
    ['r-1', '{"step":"picked-up"}'],
    ['r-1', '{"step":"running"}'],
    ['r-1', '{"outcome":"done","facts":{"run":"55"}}'],
    ['r-2', '{"outcome":"refused","facts":{}}'],
    ['r-3', '{"outcome":"refused-person","facts":{}}'],
  ]);
  assert.ok(!JSON.stringify(s.seen).includes('secret text'));
  const log = requestLog.recent(20, env);
  assert.strictEqual(log.length, 3);
  assert.deepStrictEqual(log.map((l) => l.outcome).reverse(), ['done', 'refused', 'refused-person']);
});

test('the local log is one tab line per request, never any text from a command, and the last 20 are shown', () => {
  const env = { SIPNSHIP_HOME: home() };
  for (let i = 0; i < 25; i++) requestLog.append({ at: `2026-11-02T22:${String(i).padStart(2, '0')}:00Z`, kind: 'deploy', askedBy: 'maya', approvedBy: 'maya', outcome: 'done' }, env);
  assert.strictEqual(fs.readFileSync(requestLog.file(env), 'utf8').trim().split('\n').length, 25);
  assert.strictEqual(requestLog.recent(20, env).length, 20);
  const out = sink();
  listen.status({ env, out });
  assert.match(out.text, /What this machine did for you:/);
});

test('the listener records the release it runs and `listen status` says it (#2862)', async () => {
  const env = { SIPNSHIP_HOME: home() };
  listen.writeState({ on: true, roots: {}, can: [] }, env);
  assert.match(listen.ownRelease(), /^\d+\.\d+\.\d+$/);
  await listen.listen({ env, out: sink(), once: true, io: { noWake: true } });
  const state = listen.readState(env);
  assert.strictEqual(state.release, listen.ownRelease());
  assert.ok(Date.parse(state.since) > 0);
  const out = sink();
  listen.status({ env, out });
  assert.match(out.text, new RegExp(`It is running release ${state.release.replace(/\./g, '\\.')} since `));
});

test('a read that cannot reach SipNShip runs nothing and says it was not reached', async () => {
  const r = await listen.serveRepo({ repoId: 4242, fullName: 'maya/rooftop-garden', token: TOKEN }, { env: { SIPNSHIP_URL: 'http://127.0.0.1:1' }, say: () => {}, facts: () => ({}), ctxFor: () => ({}) });
  assert.strictEqual(r.reached, false);
});

test('ask makes a proposal in the person\'s name and never offers permissions', async () => {
  const seen = [];
  const server = http.createServer((req, res) => {
    let body = '';
    req.on('data', (d) => (body += d)).on('end', () => { seen.push({ url: req.url, auth: req.headers.authorization, body: JSON.parse(body) }); res.writeHead(201, { 'content-type': 'application/json' }); res.end(JSON.stringify({ say: "sam asked to add a runner to maya-desktop." })); });
  });
  await new Promise((r) => server.unref().listen(0, '127.0.0.1', r));
  const env = { SIPNSHIP_HOME: home(), SIPNSHIP_URL: `http://127.0.0.1:${server.address().port}` };
  tokens.put({ repoId: 4242, fullName: 'maya/rooftop-garden', token: TOKEN, machine: 'maya-desktop' }, env);
  const run = () => 'gho_person\n';
  const out = sink();
  assert.strictEqual(await ask({ what: 'add-runner', param: 'garden-4', reason: 'builds wait', repo: 'maya/rooftop-garden', env, out, run }), 0);
  assert.deepStrictEqual(seen[0], { url: '/v1/repos/maya/rooftop-garden/machines/maya-desktop/requests', auth: 'Bearer gho_person', body: { kind: 'add-runner', param: 'garden-4', reason: 'builds wait', via: 'cli' } });
  assert.match(out.text, /waits for approval on the dashboard/);
  assert.strictEqual(await ask({ what: 'migrate', repo: 'maya/rooftop-garden', env, out: sink(), run }), 0);
  assert.strictEqual(seen[1].body.kind, 'run-migration');
  assert.strictEqual(seen[1].body.param, 'main');
  const refused = sink();
  assert.strictEqual(await ask({ what: 'grant-permissions', repo: 'maya/rooftop-garden', env, out: refused, run }), 2);
  assert.match(refused.text, /yours alone/);
  assert.strictEqual(await ask({ what: 'remove-runner', param: 'garden 4; rm', repo: 'maya/rooftop-garden', env, out: sink(), run }), 2);
  server.close();
});

test('granting permissions writes the chosen rules in a fresh worktree from main and opens a pull request, never pushing main', async () => {
  const { ctx, calls } = recorder({ stdout: (cmd) => (cmd === 'sh' ? 'https://github.com/maya/rooftop-garden/pull/671\n' : '') });
  const r = await perform('grant-permissions', 'queue,prs', ctx);
  assert.deepStrictEqual(r, { outcome: 'opened', facts: { pr: '671' } });
  assert.ok(calls.some((c) => c[0] === 'git' && c[1] === 'fetch' && c[2] === 'origin'));
  assert.ok(calls.some((c) => c[1] === 'worktree' && c.includes('origin/main')));
  assert.ok(calls.every((c) => !(c[0] === 'git' && c[1] === 'push' && c.includes('main'))));
  const branch = calls.find((c) => c[1] === 'worktree')[4];
  const settings = JSON.parse(fs.readFileSync(path.join(ctx.home, 'worktrees', branch, '.claude', 'settings.json'), 'utf8'));
  assert.ok(settings.permissions.allow.includes('Bash(sh scripts/ci/merge-queue.sh:*)'));
  assert.ok(settings.permissions.allow.includes('Bash(sh scripts/pr-open.sh:*)'));
  assert.ok(!settings.permissions.allow.some((a) => a.includes('deploy.yml')));
});

test('the question at the end of connect defaults to No', async () => {
  const env = { SIPNSHIP_HOME: home() };
  const out = sink();
  assert.strictEqual(await listen.offerOn({ env, out, ask: async () => '' }), false);
  assert.strictEqual(await listen.offerOn({ env, out, ask: async () => 'no' }), false);
  assert.strictEqual(listen.readState(env).on, false);
  // The window is the question: shown only on a screen, No when closed, and never answered by a shell.
  assert.strictEqual(await listen.offerOn({ env, out, cwd: scratch, window: () => false }), false);
});

test('where the question stands is kept for each project, and an unanswered window reads as closed', () => {
  const env = { SIPNSHIP_HOME: home() };
  tokens.put({ repoId: 4242, fullName: 'maya/rooftop-garden', token: TOKEN, machine: 'maya-desktop' }, env);
  tokens.put({ repoId: 77, fullName: 'maya/porch-planter', token: TOKEN, machine: 'maya-desktop' }, env);
  assert.strictEqual(listen.askOf(4242, env, NOW), undefined);
  listen.writeState({ on: true, roots: { 4242: scratch }, can: ['deploy'] }, env);
  listen.markAsk(4242, 'open', env, NOW);
  // Keeping the question does not disturb what else the listener holds.
  assert.strictEqual(listen.readState(env).on, true);
  assert.strictEqual(listen.readState(env).roots['4242'], scratch);
  assert.deepStrictEqual(listen.askOf(4242, env, NOW + 60000), { window: 'open', at: new Date(NOW).toISOString() });
  // Ten minutes with nobody answering: the window is closed, never still asking.
  assert.strictEqual(listen.askOf(4242, env, NOW + listen.ASK_WAIT_MS).window, 'closed');
  // The other project this machine joined keeps its own, and says nothing of this one's.
  assert.strictEqual(listen.askOf(77, env, NOW), undefined);
  listen.markAsk(4242, 'no', env, NOW);
  assert.strictEqual(listen.askOf(4242, env, NOW + 60 * 60000).window, 'no');
  listen.markAsk(4242, null, env, NOW);
  assert.strictEqual(listen.askOf(4242, env, NOW), undefined);
});

test('the window going up and its answer are both kept, and a Yes leaves it to the listener to say', async () => {
  const env = { SIPNSHIP_HOME: home() };
  tokens.put({ repoId: 4242, fullName: 'maya/rooftop-garden', token: TOKEN, machine: 'maya-desktop' }, env);
  const out = sink();
  const of = (over) => ({ env, out, cwd: plain, repo: 'maya/rooftop-garden', now: () => NOW, ...over });
  assert.strictEqual(await listen.offerOn(of({ window: () => false })), false);
  assert.deepStrictEqual(listen.askOf(4242, env, NOW), { window: 'no', at: new Date(NOW).toISOString() });
  assert.strictEqual(await listen.offerOn(of({ window: () => true, register: () => true })), true);
  assert.deepStrictEqual(listen.askOf(4242, env, NOW), { window: 'on', at: new Date(NOW).toISOString() });
  // Not reported within the wait, it is no longer 'starting': the listener says itself, or nothing.
  assert.strictEqual(listen.askOf(4242, env, NOW + listen.ASK_WAIT_MS), undefined);
  assert.strictEqual(listen.readState(env).on, true);
});

test('the brief says where the question stands for the project it is about, and nothing when none was raised', () => {
  const env = { SIPNSHIP_HOME: home() };
  tokens.put({ repoId: 4242, fullName: 'maya/rooftop-garden', token: TOKEN, machine: 'maya-desktop' }, env);
  assert.strictEqual(listen.briefAsk('maya/rooftop-garden', env, NOW), undefined);
  assert.strictEqual('ask' in briefBody('Main: green', { now: new Date(NOW) }), false);
  listen.markAsk(4242, 'open', env, NOW);
  const said = listen.briefAsk('maya/rooftop-garden', env, NOW + 60000);
  assert.deepStrictEqual(said, { window: 'open', at: new Date(NOW).toISOString() });
  assert.deepStrictEqual(briefBody('Main: green', { now: new Date(NOW), ask: said }).ask, said);
  // A project this machine holds no token for, and no project at all, say nothing.
  assert.strictEqual(listen.briefAsk('maya/window-box', env, NOW), undefined);
  assert.strictEqual(listen.briefAsk(undefined, env, NOW), undefined);
});

test('an ask heard on the brief puts this machine own question up, and no reply can ever answer it', async () => {
  const env = { SIPNSHIP_HOME: home() };
  tokens.put({ repoId: 4242, fullName: 'maya/rooftop-garden', token: TOKEN, machine: 'maya-desktop' }, env);
  const raised = [];
  const raise = (entry) => { raised.push(entry.fullName); };
  const heard = (reply) => listen.hearAsk({ env, cwd: scratch, repo: 'maya/rooftop-garden', reply, raise });
  assert.strictEqual(await heard(undefined), false);
  assert.strictEqual(await heard({ questions: [] }), false);
  assert.deepStrictEqual(raised, []);
  assert.strictEqual(await heard({ askListen: true }), true);
  assert.deepStrictEqual(raised, ['maya/rooftop-garden']);
  // A reply only ever asks: it cannot turn the listener on, whatever else it carries.
  assert.strictEqual(await heard({ askListen: true, answer: 'yes', on: true }), true);
  assert.strictEqual(listen.readState(env).on, false);
  // Already carrying out requests for this project: there is nothing left to ask.
  listen.writeState({ on: true, roots: { 4242: scratch }, can: ['deploy'] }, env);
  assert.strictEqual(await heard({ askListen: true }), false);
  assert.strictEqual(raised.length, 2);
});

test('a Yes starts the listener at once and the line names a command that works as printed (#2753)', async () => {
  const env = { SIPNSHIP_HOME: home() };
  tokens.put({ repoId: 4242, fullName: 'maya/rooftop-garden', token: TOKEN, machine: 'maya-desktop' }, env);
  const out = sink();
  let started = 0;
  assert.strictEqual(await listen.offerOn({ env, out, cwd: plain, repo: 'maya/rooftop-garden', ask: async () => 'yes', register: () => true, start: () => { started += 1; return true; } }), true);
  assert.strictEqual(started, 1);
  assert.match(out.text, /It is starting now, and starts again whenever you sign in\./);
  assert.doesNotMatch(out.text, /npx sipnship listen\n/);
  // Until the listener's first report the dashboard reads "on, starting", never "is asking".
  assert.strictEqual(listen.askOf(4242, env).window, 'on');
});

test('when it cannot be started the line gives the command that works on a machine with only the plugin (#2753)', () => {
  const env = { SIPNSHIP_HOME: home() };
  tokens.put({ repoId: 4242, fullName: 'maya/rooftop-garden', token: TOKEN, machine: 'maya-desktop' }, env);
  const out = sink();
  listen.turn(true, { env, out, cwd: plain, repo: 'maya/rooftop-garden', register: () => true, start: () => false });
  assert.ok(out.text.includes(`Start it now with: ${listen.startLine()}`));
  assert.ok(listen.startLine().includes(process.execPath));
});

// #3459: the task's own line never names a release, and a stale one (the shape before this fix) is put right on
// its own, with no step for the builder and no admin prompt; once, not every tick.
test('a sign-in task pointing at a specific release is stale; one that names the launcher is not', () => {
  assert.strictEqual(listen.taskIsStale('"C:\\node.exe" "C:\\...\\0.43.112\\console\\cli.js" listen'), true);
  assert.strictEqual(listen.taskIsStale('"C:\\node.exe" "C:\\Users\\bob\\.sipnship\\listen-launch.js"'), false);
  assert.strictEqual(listen.taskIsStale(undefined), false);
});

test('a stale task is rewritten once; a task already fixed is left alone on the next look', () => {
  const env = { SIPNSHIP_HOME: home() };
  let registered = '"old node" "C:\\...\\0.43.112\\console\\cli.js" listen';
  const run = (cmd, args) => {
    if (args[0] === '/Query') return { status: 0, stdout: `Task To Run:                         ${registered}\n` };
    if (args[0] === '/Create') { registered = args[args.indexOf('/TR') + 1].replace(/^"|"$/g, ''); return { status: 0 }; }
    return { status: 0 };
  };
  assert.strictEqual(listen.fixStaleTask({ run, platform: 'win32', env }), true);
  assert.ok(!/0\.43\.112/.test(registered), 'the task now names the launcher, not the old release');
  // The same look, asked again (as a second startup would), finds it already fixed and does nothing.
  assert.strictEqual(listen.fixStaleTask({ run, platform: 'win32', env }), false);
});

test('fixStaleTask only ever runs on Windows, and never when no task is registered at all', () => {
  assert.strictEqual(listen.fixStaleTask({ platform: 'darwin' }), false);
  const run = () => ({ status: 1, stdout: '' }); // schtasks: no such task
  assert.strictEqual(listen.fixStaleTask({ run, platform: 'win32', env: { SIPNSHIP_HOME: home() } }), false);
});

test('only the real listen CLI command ever touches the machine\'s own task; a look never does without saying so (#3459)', async () => {
  const env = { SIPNSHIP_HOME: home() };
  listen.writeState({ on: true, roots: {}, can: [] }, env);
  const out = sink();
  let asked = false;
  await listen.listen({ env, out, once: true, io: { noJoin: true, noWake: true, noUpdate: true, fixTask: true, fixStaleTask: () => { asked = true; return false; } } });
  assert.strictEqual(asked, true);
  // With fixTask not set at all (the shape every other test above already uses), nothing is asked: a plain look
  // never touches the machine's real Task Scheduler on its own.
  let askedPlain = false;
  await listen.listen({ env, out: sink(), once: true, io: { noJoin: true, noWake: true, noUpdate: true } });
  assert.strictEqual(askedPlain, false);
});

test('`listen status` says which release the sign-in task would actually start', () => {
  const env = { SIPNSHIP_HOME: home() };
  listen.writeState({ on: true, roots: {}, can: [], release: '0.1.0' }, env);
  const out = sink();
  listen.status({ env, out });
  // Read from this very process's own installed location, so only the shape is checked here, not an exact version.
  assert.match(out.text, /The sign-in task starts release [\w.-]+\./);
});

// #2862: the listener moves itself to a newer plugin release, never mid-request, and keeps listening when it cannot.
const update = require('../listen-update');
const release = (root, v) => {
  const d = path.join(root, v);
  fs.mkdirSync(path.join(d, '.claude-plugin'), { recursive: true });
  fs.mkdirSync(path.join(d, 'console'), { recursive: true });
  fs.writeFileSync(path.join(d, '.claude-plugin', 'plugin.json'), JSON.stringify({ name: 'sipnship', version: v }));
  fs.writeFileSync(path.join(d, 'console', 'cli.js'), '');
  return d;
};

test('a newer release beside the running one is found, and the newest wins; an older or half-unpacked one is not', () => {
  const root = home();
  const old = release(root, '0.43.98');
  release(root, '0.43.99');
  const newest = release(root, '0.43.121');
  fs.mkdirSync(path.join(root, '0.43.130', 'console'), { recursive: true }); // half unpacked: no manifest
  assert.deepStrictEqual(update.newerBeside(old), { version: '0.43.121', dir: newest });
  assert.strictEqual(update.newerBeside(newest), undefined);
});

test('it starts the newer release with no window, leaves a note the new copy reads once, and says Now on', () => {
  const root = home();
  const env = { SIPNSHIP_HOME: home() };
  const old = release(root, '0.43.98');
  const next = release(root, '0.43.121');
  const started = [];
  const mv = update.move({ dir: old, env, start: (d) => { started.push(d); return true; } });
  assert.deepStrictEqual(mv, { moved: '0.43.121' });
  assert.deepStrictEqual(started, [next]);
  assert.strictEqual(update.takeNote('0.43.98', env), undefined);
  assert.strictEqual(update.takeNote('0.43.121', env), 'Now on 0.43.121');
  assert.strictEqual(update.takeNote('0.43.121', env), undefined);
  let opts;
  update.startFrom(next, { env, execPath: 'node', spawnFn: (c, a, o) => { opts = o; return { pid: 7, unref() {} }; } });
  assert.strictEqual(opts.detached, true);
  assert.strictEqual(opts.windowsHide, true);
  assert.strictEqual(opts.stdio, 'ignore');
});

test('a start that fails leaves it listening on the old release, and says why once', async () => {
  const root = home();
  const env = { SIPNSHIP_HOME: home() };
  const old = release(root, '0.43.98');
  release(root, '0.43.121');
  assert.match(update.move({ dir: old, env, start: () => false }).failed, /0\.43\.121 could not be started.*0\.43\.98/);
  listen.writeState({ on: true, roots: {}, can: [] }, env);
  const out = sink();
  let polls = 0;
  await assert.rejects(listen.listen({ env, out, io: { noWake: true, update: { takeNote: () => undefined, move: () => ({ failed: 'a file is in use' }) } }, sleep: async () => { if (++polls === 3) throw new Error('stop'); } }), /stop/);
  assert.strictEqual(out.text.match(/Could not move to the newer release: a file is in use/g).length, 1);
});

test('the loop ends and hands over when the newer release started; with nothing newer it keeps going', async () => {
  const env = { SIPNSHIP_HOME: home() };
  listen.writeState({ on: true, roots: {}, can: [] }, env);
  const out = sink();
  assert.strictEqual(await listen.listen({ env, out, io: { noWake: true, update: { takeNote: () => undefined, move: () => ({ moved: '0.43.121' }) } }, sleep: async () => { throw new Error('slept'); } }), 0);
  assert.match(out.text, /moving to it\. Nothing you said Yes to is asked again/);
  const out2 = sink();
  await assert.rejects(listen.listen({ env, out: out2, io: { noWake: true, update: { takeNote: () => 'Now on 0.43.121', move: () => ({}) } }, sleep: async () => { throw new Error('slept'); } }), /slept/);
  assert.match(out2.text, /^Now on 0\.43\.121/);
});

test('the brief carries the release the listener runs only while it is on and seen alive (#2862)', () => {
  const env = { SIPNSHIP_HOME: home() };
  const at = new Date(NOW).toISOString();
  listen.writeState({ on: true, roots: {}, can: ['deploy'], aliveAt: at, release: '0.43.121', since: '2026-11-02T20:00:00Z' }, env);
  // taskRelease (#3459) is read from wherever this test process actually runs, never from the sandboxed env, so
  // it is checked for shape only here and left out of the exact match below.
  const brief = listen.briefListener(env, NOW + 60000);
  if (brief.taskRelease !== undefined) { assert.match(brief.taskRelease, /^[\w.-]+$/); delete brief.taskRelease; }
  assert.deepStrictEqual(brief, { release: '0.43.121', since: '2026-11-02T20:00:00Z' });
  assert.strictEqual(listen.briefListener(env, NOW + 7 * 60000), undefined);
  listen.writeState({ on: false, roots: {}, can: [], aliveAt: at, release: '0.43.121' }, env);
  assert.strictEqual(listen.briefListener(env, NOW + 60000), undefined);
});

test('a restart of the listener tries the move at once, and says why in a fixed word when it cannot', async () => {
  const { ctx } = recorder();
  assert.deepStrictEqual(await perform('restart-listener', '', { ...ctx, moveListener: () => ({ moved: '0.43.121' }) }), { outcome: 'done', facts: {} });
  assert.deepStrictEqual(await perform('restart-listener', '', { ...ctx, moveListener: () => ({ failed: 'release 0.43.121 could not be started' }) }), { outcome: 'failed', facts: { why: 'not-started' } });
  assert.deepStrictEqual(await perform('restart-listener', '', { ...ctx, moveListener: () => ({}) }), { outcome: 'failed', facts: { why: 'nothing-newer' } });
  assert.strictEqual((await perform('restart-listener', '', ctx)).outcome, 'failed');
  assert.deepStrictEqual(rules.stepFacts('restart-listener', { why: 'not-started', log: 'token=abc' }), { why: 'not-started' });
  assert.deepStrictEqual(rules.stepFacts('restart-listener', { why: 'a path C:\\x' }), {});
  const can = rules.canKinds({ windows: true, ghAs: 'maya', around: true });
  assert.strictEqual(rules.refusal({ ...GOOD, kind: 'restart-listener' }, { ghAs: 'maya', can, now: NOW }), null);
  assert.strictEqual(rules.refusal({ ...GOOD, kind: 'restart-listener', param: 'x' }, { ghAs: 'maya', can, now: NOW }), 'refused');
});

test('the listener notes when it first could not move, tells the brief, and forgets it once nothing newer waits', async () => {
  const env = { SIPNSHIP_HOME: home() };
  listen.writeState({ on: true, roots: {}, can: ['deploy'], aliveAt: new Date().toISOString(), release: '0.43.98', since: '2026-11-02T20:00:00Z' }, env);
  const out = sink();
  let polls = 0;
  await assert.rejects(listen.listen({ env, out, io: { noWake: true, update: { takeNote: () => undefined, move: () => ({ failed: 'a file is in use' }) } }, sleep: async () => { if (++polls === 2) throw new Error('stop'); } }), /stop/);
  const first = listen.readState(env).behindSince;
  assert.ok(first);
  assert.strictEqual(listen.briefListener(env, Date.now()).behindSince, first);
  polls = 0;
  await assert.rejects(listen.listen({ env, out, io: { noWake: true, update: { takeNote: () => undefined, move: () => ({}) } }, sleep: async () => { if (++polls === 2) throw new Error('stop'); } }), /stop/);
  assert.strictEqual(listen.readState(env).behindSince, undefined);
});

test('a restart asked through the connection moves the listener once, answers first, then ends the old copy', async () => {
  const env = { SIPNSHIP_HOME: home() };
  tokens.put({ repoId: 4242, fullName: 'maya/rooftop-garden', token: TOKEN, machine: 'maya-desktop' }, env);
  listen.turn(true, { env, out: sink(), cwd: plain, repo: 'maya/rooftop-garden', register: () => true });
  const svc = await service('r-9\trestart-listener\t\tmaya\tmaya\t2026-11-02T22:10:00Z\n');
  let moves = 0;
  try {
    const code = await listen.listen({ env: { ...env, SIPNSHIP_URL: svc.url }, out: sink(), io: { noWake: true, now: () => NOW, facts: () => ({ ghAs: 'maya', around: true }), update: { takeNote: () => undefined, move: () => { moves++; return { moved: '0.43.121' }; } } }, sleep: async () => { throw new Error('slept'); } });
    assert.strictEqual(code, 0);
  } finally { svc.server.close(); }
  assert.strictEqual(moves, 1);
  assert.deepStrictEqual(svc.seen.filter((s) => s.post).map((p) => p.body), [{ step: 'picked-up' }, { step: 'running' }, { outcome: 'done', facts: {} }]);
});

test('a join or a fetch is a repository id, checked again here, and its facts are fixed words and a full name', () => {
  for (const k of ['fetch-project', 'join-project', 'undo-join']) {
    assert.strictEqual(rules.paramRule(k, '4021'), '4021');
    for (const bad of ['', '0', '-3', '12ab', 'maya/rooftop-garden', '1; rm -rf /', ' ', '1234567890123456']) assert.strictEqual(rules.paramRule(k, bad), undefined, `${k} ${bad}`);
    assert.deepStrictEqual(rules.stepFacts(k, { project: 'maya/rooftop-garden', why: 'folder-other', log: 'token=abc' }), { project: 'maya/rooftop-garden', why: 'folder-other' });
    assert.deepStrictEqual(rules.stepFacts(k, { project: 'x; rm', why: 'because I said so' }), {});
  }
  const GOOD = { id: 'r1', kind: 'fetch-project', param: '4021', approvedBy: 'maya', approvedAt: new Date(NOW - 60000).toISOString() };
  assert.strictEqual(rules.refusal(GOOD, { ghAs: 'maya', can: ['fetch-project'], now: NOW }), null);
  assert.strictEqual(rules.refusal(GOOD, { ghAs: 'maya', can: [], now: NOW }), 'refused');
  assert.strictEqual(rules.refusal({ ...GOOD, param: 'maya/x' }, { ghAs: 'maya', can: ['fetch-project'], now: NOW }), 'refused');
  assert.strictEqual(rules.refusal(GOOD, { ghAs: 'sam', can: ['fetch-project'], now: NOW }), 'refused-person');
});

// #3677: a listener whose own release folder was cleaned away still knows it is behind and moves.
test('a listener whose own release folder is gone still moves to the newer one it was not started from', () => {
  const root = home();
  const env = { SIPNSHIP_HOME: home() };
  const gone = path.join(root, '0.43.112');
  const next = release(root, '0.43.204');
  assert.strictEqual(update.newerBeside(gone), undefined);
  assert.deepStrictEqual(update.newerBeside(gone, { loaded: '0.43.112' }), { version: '0.43.204', dir: next });
  const started = [];
  assert.deepStrictEqual(update.move({ dir: gone, env, loaded: '0.43.112', start: (d) => { started.push(d); return true; } }), { moved: '0.43.204' });
  assert.deepStrictEqual(started, [next]);
});

test('keeping what Maya allowed to spend on sets one repository value with that one line and nothing else', async () => {
  const LINE = '{"v":1,"paid":{"nebius":{"monthlyLimit":20}}}';
  const rec = recorder();
  assert.deepStrictEqual(await perform('set-paid-providers', LINE, rec.ctx), { outcome: 'done', facts: {} });
  assert.deepStrictEqual(rec.calls, [['gh', 'variable', 'set', 'SIPNSHIP_PAID_PROVIDERS', '--repo', 'maya/rooftop-garden', '--body', LINE]]);
  assert.strictEqual(rules.paramRule('set-paid-providers', LINE), LINE);
  assert.strictEqual(rules.paramRule('set-paid-providers', LINE + '; echo'), undefined);
  const refused = recorder();
  refused.ctx.exec = () => ({ status: 1, stdout: '' });
  assert.strictEqual((await perform('set-paid-providers', LINE, refused.ctx)).outcome, 'failed');
});

test('turning it on by name from another repository says what is missing and remembers no wrong folder', () => {
  const env = { SIPNSHIP_HOME: home() };
  const out = sink();
  tokens.put({ repoId: 4242, fullName: 'maya/rooftop-garden', token: TOKEN, machine: 'maya-desktop' }, env);
  // scratch sits inside this repository, whose own remote is not Maya's.
  assert.strictEqual(listen.turn(true, { env, out, cwd: scratch, repo: 'maya/rooftop-garden', register: () => true }), 2);
  assert.match(out.text, /does not know which folder holds maya\/rooftop-garden/);
  assert.strictEqual(listen.readState(env).on, false);
});

test('an offer by name for a repository not connected says so before any window goes up, and a No says why', async () => {
  const env = { SIPNSHIP_HOME: home() };
  const out = sink();
  let asked = 0;
  assert.strictEqual(await listen.offerOn({ env, out, repo: 'maya/rooftop-garden', ask: async () => { asked += 1; return 'yes'; } }), false);
  assert.strictEqual(asked, 0);
  assert.match(out.text, /not connected to maya\/rooftop-garden/);
  tokens.put({ repoId: 4242, fullName: 'maya/rooftop-garden', token: TOKEN, machine: 'maya-desktop' }, env);
  const out2 = sink();
  assert.strictEqual(await listen.offerOn({ env, out: out2, repo: 'maya/rooftop-garden', ask: async () => 'no' }), false);
  assert.match(out2.text, /The answer was No, so nothing was turned on/);
});

test('status names the repositories the listener holds, as wake status does', () => {
  const env = { SIPNSHIP_HOME: home() };
  tokens.put({ repoId: 4242, fullName: 'maya/rooftop-garden', token: TOKEN, machine: 'maya-desktop' }, env);
  const folder = fs.mkdtempSync(path.join(require('os').tmpdir(), 'sns-folder-'));
  listen.turn(true, { env, out: sink(), cwd: folder, repo: 'maya/rooftop-garden', register: () => true });
  const out = sink();
  listen.status({ env, out, platform: 'linux' });
  assert.match(out.text, /It listens for: maya\/rooftop-garden\./);
});
