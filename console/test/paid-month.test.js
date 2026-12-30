'use strict';
require('./own-temp');
// A paid provider's month on this computer (spec 044-model-providers, #6292): the count, the one question asked before a
// paid job, and that the drive's turn stops only the paid provider. Maya's rooftop-garden app is the sample project.
const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const path = require('path');
const { monthOf, readAllowed, spentThisMonth, recordSpend, reportOf, answered, paidWhy } = require('../paid-month.js');
const { hermesTurn } = require('../../scripts/drive/hermes-turn.js');

const scratch = path.resolve(__dirname, '..', '..', '..', '.scratch');
const home = () => { fs.mkdirSync(scratch, { recursive: true }); return fs.mkdtempSync(path.join(scratch, 'sns-paid-month-')); };
const NOW = Date.parse('2026-12-08T20:00:00Z');
const LINE = fs.readFileSync(path.join(__dirname, '..', '..', 'tests', 'fixtures', 'workflow-line.txt'), 'utf8').trim();
const WATER = { number: 37, title: 'Water the herb bed on a schedule', body: 'Touches: packages/garden/src/water.ts packages/garden/test/water.test.ts\n\nIt follows the schedule Maya sets.', labels: ['state:ready'], open: true, pull: false };
const OUT = { words: "You've hit your weekly limit", resetAt: NOW + 5 * 3600000, retryAt: NOW + 3600000 };

test('the rule gives the same answer as the service on every case core keeps', () => {
  const dir = path.resolve(__dirname, '..', '..', '..', 'packages', 'core', 'test', 'fixtures', 'model-providers');
  const files = fs.readdirSync(dir).filter((f) => f.endsWith('.json'));
  assert.ok(files.length > 0);
  for (const f of files) {
    const fx = JSON.parse(fs.readFileSync(path.join(dir, f), 'utf8'));
    const why = paidWhy(fx.provider, fx.allowed, fx.spent);
    assert.strictEqual(why === '', fx.expect.use, f);
    if (!fx.expect.use) assert.strictEqual(why.toLowerCase(), fx.expect.why.toLowerCase(), f);
  }
});

test('spending is counted by month and provider, a job with no known cost counts as the most one job, and a new month starts at nothing', () => {
  const file = path.join(home(), 'spend.json');
  assert.strictEqual(spentThisMonth(file, 'nebius', NOW), 0);
  recordSpend(file, 'nebius', 0.25, NOW);
  recordSpend(file, 'nebius', null, NOW);
  assert.strictEqual(spentThisMonth(file, 'nebius', NOW), 1.25);
  assert.strictEqual(recordSpend(file, 'local', 3, NOW), 0, 'a local job adds nothing');
  assert.strictEqual(spentThisMonth(file, 'openrouter', NOW), 0);
  assert.strictEqual(spentThisMonth(file, 'nebius', NOW + 40 * 86400000), 0);
  assert.strictEqual(monthOf(new Date(2026, 11, 8).getTime()), '2026-12');
});

test('what Maya allowed is read only from the one shape', () => {
  assert.deepStrictEqual(readAllowed('{"v":1,"paid":{"nebius":{"monthlyLimit":20},"claude":{"monthlyLimit":5}}}'), { nebius: { monthlyLimit: 20 } });
  for (const bad of ['', 'x', '[]', '{"nebius":{"monthlyLimit":20}}', LINE]) assert.strictEqual(readAllowed(bad), undefined);
  assert.deepStrictEqual(readAllowed('{"v":1,"paid":{}}'), {});
});

test("the month counts every computer's jobs, and a job the project has not taken is sent until it is", () => {
  const file = path.join(home(), 'spend.json');
  recordSpend(file, 'nebius', 0.5, NOW, 37);
  const report = reportOf(file, NOW);
  assert.strictEqual(report.month, monthOf(NOW));
  assert.deepStrictEqual(report.entries.map((e) => [e.provider, e.cost, e.job]), [['nebius', 0.5, 37]]);
  assert.strictEqual(answered(file, report, 'no answer'), false);
  assert.strictEqual(reportOf(file, NOW).entries[0].id, report.entries[0].id, 'the same job under the same name, so it counts once');
  assert.strictEqual(answered(file, report, JSON.stringify({ month: report.month, spent: { nebius: 12 } })), true);
  assert.deepStrictEqual(reportOf(file, NOW).entries, []);
  assert.strictEqual(spentThisMonth(file, 'nebius', NOW), 12, 'what another computer spent counts here');
  recordSpend(file, 'nebius', 0.25, NOW);
  assert.strictEqual(spentThisMonth(file, 'nebius', NOW), 12.25, 'with what the project has not taken yet');
  assert.strictEqual(spentThisMonth(file, 'nebius', NOW + 40 * 86400000), 0);
});

