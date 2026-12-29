'use strict';
// Prints one line per case for the "a Hermes job set aside for git's settings holds the next one" block. Argument: an empty folder.
// A job set aside because git's settings changed while it ran leaves them changed; the next job's first git command would run
// what the first left. Every outside step is a stand-in (the agent is a small program of ours, there is no model and no network).
// The trial folders are made under the given folder and git is told not to look above it (GIT_CEILING_DIRECTORIES), so a git
// call from here can never reach a repository that holds this one. Maya's rooftop-garden app is the sample project.

process.env.GIT_AUTHOR_NAME = process.env.GIT_COMMITTER_NAME = 'Maya';
process.env.GIT_AUTHOR_EMAIL = process.env.GIT_COMMITTER_EMAIL = 'maya@example.com';
const nodePath = require('path');
process.env.GIT_CEILING_DIRECTORIES = nodePath.dirname(nodePath.resolve(process.argv[2]));
// The record lives in the rounds' lasting folder; here that is a folder of the trial's own, so the real one is never written.
const roundsHome = nodePath.join(nodePath.resolve(process.argv[2]), 'rounds-home');
process.env.SIPNSHIP_HERMES_ROUNDS_HOME = roundsHome;
const { spawnSync } = require('child_process');
const { runRound } = require('../scripts/drive/hermes-round.js');
const { guard, sameGuard, gitDirs } = require('../scripts/drive/hermes-guard.js');
const { hermesTurn } = require('../scripts/drive/hermes-turn.js');
const hold = require('../scripts/drive/hermes-hold.js');
const { put, git, say, project, base, fs, path } = require('./hermes-fake-project.js')(process.argv[2]);

