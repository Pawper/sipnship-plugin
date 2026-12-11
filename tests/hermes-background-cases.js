'use strict';
// Prints one line per case for the "SipNShip sends a helper's change when the helper ran in the background" block.
// Argument: an empty folder to build in, then the Python to run. Today's real shape: the helper was sent to the
// background, so the coordinator's tool call got only "dispatched"; the helper committed its own work; it worked on
// a named issue. No model, no network: a bare folder stands in for GitHub, the issue and pull request scripts write
// down what they were asked, and the test runner is a stand-in.
process.env.GIT_AUTHOR_NAME = process.env.GIT_COMMITTER_NAME = 'Maya';
process.env.GIT_AUTHOR_EMAIL = process.env.GIT_COMMITTER_EMAIL = 'maya@example.com';
const { put, git, say, project, base, fs, path } = require('./hermes-fake-project.js')(process.argv[2]);
const { spawnSync } = require('child_process');

const WATER = 'packages/garden/src/water.ts';
const TEST = 'packages/garden/test/water.test.ts';
const OLD = 'it waters the beds needs packages/garden/src/water.ts has water\n';
const ISSUE = '#!/bin/sh\necho "issue-open: $1" >> "$(dirname "$0")/../calls.log"\necho "https://github.com/maya/roof/issues/41"\n';
const PULL = '#!/bin/sh\necho "pr-open: $1 | $3 $4" >> "$(dirname "$0")/../calls.log"\ncat "$2" >> "$(dirname "$0")/../calls.log"\necho "Opened pull request #42: https://github.com/maya/roof/pull/42"\n';

const home = project('project', true);
put(home, 'scripts/issue-open.sh', ISSUE);
put(home, 'scripts/pr-open.sh', PULL);
put(home, '.gitignore', 'token-seen.txt\n'); // the stand-in runner's own note, as a real project ignores what its runner leaves
put(home, 'specs/001-garden/spec.md', 'The beds are watered by water.ts.\n');
git(home, 'add', '-A');
git(home, 'commit', '-q', '-m', 'stand-ins');
const remote = path.join(base, 'github.git');
spawnSync('git', ['init', '-q', '--bare', remote]);
git(home, 'remote', 'add', 'origin', remote);
git(home, 'push', '-q', 'origin', 'main');
git(home, 'fetch', '-q', 'origin');

const copy = path.join(base, 'helper-copy');
git(home, 'worktree', 'add', '-q', '--no-track', '-b', 'handoff-1', copy, 'origin/main');
put(copy, WATER, 'export const water = () => 2; // water twice\n');
put(copy, TEST, OLD + 'it waters twice needs packages/garden/src/water.ts has water twice\n');
git(copy, 'add', '-A');
git(copy, 'commit', '-q', '-m', 'The helper committed its own work');

const idle = path.join(base, 'idle-copy');
git(home, 'worktree', 'add', '-q', '--no-track', '-b', 'handoff-2', idle, 'origin/main');
const ran = spawnSync(process.argv[3], [path.join(__dirname, 'hermes-background-cases.py'), home, copy, idle], { encoding: 'utf8' });
let out = {};
try { out = JSON.parse(ran.stdout.trim().split('\n').pop()); } catch (e) { say('python', false, (ran.stdout + ran.stderr).slice(-400)); }
const log = fs.existsSync(path.join(home, 'calls.log')) ? fs.readFileSync(path.join(home, 'calls.log'), 'utf8') : '';
const branches = spawnSync('git', ['-C', remote, 'branch', '--list'], { encoding: 'utf8' }).stdout;
const pulls = (log.match(/pr-open:/g) || []).length;

say('moment', (out.hooks || []).includes('subagent_stop'), out.hooks);
say('dispatched', out.dispatch_changed === null && out.dispatch_reply === null, out);
say('reply', typeof out.reply === 'string' && out.reply.startsWith('[Checked by SipNShip]') && out.reply.includes('SipNShip ran the tests') && out.reply.includes('SipNShip opened change 42 for issue 4289') && out.reply.endsWith('The helper is done.'), out.reply);
say('branch', branches.includes('handoff-1'), branches);
say('issue', !log.includes('issue-open') && log.includes('Closes #4289'), log);
say('title', log.includes('pr-open: Edited comments on a held change are read again | main handoff-1'), log);
say('once', pulls === 1 && typeof out.again === 'string' && out.again.includes('opened change 42') && out.again.split('opened change').length === 2, [pulls, out.again]);
say('commit', git(home, 'log', '-1', '--format=%s', 'handoff-1').stdout.trim() === 'Edited comments on a held change are read again', git(home, 'log', '-1', '--format=%s', 'handoff-1'));
say('marked', typeof out.stranger === 'string' && out.stranger.includes('unverified: it ran nothing at all'), out.stranger);