test('a drive asks the project for the month before a paid job, and another computer\'s spending stops it', async () => {
  const root = home();
  const file = path.join(root, '.scratch', 'drive', 'paid-spending.json');
  const w = world(root, {
    allowed: () => ({ nebius: { monthlyLimit: 20 } }),
    paidSync: () => { const report = reportOf(file, NOW); return answered(file, report, JSON.stringify({ month: report.month, spent: { nebius: 19.5 } })); },
  });
  const h = await hermesTurn(root, { usage: OUT }, w.d);
  assert.match(h.outcome, /this month's Nebius limit is reached/);
  assert.deepStrictEqual(w.rounds, []);
});

function world(root, extra) {
  const w = { rounds: [], spent: [] };
  w.d = {
    readLine: () => LINE, now: () => NOW, machine: () => 'free', approved: () => [37], sent: () => [], readIssue: () => WATER, comments: () => [], postNote: () => {},
    lane: () => 90, claim: () => 'tok', release: () => {}, sweep: () => [], stop: () => {}, keepCopy: () => false, paidSync: () => false,
    runRound: async (r, n, o) => { w.rounds.push(o.choice.provider); return { done: true, started: true, cost: 0.3, sentence: 'Opened the change.', copy: '/c' }; },
    ...extra,
  };
  return w;
}

test('a month near the limit stops the paid job, says why, and starts nothing', async () => {
  const root = home();
  recordSpend(path.join(root, '.scratch', 'drive', 'paid-spending.json'), 'nebius', 19.5, NOW);
  const w = world(root, { allowed: () => ({ nebius: { monthlyLimit: 20 } }) });
  const h = await hermesTurn(root, { usage: OUT }, w.d);
  assert.strictEqual(h.handled, true);
  assert.match(h.outcome, /this month's Nebius limit is reached/);
  assert.deepStrictEqual(w.rounds, []);
});

test('a provider Maya did not allow is not used even with a key on the computer', async () => {
  const root = home();
  const w = world(root, { allowed: () => ({}) });
  const h = await hermesTurn(root, { usage: OUT }, w.d);
  assert.match(h.outcome, /Nebius is not allowed yet/);
  assert.deepStrictEqual(w.rounds, []);
});

test('a project copy that already names a paid model spends nothing while no allowance is kept', async () => {
  const root = home();
  const w = world(root, { allowed: () => undefined });
  const h = await hermesTurn(root, { usage: OUT }, w.d);
  assert.strictEqual(h.handled, true);
  assert.match(h.outcome, /Nebius is not allowed yet/);
  assert.deepStrictEqual(w.rounds, []);
});

test('an allowed month with room runs the job and counts what it cost', async () => {
  const root = home();
  const w = world(root, { allowed: () => ({ nebius: { monthlyLimit: 20 } }) });
  const h = await hermesTurn(root, { usage: OUT }, w.d);
  assert.strictEqual(h.handled, true);
  assert.deepStrictEqual(w.rounds, ['nebius']);
  assert.strictEqual(spentThisMonth(path.join(root, '.scratch', 'drive', 'paid-spending.json'), 'nebius', NOW), 0.3);
});

test('the line kept for the computer is read back, and anything but that exact form is refused', () => {
  const { paidParam } = require('../paid-month.js');
  const line = '{"v":1,"paid":{"nebius":{"monthlyLimit":20}}}';
  assert.strictEqual(paidParam(line), line);
  assert.deepStrictEqual(readAllowed(line), { nebius: { monthlyLimit: 20 } });
  assert.strictEqual(paidParam('{"v":1,"paid":{}}'), '{"v":1,"paid":{}}');
  for (const bad of ['', 'rm -rf /', line + '; echo', '{"v":1,"paid":{"anthropic":{"monthlyLimit":20}}}', '{"v":1,"paid":{"nebius":{"monthlyLimit":0.5}}}', '{"v":1,"paid":{"nebius":{"monthlyLimit":20,"key":"x"}}}', '{"v":1,"paid":{},"x":1}', '{"v":2,"paid":{}}']) assert.strictEqual(paidParam(bad), undefined);
});

// The real reader and writer of the project's copy, with only the `gh` program stood in: it answers as GitHub does and writes down what was sent.
function github(root, { kept }) {
  const script = path.join(root, 'gh.js');
  const sent = path.join(root, 'sent.json');
  fs.writeFileSync(script, `
const args = process.argv.slice(2);
if (args.includes('PATCH')) require('fs').writeFileSync(${JSON.stringify(sent)}, JSON.stringify(args));
else if (args[1].endsWith('SIPNSHIP_WORKFLOW_MODELS')) process.stdout.write(${JSON.stringify(LINE)});
else ${kept === 'none' ? "{ process.stderr.write('gh: Not Found (HTTP 404)'); process.exit(1); }" : kept === 'unread' ? "{ process.stderr.write('gh: Server Error (HTTP 502)'); process.exit(1); }" : "process.stdout.write('{}');"}
`);
  return { program: { command: process.execPath, prefix: [script] }, sent: () => (fs.existsSync(sent) ? JSON.parse(fs.readFileSync(sent, 'utf8')) : null) };
}

test("a project copy that names a paid model is rewritten without it only when GitHub says no allowance was ever kept", () => {
  const program = require('../../scripts/drive/gh-program.js');
  const { real } = require('../../scripts/drive/hermes-turn.js');
  const { unpaidLine } = require('../paid-month.js');
  for (const kept of ['none', 'some', 'unread']) {
    const root = home();
    const stand = github(root, { kept });
    const old = program.use(stand.program);
    try {
      assert.strictEqual(real.keepCopy(root), kept === 'none', kept);
    } finally { program.use(old); }
    if (kept !== 'none') { assert.strictEqual(stand.sent(), null, kept); continue; }
    const value = stand.sent().find((a) => a.startsWith('value=')).slice(6);
    assert.strictEqual(value, unpaidLine(LINE));
    assert.ok(!value.includes('nebius'));
  }
});

test("a drive's turn asks for the copy to be rewritten only when it names a paid model", async () => {
  for (const [line, times] of [[LINE, 1], [require('../paid-month.js').unpaidLine(LINE), 0]]) {
    let asked = 0;
    const w = world(home(), { readLine: () => line, allowed: () => undefined, keepCopy: () => { asked += 1; return true; } });
    await hermesTurn(home(), {}, w.d);
    assert.strictEqual(asked, times);
  }
});
