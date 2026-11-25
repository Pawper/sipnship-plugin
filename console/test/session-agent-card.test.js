'use strict';
const test = require('node:test');
const assert = require('node:assert');
const sessions = require('../sessions');

test('a number the brief says to leave alone is not the agent\'s work', () => {
  const brief = 'Rework the watering reminders (#1774, #1752).\nLeave #1749 alone; it is another agent\'s.\nDo not touch #1500.';
  assert.deepStrictEqual(sessions.issuesIn(brief), [1774, 1752]);
});

test('a session card names the issues its branch works, every one of a bundle, not only the first (#2723)', () => {
  assert.deepStrictEqual(sessions.issuesInBranch('issue-214-215-220-231'), [214, 215, 220, 231]);
  assert.deepStrictEqual(sessions.issuesInBranch('issue-214-215-watering'), [214, 215]);
  // One issue, a bare number and no issue at all read as they always did.
  assert.deepStrictEqual(sessions.issuesInBranch('issue-214-watering'), [214]);
  assert.deepStrictEqual(sessions.issuesInBranch('214-watering'), [214]);
  assert.deepStrictEqual(sessions.issuesInBranch('frost-alerts-208'), [208]);
  assert.deepStrictEqual(sessions.issuesInBranch('batch-2026-11-25-000202'), []);
  assert.deepStrictEqual(sessions.issuesInBranch('worktree-agent-a5e249'), []);
});

test('so the card shows what it works, never a number its brief only mentioned (#2723)', () => {
  // The brief for a bundle of the rooftop garden's work says where the work came from; the branch is what the session works.
  const brief = 'Finish the watering reminders (#214, #215, #220), left from #180 and #176.';
  const log = [
    { type: 'user', timestamp: '2026-11-25T00:10:00Z', gitBranch: 'issue-214-215-220', cwd: '/w/rooftop-garden/issue-214-215-220', message: { content: brief } },
    { type: 'assistant', timestamp: '2026-11-25T00:11:00Z', message: { model: 'claude-opus-5', content: [{ type: 'text', text: 'Checking the rain gauge' }] } },
  ].map((e) => JSON.stringify(e)).join('\n');
  const s = sessions.readSession(log, 'a5e249');
  const worked = sessions.issuesInBranch(s.branch);
  assert.deepStrictEqual(worked, [214, 215, 220]);
  for (const only of [180, 176]) assert.ok(!worked.includes(only), `#${only} was only mentioned`);
});

test('the issues its pull request closes still come first', () => {
  assert.deepStrictEqual(sessions.issuesIn('Closes #12. Also see #9, and hands off #7.'), [12]);
});

test('an agent with no worktree of its own is on the branch it pushed, from the folder it pushed from', () => {
  const got = sessions.pushedIn('git -C /work/rooftop-garden/worktrees/frost push -u origin issue-12-frost');
  assert.deepStrictEqual(got, { branch: 'issue-12-frost', tree: '/work/rooftop-garden/worktrees/frost' });
  assert.strictEqual(sessions.pushedIn('git push origin main'), undefined);
});

test('a redirect on a push command is never taken for the branch', () => {
  const got = sessions.pushedIn('git -C /work/rooftop-garden/worktrees/frost push -u origin issue-12-frost 2>&1');
  assert.deepStrictEqual(got, { branch: 'issue-12-frost', tree: '/work/rooftop-garden/worktrees/frost' });
  assert.strictEqual(sessions.pushedIn('git push -u origin HEAD 2>&1'), undefined);
  assert.deepStrictEqual(sessions.pushedIn('git push origin frost >> push.log'), { branch: 'frost', tree: undefined });
  assert.strictEqual(sessions.pushedIn('git push origin 2>&1 >/dev/null'), undefined);
});

test('a redirect glued to the branch, or written as &>, is never taken for it (#2670)', () => {
  assert.deepStrictEqual(sessions.pushedIn('git push origin issue-12-frost>&2'), { branch: 'issue-12-frost', tree: undefined });
  assert.deepStrictEqual(sessions.pushedIn('git push origin frost &> push.log'), { branch: 'frost', tree: undefined });
  assert.deepStrictEqual(sessions.pushedIn('git push origin frost 2>&1 | tail -3'), { branch: 'frost', tree: undefined });
});

test('the branch is read from git in the folder, and left out when git cannot read it (#2670)', () => {
  const fs = require('fs');
  const os = require('os');
  const path = require('path');
  const { execFileSync } = require('child_process');
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'branch-in-'));
  try {
    const git = (...a) => execFileSync('git', ['-C', dir, ...a], { stdio: 'ignore' });
    git('init', '-q');
    git('checkout', '-q', '-b', 'issue-12-frost');
    assert.strictEqual(sessions.branchIn(dir), 'issue-12-frost');
    assert.strictEqual(sessions.branchIn(path.join(dir, 'missing')), undefined);
    assert.strictEqual(sessions.branchIn(undefined), undefined);
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});
