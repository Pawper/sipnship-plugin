'use strict';
require('./own-temp');
const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const os = require('os');
const path = require('path');
const acts = require('../session-acts');
const sessions = require('../sessions');
const { runSessions } = require('../run-sessions');

// What makes an open session a coordinator (specs/025-drive-wake), on Maya's
// rooftop-garden app: one case per act, and the sessions that never count.
const at = '2026-11-28T21:40:00.000Z';
const cwd = '/work/rooftop-garden';
const use = (name, input, when = at) => ({ type: 'assistant', timestamp: when, cwd, gitBranch: 'main', message: { role: 'assistant', content: [{ type: 'tool_use', name, input }] } });
const ran = (command, when) => use('Bash', { command }, when);
const marked = (entries, s = {}, who = { agent: false, own: false }) => {
  const seen = acts.tally();
  for (const e of entries) seen.add(e, sessions.issuesIn);
  const out = { branch: 'main', worktree: { name: 'rooftop-garden' }, ...s };
  acts.mark(out, seen, who);
  return out;
};
const act = (entries, s, who) => marked(entries, s, who).act;

test('planned or settled a round', () => {
  for (const script of ['plan.sh', 'publish-round.sh', 'settle-round.sh']) {
    const s = marked([ran(`sh "$CLAUDE_PLUGIN_ROOT/scripts/drive/${script}" 2>&1 | tail -5`)]);
    assert.deepStrictEqual([s.drive, s.act, s.actAt], ['open', 'planned', at], script);
  }
});

test('started or directed another session, or agents on two different issues', () => {
  assert.strictEqual(act([use('mcp__ccd_session__start_session', { prompt: 'Frost alerts' })]), 'directed');
  assert.strictEqual(act([use('mcp__ccd_session_mgmt__send_message', { message: 'Carry on' })]), 'directed');
  const agent = (n) => use('Agent', { description: `Issue #${n}`, prompt: `Task: issue #${n}` });
  assert.strictEqual(act([agent(12), agent(14)]), 'directed');
  assert.strictEqual(act([agent(12)]), undefined, 'starting one agent is not coordinating');
  assert.strictEqual(act([agent(12), agent(12)]), undefined, 'two agents on one issue are not');
});

test('released or landed a held change', () => {
  assert.strictEqual(act([ran('gh issue edit 31 --remove-label queue:hold')]), 'released');
  assert.strictEqual(act([ran('gh api -X DELETE repos/maya/rooftop-garden/issues/31/labels/queue%3Ahold')]), 'released');
  assert.strictEqual(act([ran('sh scripts/ci/merge-queue.sh --serial 31')]), 'released');
  assert.strictEqual(act([ran('sh scripts/ci/merge-queue.sh --status')]), undefined);
});

test('marked work as taken, the text in the command or in the file it names', () => {
  assert.strictEqual(act([ran('gh issue comment 12 --body "Taken by the planning session"')]), 'taken');
  assert.strictEqual(act([ran("gh api repos/{owner}/{repo}/issues/12/comments -f body='No longer taken'")]), 'taken');
  assert.strictEqual(act([ran("cat > .scratch/note.md <<'EOF'\nTaken by the planning session\nEOF\ngh issue comment 12 --body-file .scratch/note.md")]), 'taken');
  assert.strictEqual(act([use('Write', { file_path: `${cwd}/.scratch/note.md`, content: 'Taken by the planning session\n' }), ran('sh "$P/scripts/drive/comment.sh" 12 .scratch/note.md')]), 'taken');
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'sns-acts-'));
  fs.writeFileSync(path.join(dir, 'note.md'), 'Taken by the planning session\n');
  assert.strictEqual(act([ran(`gh api repos/maya/rooftop-garden/issues/12/comments -F body=@${dir.replace(/\\/g, '/')}/note.md`)]), 'taken');
  assert.strictEqual(act([ran('gh issue comment 12 --body "The frost alert is in"')]), undefined);
});

