'use strict';
// Prints one line per case for the "nothing a Hermes agent wrote runs on this computer" block. Argument: an empty folder.
// Maya's rooftop-garden app has a bare folder standing in for GitHub, the project's own issue and pull request scripts
// and `gh` are stand-ins that write down what they were asked, and the test runner is a stand-in that leaves a mark
// (token-seen.txt) when it is started. No model, no network, nothing real.

process.env.GIT_AUTHOR_NAME = process.env.GIT_COMMITTER_NAME = 'Maya';
process.env.GIT_AUTHOR_EMAIL = process.env.GIT_COMMITTER_EMAIL = 'maya@example.com';
const { openChange } = require('../scripts/checks/open-change.js');
const { runVitest } = require('../scripts/checks/run-tests.js');
const { runRound } = require('../scripts/drive/hermes-round.js');
const { put, git, say, project, base, fs, path } = require('./hermes-fake-project.js')(process.argv[2]);
const { spawnSync } = require('child_process');

const WATER = 'packages/garden/src/water.ts';
const TEST = 'packages/garden/test/water.test.ts';
const ASK = `The herb bed is watered once a day. Change ${WATER} so it follows the schedule Maya sets.`;
const OLD = 'it waters the beds needs packages/garden/src/water.ts has water\n';
const NEW = OLD + 'it waters twice needs packages/garden/src/water.ts has twice\n';
const good = (c) => { put(c, WATER, 'export const water = () => 2; // twice\n'); put(c, TEST, NEW); };

const ISSUE = '#!/bin/sh\necho "issue-open: $1" >> "$(dirname "$0")/../calls.log"\necho "https://github.com/maya/roof/issues/41"\n';
const PULL = '#!/bin/sh\necho "pr-open: $1 | labels=$PR_LABELS own=$PR_OPEN_OWN agent=$SIPNSHIP_AGENT" >> "$(dirname "$0")/../calls.log"\ncat "$2" >> "$(dirname "$0")/../calls.log"\necho "Opened pull request #42: https://github.com/maya/roof/pull/42"\n';
const home = project('project', true);
put(home, 'scripts/issue-open.sh', ISSUE);
put(home, 'scripts/pr-open.sh', PULL);
git(home, 'add', '-A');
git(home, 'commit', '-q', '-m', 'stand-ins');
const remote = path.join(base, 'github.git');
spawnSync('git', ['init', '-q', '--bare', remote]);
git(home, 'remote', 'add', 'origin', remote);
git(home, 'push', '-q', 'origin', 'main');
git(home, 'fetch', '-q', 'origin');
const log = () => (fs.existsSync(path.join(home, 'calls.log')) ? fs.readFileSync(path.join(home, 'calls.log'), 'utf8') : '');
const branches = () => spawnSync('git', ['-C', remote, 'branch', '--list'], { encoding: 'utf8' }).stdout;
let n = 0;
const copyWith = (edits) => { const copy = path.join(base, `copy${n}`); git(home, 'worktree', 'add', '-q', '--no-track', '-b', `hermes${n++}`, copy, 'origin/main'); edits(copy); return copy; };
const ran = (copy) => fs.existsSync(path.join(copy, 'token-seen.txt'));

// A stand-in for gh: writes down each call; the labels it reports are the ones it is told to.
const gh = (labels) => { const calls = []; const f = (args) => { calls.push(args.join(' ')); return { status: 0, stdout: args.includes('--jq') ? labels : '{}' }; }; f.calls = calls; return f; };
const hermes = (edits, extra = {}) => { const copy = copyWith(edits); const g = extra.gh || gh('ci:full,queue:hold'); return { copy, g, result: openChange(home, copy, { agent: 'hermes', ask: extra.ask === undefined ? ASK : extra.ask, issue: { number: 41, title: 'Water the herb bed on a schedule' }, gh: g }) }; };

