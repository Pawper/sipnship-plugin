'use strict';
// Prints one line per case for the "SipNShip opens the change for a helper" block. Argument: an empty folder to build in.
// Maya's rooftop-garden app has a bare folder standing in for GitHub, the project's own issue and pull request
// scripts are stand-ins that write down what they were asked, and the test runner is a stand-in. No model, no network.

// The helper commits in its own copy with whoever it is configured as; a clean machine has nobody.
process.env.GIT_AUTHOR_NAME = process.env.GIT_COMMITTER_NAME = 'Maya';
process.env.GIT_AUTHOR_EMAIL = process.env.GIT_COMMITTER_EMAIL = 'maya@example.com';
const { openChange, titleOf, plainTitle } = require('../scripts/checks/open-change.js');
const { put, git, say, project, base, fs, path } = require('./hermes-fake-project.js')(process.argv[2]);
const { spawnSync } = require('child_process');

const WATER = 'packages/garden/src/water.ts';
const TEST = 'packages/garden/test/water.test.ts';
const OLD = 'it waters the beds needs packages/garden/src/water.ts has water\n';

const ISSUE = '#!/bin/sh\necho "issue-open: $1 | $3" >> "$(dirname "$0")/../calls.log"\ncat "$2" >> "$(dirname "$0")/../calls.log"\necho "https://github.com/maya/roof/issues/41"\n';
const PULL = '#!/bin/sh\necho "pr-open: $1 | $3 $4" >> "$(dirname "$0")/../calls.log"\ncat "$2" >> "$(dirname "$0")/../calls.log"\necho "Opened pull request #42: https://github.com/maya/roof/pull/42"\n';

const home = project('project', true);
put(home, 'scripts/issue-open.sh', ISSUE);
put(home, 'scripts/pr-open.sh', PULL);
put(home, 'specs/001-garden/spec.md', 'The beds are watered by water.ts.\n');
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

/** A helper's work copy, as SipNShip makes it: its own branch from the remote's main. */
function copyWith(edits) {
  const copy = path.join(base, `copy${n}`);
  git(home, 'worktree', 'add', '-q', '--no-track', '-b', `helper${n++}`, copy, 'origin/main');
  edits(copy);
  return copy;
}
const sends = (edits, goal = 'Water the beds twice. More follows.', checked = false) => openChange(home, copyWith(edits), { goal, checked });
const fresh = () => { fs.writeFileSync(path.join(home, 'calls.log'), ''); };

const good = (c) => { put(c, WATER, 'export const water = () => 2; // water twice\n'); put(c, TEST, OLD + 'it waters twice needs packages/garden/src/water.ts has water twice\n'); };
const sent = sends(good);
const said = log();
say('opened', sent.opened && sent.issue === 41 && sent.pull === 42 && sent.sentence.startsWith('SipNShip opened change 42 for issue 41'), sent);
say('branch', branches().includes('helper0') && !branches().includes('helper1'), branches());
say('order', said.indexOf('issue-open: Water the beds twice | state:ready') >= 0 && said.indexOf('pr-open: Water the beds twice | main helper0') > said.indexOf('issue-open:'), said);
say('words', said.includes(`Touches: ${WATER} ${TEST}`) && said.includes('Closes #41') && said.includes('Spec: specs/001-garden'), said);
say('commit', git(home, 'log', '-1', '--format=%s', 'helper0').stdout.trim() === 'Water the beds twice', git(home, 'log', '-1', '--format=%s', 'helper0'));

const refuses = (name, result, words) => say(name, !result.opened && result.sentence.includes(words) && result.sentence.includes('It stays in') && !log().includes('pr-open') && !branches().includes(`helper${n - 1}`), [result, branches()]);
fresh();
refuses('many', sends((c) => { for (const f of ['a', 'b', 'c', 'd']) put(c, `packages/garden/src/${f}.ts`, 'export const x = 1;\n'); }), 'touches 4 files');
refuses('long', sends((c) => { good(c); put(c, WATER, 'export const water = () => 2; // water twice\n' + '// more\n'.repeat(90)); }), 'lines, more than a small job');
refuses('touchy', sends((c) => put(c, 'packages/garden/src/payments.ts', 'export const pay = 1;\n')), 'sign-in, money or deleting');
refuses('outside', sends((c) => put(c, 'package.json', '{}\n')), 'not ordinary source or test');
refuses('hooks', sends((c) => put(c, 'scripts/ci/gate.js', 'x\n')), 'not ordinary source or test');
refuses('nothing', sends(() => {}), 'nothing changed');
refuses('notest', sends((c) => put(c, WATER, 'export const water = () => 2;\n')), 'adds no test');
refuses('red', sends((c) => { good(c); put(c, TEST, OLD + 'it breaks FAIL\n'); }), 'tests do not pass');
say('quiet', log() === '', log());

say('checked', sends(good, 'Water the beds twice.', true).opened, 'skipped the runs');
say('title', titleOf('Closes #5 now. Then more') === 'about #5 now' && plainTitle('Implement issue 12 as written', [WATER, TEST]) === 'A small change to water.ts and water.test.ts', [titleOf('Closes #5 now. Then more'), plainTitle('Implement issue 12', [WATER, TEST])]);