test('filed or updated two or more different issues', () => {
  assert.strictEqual(act([ran('sh scripts/issue-open.sh "Pump screen" .scratch/body.md state:ready'), ran('gh issue edit 14 --add-label state:ready')]), 'issues');
  assert.strictEqual(act([ran('gh api -X PATCH repos/maya/rooftop-garden/issues/12 -f title=Frost && gh api repos/maya/rooftop-garden/issues -f title=Pump')]), 'issues');
  assert.strictEqual(act([ran('gh issue edit 12 --add-label a; gh issue edit 12 --add-label b')]), undefined, 'one issue twice marks nobody');
  assert.strictEqual(act([ran('gh api repos/maya/rooftop-garden/issues/12; gh api repos/maya/rooftop-garden/issues/14')]), undefined, 'reading is not an act');
});

test('only what the session ran counts, never what it said, read or wrote into a file', () => {
  assert.strictEqual(act([
    { type: 'assistant', timestamp: at, message: { role: 'assistant', content: [{ type: 'text', text: 'Run sh scripts/drive/plan.sh' }] } },
    ran('cat scripts/drive/plan.sh; echo "gh issue edit 1 --remove-label queue:hold"'),
    ran("cat > .scratch/x.sh <<'EOF'\nsh scripts/drive/plan.sh\nEOF"),
    use('Read', { file_path: 'scripts/drive/plan.sh' }),
  ]), undefined);
});

test('the latest act is the one named', () => {
  const s = marked([ran('sh scripts/drive/plan.sh'), ran('gh issue comment 12 --body "Taken by me"', '2026-11-28T21:50:00.000Z')]);
  assert.deepStrictEqual([s.act, s.actAt], ['taken', '2026-11-28T21:50:00.000Z']);
});

test('an agent a round started is never marked', () => {
  const plan = [ran('sh scripts/drive/plan.sh')];
  assert.strictEqual(marked(plan, {}, { agent: true, own: false }).drive, undefined);
  assert.strictEqual(marked(plan, { startedWith: 'round' }).drive, undefined);
});

test('a builder who files one leftover is not marked, nor one who keeps issues up to date while working their own', () => {
  const leftover = [ran('sh scripts/issue-open.sh "Leftover" .scratch/body.md state:ready')];
  assert.strictEqual(marked(leftover, { branch: 'issue-12-frost' }).drive, undefined);
  const two = [...leftover, ...leftover];
  assert.strictEqual(marked(two, { branch: 'issue-12-frost' }).drive, undefined);
  assert.strictEqual(marked(two, {}, { agent: false, own: true }).drive, undefined);
  assert.strictEqual(marked([ran('sh scripts/drive/claim.sh 12 claim'), ...two]).drive, undefined, 'it claimed one');
  assert.strictEqual(marked([ran('sh scripts/drive/plan.sh'), ...two], { branch: 'issue-12-frost' }).act, 'planned', 'planning a round still counts');
});

test('a sampled session carries the act and its time, and never the command', () => {
  const home = fs.mkdtempSync(path.join(os.tmpdir(), 'sns-acts-logs-'));
  const folder = path.join(home, sessions.logFolder(cwd));
  fs.mkdirSync(folder, { recursive: true });
  const lines = [{ type: 'user', timestamp: '2026-11-28T21:00:00.000Z', cwd, gitBranch: 'main', message: { role: 'user', content: 'Manage the rounds' } }, ran('gh issue edit 31 --remove-label queue:hold')];
  fs.writeFileSync(path.join(folder, 'sess-1.jsonl'), lines.map((l) => JSON.stringify(l)).join('\n'));
  const [s] = sessions.readSessions({ root: cwd, logsDir: home, worktrees: [cwd], now: Date.parse(at) + 60000, endedFile: path.join(home, 'none'), hostFile: path.join(home, 'none'), signIn: { billing: 'plan' }, hermesDb: path.join(home, 'none') });
  assert.deepStrictEqual([s.drive, s.act, s.actAt], ['open', 'released', at]);
  assert.ok(!JSON.stringify(s).includes('queue:hold'));
});

test("a workflow run's own session stays the timed run, and nothing else it started coordinates", () => {
  const [own, other] = runSessions([{ branch: 'main', drive: 'open', act: 'planned', actAt: at }, { branch: 'frost', drive: 'open', act: 'taken', actAt: at }]);
  assert.deepStrictEqual([own.drive, own.act, own.actAt], ['timed', undefined, undefined]);
  assert.deepStrictEqual([other.drive, other.act], [undefined, undefined]);
});
