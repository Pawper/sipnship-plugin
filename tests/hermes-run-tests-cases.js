'use strict';
// Prints one line per case for the "SipNShip runs a helper's tests itself" block. Argument: an empty folder to build in.
// The project is Maya's rooftop-garden app with a stand-in test runner: a line "it NAME" is a test, and passes
// unless NAME holds FAIL. No model, no network.

// These cases are about the run without a sandbox (the one for a machine with none): the other is tried by the sandbox block.
process.env.BOX_WHY = 'cannot-start';
const fs = require('fs');
const path = require('path');
const { spawnSync } = require('child_process');
const { check, testsFor } = require('../scripts/checks/run-tests.js');
const { put, git, say, project } = require('./hermes-fake-project.js')(process.argv[2]);
if (process.argv[3] === 'fixture') {  // for the Python cases: one project with a change, one without
  put(project('fixture', true), 'packages/garden/src/water.ts', 'export const water = () => 2;\n');
  project('clean', true);
  process.exit(0);
}

const pass = project('pass', true);
say('nothing', check(pass, null, []).sentence.startsWith('No code changed'), check(pass, null, []));

put(pass, 'packages/garden/src/water.ts', 'export const water = () => 2;\n');
const ok = check(pass, null, []);
say('passed', ok.verdict === 'passed' && ok.sentence.startsWith('SipNShip ran the tests for water.ts: PASSED (1 passed). They ran WITHOUT a sandbox') && ok.sandbox === false && ok.counts.total === 1, ok);
say('named', JSON.stringify(testsFor(pass, ['packages/garden/src/water.ts'])) === '["packages/garden/test/water.test.ts"]', testsFor(pass, ['packages/garden/src/water.ts']));
say('signin', fs.readFileSync(path.join(pass, 'token-seen.txt'), 'utf8') === 'blocked-by-sipnship', fs.readFileSync(path.join(pass, 'token-seen.txt'), 'utf8'));

put(pass, 'packages/garden/test/water.test.ts', 'it waters the beds\nit skips the FAIL bed\n');
const bad = check(pass, null, []);
say('failed', bad.verdict === 'failed' && bad.sentence.includes('FAILED (1 failed, 1 passed)'), bad);

const none = project('none', true);
put(none, 'packages/garden/src/notes.ts', 'export const notes = 2;\n');
const nothing = check(none, null, []);
say('notest', nothing.verdict === 'no-tests' && nothing.sentence.includes('no test is named for it'), nothing);

const bare = project('bare', false);
put(bare, 'packages/garden/src/water.ts', 'export const water = () => 3;\n');
const cannot = check(bare, null, []);
say('notrun', cannot.verdict === 'not-run' && cannot.sentence.includes('could not run the tests here'), cannot);

// A change that was committed in the helper's own branch still counts: it differs from where the branch left main.
const committed = project('committed', true);
git(committed, 'switch', '-q', '-c', 'helper');
put(committed, 'packages/garden/src/water.ts', 'export const water = () => 4;\n');
git(committed, 'commit', '-qam', 'work');
const kept = spawnSync(process.execPath, [path.join(__dirname, '../scripts/checks/run-tests.js'), committed, '--base', 'main'], { encoding: 'utf8' });
say('committed', JSON.parse(kept.stdout).verdict === 'passed', kept.stdout + kept.stderr);