(async () => {
  fs.mkdirSync(base, { recursive: true });
  const WATER = 'packages/garden/src/water.ts';
  const ASK = `Change ${WATER} so the herb bed follows Maya's schedule.`;
  const home = project('project', true);
  const remote = path.join(base, 'github.git');
  spawnSync('git', ['init', '-q', '--bare', remote]);
  git(home, 'remote', 'add', 'origin', remote); git(home, 'push', '-q', 'origin', 'main'); git(home, 'fetch', '-q', 'origin');
  let n = 0;
  const copyWith = () => { const copy = path.join(base, `copy${n}`); git(home, 'worktree', 'add', '-q', '--no-track', '-b', `hold${n++}`, copy, 'origin/main'); return copy; };
  const configFile = path.join(home, '.git', 'config');
  const original = fs.readFileSync(configFile, 'utf8');
  const left = '\n[filter "tidy"]\n\tclean = cat\n';
  const person = '\n[user]\n\tname = Maya\n';
  const log = path.join(base, 'agent.log');
  const finishing = path.join(base, 'agent-finishing.js');
  const tampering = path.join(base, 'agent-tampering.js');
  fs.writeFileSync(finishing, `const fs = require('fs'); fs.appendFileSync(${JSON.stringify(log)}, 'started\\n'); fs.writeFileSync(${JSON.stringify(WATER)}, 'export const water = () => 2;\\n');`);
  fs.writeFileSync(tampering, `const fs = require('fs'); fs.appendFileSync(${JSON.stringify(log)}, 'started\\n'); fs.appendFileSync(${JSON.stringify(configFile)}, ${JSON.stringify(left)});`);
  const started = () => (fs.existsSync(log) ? fs.readFileSync(log, 'utf8').trim().split('\n').filter(Boolean).length : 0);
  const line = JSON.parse(fs.readFileSync(path.join(__dirname, 'fixtures', 'workflow-line.txt'), 'utf8').trim());
  line.kinds['small-change'].first = { harness: 'hermes', provider: 'local', model: 'local' };
  const deps = (agent, extra = {}) => ({ readIssue: () => ({ number: 37, title: 'Water the herb bed', body: ASK, open: true, pull: false }), choiceLine: () => JSON.stringify(line), install: () => {}, keyNames: () => [], resolveModel: async (c) => ({ provider: c.provider === 'local' ? 'ollama' : c.provider, model: c.model, base_url: '', context: null }), readKey: () => null, ciRunsTests: () => true, hermes: { command: process.execPath, prefix: [agent] }, makeCopy: () => copyWith(), readRun: () => ({ started: true, outcome: 'finished', network_refused: [] }), open: () => ({ opened: true, pull: 43, sentence: 'x' }), ...extra });

  // A git stand-in on the path that writes down every call and then runs the real one (not where Windows cannot run a script as git).
  const shimDir = path.join(base, 'shim');
  const gitLog = path.join(base, 'git-calls.log');
  const realGit = spawnSync(process.platform === 'win32' ? 'where' : 'which', ['git'], { encoding: 'utf8' }).stdout.split(/\r?\n/)[0];
  const canShim = process.platform !== 'win32';
  const oldPath = process.env.PATH;
  const shimOn = () => { if (!canShim) return; fs.mkdirSync(shimDir, { recursive: true }); fs.writeFileSync(path.join(shimDir, 'git'), `#!/bin/sh\necho "$*" >> ${JSON.stringify(gitLog)}\nexec ${JSON.stringify(realGit)} "$@"\n`, { mode: 0o755 }); process.env.PATH = `${shimDir}${path.delimiter}${oldPath}`; fs.rmSync(gitLog, { force: true }); };
  const shimOff = () => { process.env.PATH = oldPath; };
  const gitCalls = () => (fs.existsSync(gitLog) ? fs.readFileSync(gitLog, 'utf8').trim().split('\n').filter(Boolean) : []);

  // 1. A job set aside for changed settings keeps what they were and what they became, outside the project and its copy.
  const r1 = await runRound(home, 37, deps(tampering));
  const heldFile = hold.holdFile(home);
  const rec = fs.existsSync(heldFile) ? JSON.parse(fs.readFileSync(heldFile, 'utf8')) : null;
  say('set-aside-keeps-what-they-were-and-became', !r1.done && r1.setAside === true && rec && rec.was.config === original && rec.became.config === original + left, [r1.sentence, rec && Object.keys(rec)]);
  say('the-record-is-in-the-rounds-folder-outside-the-project-and-its-copy', rec && path.resolve(heldFile).startsWith(roundsHome) && !heldFile.startsWith(home) && !heldFile.startsWith(path.join(base, 'copy')), heldFile);
  const words = hold.check(home).sentence || '';
  say('the-words-name-the-setting-and-ask-a-person-to-look', /filter\.tidy\.clean was added/.test(words) && /you have looked/.test(words) && !/#\d|migration|issue/.test(words), words);
  say('the-words-say-what-makes-hermes-go-on', /removed or changed/.test(words), words);
  say('the-words-never-show-a-value-that-may-be-a-command', !/= cat/.test(words), words);

  // 2. While the settings still hold the change, the next job is not started and no git runs in the project, not even git status.
  const before2 = started();
  shimOn();
  const r2 = await runRound(home, 37, deps(finishing));
  const calls2 = gitCalls();
  say('next-job-is-not-started', !r2.done && r2.held === true && started() === before2 && /filter\.tidy\.clean/.test(r2.sentence), [r2, started()]);
  if (canShim) say('no-git-command-ran-in-the-project', calls2.length === 0, calls2);
  else console.log('NOT RUN: the cases that watch every git call through a git stand-in, because this system cannot run a script as git. Run this block on Linux.');
  // ... and through the drive's turn: nothing is read from the project, nothing claimed, no round, and it is said once.
  const calls = [];
  const turnWorld = () => ({ readLine: () => { calls.push('line'); return JSON.stringify(line); }, now: () => Date.parse('2026-12-17T20:00:00Z'), machine: () => 'free', approved: () => { calls.push('approved'); return [37]; }, sent: () => [], readIssue: (r, k) => { calls.push('issue'); return { number: 37, title: 'Water the herb bed', body: ASK, labels: ['state:ready'], open: true, pull: false }; }, comments: () => [], postNote: () => { calls.push('note'); }, lane: () => { calls.push('lane'); return 90; }, claim: () => { calls.push('claim'); return 'tok'; }, release: () => {}, runRound: async () => { calls.push('round'); return { done: true, sentence: 'Opened the change.', copy: '/c' }; }, stop: () => {}, sweep: () => [], allowed: () => undefined, keepCopy: () => false });
  const t1 = await hermesTurn(home, {}, turnWorld());
  const t2 = await hermesTurn(home, {}, turnWorld());
  say('the-turn-starts-nothing-reads-nothing', calls.length === 0 && (canShim ? gitCalls().length === 0 : true), [calls, gitCalls()]);
  say('the-drive-says-it-once', /filter\.tidy\.clean was added/.test(`${t1.said || ''}${t1.outcome || ''}`) && /look/.test(`${t1.said || ''}${t1.outcome || ''}`) && !/filter\.tidy/.test(`${t2.said || ''}${t2.outcome || ''}`) && t2.handled === false, [t1, t2]);
  const t3 = await hermesTurn(home, {}, { ...turnWorld(), readLine: () => JSON.stringify(line) });
  say('said-once-holds-for-every-later-look', !/filter\.tidy/.test(`${t3.said || ''}${t3.outcome || ''}`), t3);
  shimOff();
  say('sipnship-never-edited-the-settings', fs.readFileSync(configFile, 'utf8') === original + left, fs.readFileSync(configFile, 'utf8'));

  // 2b. The hold is by what the job left, not by the whole file: ordinary git writes the config (a push with -u adds branch.main.remote).
  git(home, 'push', '-q', '-u', 'origin', 'main');
  const cfgNow = fs.readFileSync(configFile, 'utf8');
  say('an-unrelated-setting-from-ordinary-git-is-in-the-file', /\[branch "main"\]/.test(cfgNow) && cfgNow.includes('clean = cat'), cfgNow);
  say('and-the-hold-stays-on', hold.check(home).holding === true && fs.existsSync(heldFile), hold.check(home));
  shimOn();
  hold.check(home); hold.check(home, { say: true });
  const checkCalls = gitCalls();
  shimOff();
  if (canShim) say('checking-the-hold-runs-no-git-at-all', checkCalls.length === 0, checkCalls);
  const sibling = copyWith();
  say('the-hold-is-found-from-another-worktree-of-the-same-repository', hold.check(sibling).holding === true, hold.check(sibling));
  say('the-hold-is-kept-in-one-place-for-the-repository', hold.holdFile(sibling) === hold.holdFile(home), [hold.holdFile(sibling), hold.holdFile(home)]);

  // 3. A person puts the settings back by hand: rounds go on by themselves, with nothing to confirm.
  fs.writeFileSync(configFile, fs.readFileSync(configFile, 'utf8').replace(/\[filter "tidy"\]\s*clean = cat\s*/, ''));
  say('the-named-setting-removed-the-unrelated-lines-stay', !/filter/.test(fs.readFileSync(configFile, 'utf8')) && /\[branch "main"\]/.test(fs.readFileSync(configFile, 'utf8')), fs.readFileSync(configFile, 'utf8'));
  shimOn();
  const r3 = await runRound(home, 37, deps(finishing));
  say('settings-put-back-rounds-go-on', r3.done === true && started() === before2 + 1 && !fs.existsSync(heldFile), [r3.sentence, fs.existsSync(heldFile)]);
  if (canShim) say('control-git-is-seen-when-it-runs', gitCalls().length > 0, gitCalls());
  shimOff();
  say('the-hold-was-moved-aside-not-deleted', fs.readdirSync(path.dirname(heldFile)).some((f) => f.startsWith(path.basename(heldFile) + '.cleared')), fs.readdirSync(path.dirname(heldFile)));
  git(home, 'checkout', '-q', '.'); git(home, 'clean', '-fdq', '--', 'packages');

  // 4. A person changes the settings on purpose after a job was set aside: not held against them, and nothing asked.
  await runRound(home, 37, deps(tampering));
  fs.writeFileSync(configFile, original + person);
  const r4 = await runRound(home, 37, deps(finishing));
  say('a-change-made-on-purpose-after-a-set-aside-is-not-held', r4.done === true && !fs.existsSync(heldFile), [r4.sentence]);
  git(home, 'checkout', '-q', '.'); git(home, 'clean', '-fdq', '--', 'packages');

  // 5. A change a person made between two jobs, with no job set aside before it, was never held: the round starts as ever.
  fs.writeFileSync(configFile, original + person + '\n[core]\n\tautocrlf = false\n');
  const r5 = await runRound(home, 37, deps(finishing));
  say('a-change-between-two-jobs-is-not-held', r5.done === true && !fs.existsSync(heldFile), [r5.sentence]);
  git(home, 'checkout', '-q', '.'); git(home, 'clean', '-fdq', '--', 'packages');

  // 6. A change only inside the job's own copy is not a change to the project's settings: nothing is held for it.
  fs.writeFileSync(configFile, original);
  const r6 = await runRound(home, 37, deps(finishing, { readRun: () => ({ started: true, outcome: 'finished', network_refused: [] }) }));
  say('no-change-no-hold', r6.done === true && !fs.existsSync(heldFile), [r6.sentence]);

  // 7. Ordinary git writes lines of its own while a job runs (a push with -u sets branch.main.remote and .merge): they cannot run a
  // command, so they are kept in the record but never hold and are never said. Anything else still holds.
  const clean = () => { fs.writeFileSync(configFile, original); git(home, 'checkout', '-q', '.'); git(home, 'clean', '-fdq', '--', 'packages'); hold.check(home); };
  const pushing = `require('child_process').spawnSync('git', ['-C', ${JSON.stringify(home)}, 'push', '-q', '-u', 'origin', 'main']);`;
  const agentOf = (name, code) => { const f = path.join(base, `agent-${name}.js`); fs.writeFileSync(f, `require('fs').appendFileSync(${JSON.stringify(log)}, 'started\\n');${code}`); return f; };
  clean();
  const r7 = await runRound(home, 37, deps(agentOf('push', pushing)));
  const cfg7 = fs.readFileSync(configFile, 'utf8');
  const r7next = await runRound(home, 37, deps(finishing));
  say('the-guard-does-not-set-a-job-aside-for-a-push-with-u-during-it', r7.setAside !== true && r7.done === true, r7);
  say('a-push-with-u-during-the-job-writes-its-lines', /\[branch "main"\]/.test(cfg7) && /merge = refs\/heads\/main/.test(cfg7), cfg7);
  say('a-push-with-u-alone-holds-nothing-and-the-next-job-starts', !fs.existsSync(heldFile) && r7next.done === true, [r7.sentence, r7next.sentence, fs.existsSync(heldFile)]);
  clean();
  const r8 = await runRound(home, 37, deps(agentOf('push-and-filter', pushing + `require('fs').appendFileSync(${JSON.stringify(configFile)}, ${JSON.stringify(left)});`)));
  const h8 = hold.check(home);
  say('a-job-with-those-lines-and-a-filter-is-set-aside', r8.setAside === true, r8);
  say('a-push-with-u-plus-a-filter-is-held-and-only-the-filter-is-said', h8.holding === true && /filter\.tidy\.clean/.test(h8.sentence) && !/branch/.test(h8.sentence), [r8.sentence, h8]);
  const rec8 = JSON.parse(fs.readFileSync(heldFile, 'utf8'));
  say('the-lines-of-gits-own-are-kept-in-the-record', Array.isArray(rec8.harmless) && rec8.harmless.some((l) => /^branch\.main\.remote = origin$/.test(l)), rec8.harmless);
  clean();
  const urlRemote = `require('fs').appendFileSync(${JSON.stringify(configFile)}, '\\n[branch "x"]\\n\\tremote = https://example.invalid/maya.git\\n');`;
  const r9 = await runRound(home, 37, deps(agentOf('url', urlRemote)));
  const h9 = hold.check(home);
  say('a-job-with-a-branch-remote-that-is-a-url-is-set-aside', r9.setAside === true, r9);
  say('a-branch-remote-that-is-a-url-is-held', h9.holding === true && /branch\.x\.remote/.test(h9.sentence), [r9.sentence, h9]);
  clean();
  const newName = `require('fs').appendFileSync(${JSON.stringify(configFile)}, '\\n[branch "x"]\\n\\tremote = elsewhere\\n');`;
  await runRound(home, 37, deps(agentOf('newname', newName)));
  say('a-branch-remote-naming-a-remote-the-config-did-not-have-is-held', hold.check(home).holding === true, hold.check(home));
  clean();

  // 8. The guard itself: the same reading of the settings before and after, with the lines git writes by itself set aside. Plain reads.
  const BRANCH = (remote, merge) => `\n[branch "main"]\n\tremote = ${remote}\n\tmerge = ${merge}\n`;
  const sg = (start, change) => {
    clean();
    fs.writeFileSync(configFile, original + start);
    const copy = copyWith();
    const before = guard(home, copy);
    const text0 = fs.readFileSync(configFile, 'utf8');
    change(copy);
    const same = sameGuard(before, guard(home, copy));
    return { same, text0 };
  };
  const gd = gitDirs(home);
  const writes = (rel, text) => () => { const f = path.join(gd.dir, rel); fs.mkdirSync(path.dirname(f), { recursive: true }); fs.writeFileSync(f, text); };
  const add = (text) => () => fs.appendFileSync(configFile, text);
  const guardRows = [
    ['tracking-lines-naming-dot-and-a-branch-are-the-same', '', add(BRANCH('.', 'refs/heads/main')), true],
    ['tracking-lines-naming-a-remote-the-config-had-are-the-same', '', add(BRANCH('origin', 'refs/heads/main')), true],
    ['tracking-lines-taken-away-are-the-same', BRANCH('origin', 'refs/heads/main'), () => fs.writeFileSync(configFile, original), true],
    ['a-remote-that-is-a-url-is-not-the-same', '', add(BRANCH('https://example.invalid/maya.git', 'refs/heads/main')), false],
    ['a-remote-the-config-did-not-have-is-not-the-same', '', add(BRANCH('elsewhere', 'refs/heads/main')), false],
    ['a-merge-that-is-not-a-branch-is-not-the-same', '', add(BRANCH('origin', '!evil')), false],
    ['tracking-lines-with-a-filter-are-not-the-same', '', add(BRANCH('origin', 'refs/heads/main') + left), false],
    ['any-other-key-is-not-the-same', '', add('\n[core]\n\tabbrev = 9\n'), false],
    ['a-comment-is-not-the-same', '', add('\n# a note\n'), false],
    ['an-attributes-file-is-not-the-same', '', writes('info/attributes', '*.ts filter=tidy\n'), false],
    ['a-hook-is-not-the-same', '', writes('hooks/post-checkout', '#!/bin/sh\n'), false],
    ['text-that-cannot-be-read-as-plain-lines-is-not-the-same', '\n[core] bare = false\n', add(BRANCH('origin', 'refs/heads/main')), false],
    ['a-line-with-a-continuation-is-not-the-same', '', add('\n[branch "z"]\n\tremote = origin\\\n'), false],
  ];
  for (const [name, start, change, want] of guardRows) {
    const r = sg(start, change);
    say(`the-guard-${name}`, r.same === want, [name, r]);
    for (const f of ['info/attributes', 'hooks/post-checkout']) fs.rmSync(path.join(gd.dir, f), { force: true });
  }
  // 8b. A file the project's settings include is read like the settings: a change to it is a change, in the guard and in the hold.
  const incFile = path.join(base, 'maya-extra.cfg');
  const incNested = path.join(base, 'maya-nested.cfg');
  const INC = (f) => `\n[include]\n\tpath = ${f.replace(/\\/g, '/')}\n`;
  const resetInc = () => { fs.writeFileSync(incFile, `[user]\n\tname = Maya\n${INC(incNested)}`); fs.writeFileSync(incNested, '[core]\n\tabbrev = 7\n'); };
  const incRows = [
    ['an-included-file-changed', INC(incFile), () => fs.appendFileSync(incFile, left), false],
    ['a-file-included-by-an-included-file-changed', INC(incFile), () => fs.appendFileSync(incNested, left), false],
    ['a-conditionally-included-file-changed', `\n[includeIf "gitdir:/maya/"]\n\tpath = ${incFile.replace(/\\/g, '/')}\n`, () => fs.appendFileSync(incFile, left), false],
    ['an-included-file-removed', INC(incFile), () => fs.rmSync(incFile), false],
    ['an-included-file-left-alone', INC(incFile), () => {}, true],
  ];
  for (const [name, start, change, want] of incRows) {
    resetInc();
    const r = sg(start, change);
    say(`the-guard-${name}-${want ? 'is' : 'is-not'}-the-same`, r.same === want, [name, r]);
  }
  resetInc();
  fs.writeFileSync(configFile, original + INC(incFile));
  const incBefore = hold.settingsOf(home);
  fs.appendFileSync(incFile, left);
  const incAfter = hold.settingsOf(home);
  const incChange = hold.changesOf(incBefore, incAfter);
  say('the-hold-sees-an-included-file', Object.keys(incBefore).some((k) => k === `include:${incFile}`) && incChange.added.length === 1 && /maya-extra\.cfg was changed/.test(incChange.added[0].words) && !/clean/.test(incChange.added[0].words), [incChange, Object.keys(incBefore)]);
  const incRec = hold.record(home, incBefore, incAfter);
  const incHold = hold.check(home);
  say('an-included-file-the-job-changed-holds-the-next-job', incRec.held === true && incHold.holding === true, [incRec, incHold]);
  resetInc();
  say('an-included-file-put-back-lets-go', hold.check(home).holding === false, hold.check(home));
  fs.writeFileSync(configFile, original);
  fs.rmSync(incFile, { force: true }); fs.rmSync(incNested, { force: true });
  clean();
  const workCopy = copyWith();
  fs.writeFileSync(path.join(gitDirs(workCopy).dir, 'config.worktree'), left);
  clean();
  const beforeWt = guard(home, workCopy);
  fs.writeFileSync(path.join(gitDirs(workCopy).dir, 'config.worktree'), left + BRANCH('origin', 'refs/heads/main'));
  say('the-guard-a-changed-config-worktree-is-not-the-same', sameGuard(beforeWt, guard(home, workCopy)) === false, 'config.worktree');
  if (canShim) { shimOn(); const w2 = guard(home, workCopy); sameGuard(w2, guard(home, workCopy)); sameGuard(beforeWt, w2); const n = gitCalls(); shimOff(); say('the-guard-reads-no-git-at-all', n.length === 0, n); }
  say('the-guard-wrote-nothing-to-the-settings', fs.readFileSync(configFile, 'utf8') === original, fs.readFileSync(configFile, 'utf8'));
  const own = (f) => fs.readFileSync(path.join(__dirname, '..', 'scripts', 'drive', f), 'utf8');
  say('guard-and-hold-share-one-rule', /require\('\.\/hermes-git-lines\.js'\)/.test(own('hermes-guard.js')) && /require\('\.\/hermes-git-lines\.js'\)/.test(own('hermes-hold.js')) && !/function harmlessLine|branch\\\./.test(own('hermes-guard.js') + own('hermes-hold.js')), 'two copies of the rule');
  clean();
})();