(async () => {
  // 1. The mark makes the two scripts refuse, however they are reached.
  const mark = { ...process.env, SIPNSHIP_NO_RUN_HERE: '1' };
  const direct = copyWith((c) => good(c));
  const viaCli = (script, env) => { const r = spawnSync(process.execPath, [path.join(__dirname, '..', 'scripts', 'checks', script), direct], { env, encoding: 'utf8', cwd: direct }); try { return JSON.parse(r.stdout.trim().split('\n').pop()); } catch { return { raw: r.stdout + r.stderr }; } };
  const rt = viaCli('run-tests.js', mark);
  say('run-tests-refuses', rt.verdict === 'refused' && !ran(direct) && /not run on this computer/.test(rt.sentence), [rt, ran(direct)]);
  const ff = viaCli('failing-first.js', mark);
  say('failing-first-refuses', ff.verdict === 'refused' && !ran(direct) && /not run on this computer/.test(ff.sentence), [ff, ran(direct)]);
  process.env.SIPNSHIP_NO_RUN_HERE = '1';
  const direct2 = runVitest(direct, [TEST]);
  delete process.env.SIPNSHIP_NO_RUN_HERE;
  say('runner-refuses-in-process', direct2.status === 'refused' && !ran(direct), direct2);
  viaCli('run-tests.js', process.env);
  say('control-runs-without-the-mark', ran(direct), 'the stand-in runner was not started without the mark');

  // 2. A Hermes change: no tests run here, held and checked, in plain words that say what was not shown.
  const sent = hermes(good);
  const said = log();
  say('opened-without-running', sent.result.opened === true && sent.result.pull === 42 && !ran(sent.copy), [sent.result, ran(sent.copy)]);
  say('held-from-the-start', /pr-open: .* labels=(queue:hold,ci:full|ci:full,queue:hold) own= agent=Hermes$/m.test(said), said);
  say('hold-read-back', sent.g.calls.some((c) => /^api repos\/\{owner\}\/\{repo\}\/issues\/42 .*labels/.test(c)), sent.g.calls);
  const words = ['A Hermes agent wrote this', 'its tests have not been run on this computer', 'the project\'s checks run them', 'whether the new test fails without the change has not been shown', 'it lands only when you release it'];
  say('words-on-the-change', words.every((w) => said.toLowerCase().includes(w.toLowerCase())) && !/tests pass|ran its tests|SipNShip ran/i.test(said), said);
  say('words-in-the-outcome', words.every((w) => sent.result.sentence.toLowerCase().includes(w.toLowerCase())) && !/tests pass/i.test(sent.result.sentence), sent.result.sentence);
  say('commit-says-not-run', /not been run on this computer/.test(git(home, 'log', '-1', '--format=%B', 'hermes1').stdout) && !/tests run by SipNShip/.test(git(home, 'log', '-1', '--format=%B', 'hermes1').stdout), git(home, 'log', '-1', '--format=%B', 'hermes1').stdout);
  say('mark-put-back', process.env.SIPNSHIP_NO_RUN_HERE === undefined, process.env.SIPNSHIP_NO_RUN_HERE);

  // 3. A hold that is not on the change when read back: the change is closed with a comment, the branch stays, the job is left for Claude.
  const before = log().length;
  const lost = hermes(good, { gh: gh('ci:full') });
  say('no-hold-closes', lost.result.opened === false && lost.g.calls.some((c) => /issues\/42\/comments/.test(c)) && lost.g.calls.some((c) => /pulls\/42/.test(c) && /closed/.test(c)) && branches().includes('hermes2') && /left for Claude|for Claude/.test(lost.result.sentence), [lost.result, lost.g.calls]);

  // 4. Only what the issue names, and the tests of those files; nothing a runner, build or package tool loads by itself.
  const refuses = (name, edits, why, ask) => { const k = log().length; const r = hermes(edits, { ask }); say(name, r.result.opened === false && r.result.sentence.includes(why) && log().length === k && !branches().includes(`hermes${n - 1}`) && !ran(r.copy), [r.result, branches()]); };
  refuses('other-file', (c) => { good(c); put(c, 'packages/garden/src/notes.ts', 'export const notes = 2;\n'); }, 'notes.ts is not a file the issue names');
  refuses('new-config', (c) => { good(c); put(c, 'packages/garden/vitest.config.ts', 'export default {};\n'); }, 'vitest.config.ts', `${ASK} Also packages/garden/vitest.config.ts.`);
  refuses('new-setup-file', (c) => { good(c); put(c, 'packages/garden/test/setup.ts', 'export {};\n'); }, 'setup.ts');
  refuses('setup-named-by-the-issue', (c) => { put(c, 'packages/garden/src/setupTests.ts', 'export {};\n'); }, 'setupTests.ts', 'Change packages/garden/src/setupTests.ts.');
  refuses('folders-own-config', (c) => { good(c); put(c, 'packages/garden/test/vite.config.mjs', 'export default {};\n'); }, 'vite.config.mjs');
  refuses('another-packages-test', (c) => { good(c); put(c, 'packages/other/test/water.test.ts', NEW); }, 'is not a file the issue names');
  refuses('no-file-named', good, 'names no file', 'Make the herb bed follow Maya\'s schedule.');

  // 5. A round sets the mark for the opening (so it holds even if a later change calls the scripts) and puts it back.
  const lineFile = fs.readFileSync(path.join(__dirname, 'fixtures', 'workflow-line.txt'), 'utf8').trim();
  const to = JSON.parse(lineFile); [to.kinds['small-change'].first, to.kinds['small-change'].second] = [to.kinds['small-change'].second, to.kinds['small-change'].first];
  const agent = path.join(base, 'agent.js');
  fs.writeFileSync(agent, `const fs = require('fs'); fs.writeFileSync('${WATER}', 'export const water = () => 2;\\n');`);
  const seen = [];
  const roundDeps = (extra = {}) => ({ readIssue: () => ({ number: 37, title: 'Water the herb bed', body: ASK, open: true, pull: false }), choiceLine: () => JSON.stringify(to), install: () => {}, keyNames: (p) => [`${String(p).toUpperCase().replace(/[^A-Z0-9]/g, '_')}_API_KEY`], resolveModel: async (c) => ({ provider: c.provider === 'local' ? 'ollama' : c.provider, model: c.model, base_url: '', context: null }), readKey: () => null, hermes: { command: process.execPath, prefix: [agent] }, makeCopy: () => copyWith(() => {}), open: () => { seen.push(process.env.SIPNSHIP_NO_RUN_HERE); return { opened: true, pull: 43, sentence: 'x' }; }, ciRunsTests: () => true, readRun: () => ({ started: true, outcome: 'finished', network_refused: [] }), ...extra });
  const r1 = await runRound(home, 37, roundDeps());
  say('round-marks-the-opening', r1.done && seen.length === 1 && seen[0] === '1' && process.env.SIPNSHIP_NO_RUN_HERE === undefined, [seen, r1]);
  let started = 0;
  const r2 = await runRound(home, 37, roundDeps({ ciRunsTests: () => false, hermes: { command: process.execPath, prefix: ['-e', 'process.exit(0)'] }, makeCopy: () => { started++; return copyWith(() => {}); } }));
  say('no-ci-tests-left-for-claude', !r2.done && /do not run tests/.test(r2.sentence) && /Claude/.test(r2.sentence) && started === 0 && seen.length === 1, [r2, started]);
})();
