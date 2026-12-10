'use strict';
// Prints one line per case for the "a code change carries a test that fails without it" block. Argument: an empty
// folder to build in. Each case is a change to Maya's rooftop-garden app, judged by scripts/checks/failing-first.js
// with a stand-in test runner. No model, no network. After every case the work copy must be as the helper left it.

const fs = require('fs');
const path = require('path');
const { check } = require('../scripts/checks/failing-first.js');
const { put, git, say, project } = require('./hermes-fake-project.js')(process.argv[2]);

const WATER = 'packages/garden/src/water.ts';
const TEST = 'packages/garden/test/water.test.ts';
const OLD = 'it waters the beds needs packages/garden/src/water.ts has water\n';
let n = 0;

/** Builds a project, applies the helper's edits, judges it, and says whether the files came back exactly. */
function judge(edits) {
  const folder = project(`case${n++}`, true);
  edits(folder);
  const files = ['packages/garden/src/water.ts', 'packages/garden/test/water.test.ts', 'packages/garden/src/sprinkler.ts', 'packages/garden/test/sprinkler.test.ts'];
  const seen = () => files.map((f) => (fs.existsSync(path.join(folder, f)) ? fs.readFileSync(path.join(folder, f), 'utf8') : null));
  const before = seen();
  const result = check(folder, 'main');
  return { result, restored: JSON.stringify(seen()) === JSON.stringify(before), folder };
}

const proven = judge((f) => { put(f, WATER, 'export const water = () => 2; // water twice\n'); put(f, TEST, OLD + 'it waters twice needs packages/garden/src/water.ts has water twice\n'); });
say('proven', proven.result.verdict === 'proven' && proven.restored, proven);

const none = judge((f) => put(f, WATER, 'export const water = () => 2;\n'));
say('notest', none.result.verdict === 'missing' && none.result.reason.startsWith('it adds no test') && none.restored, none);

const same = judge((f) => { put(f, WATER, 'export const water = () => 2;\n'); put(f, TEST, OLD + 'it also waters needs packages/garden/src/water.ts has water\n'); });
say('passes', same.result.verdict === 'missing' && same.result.reason.includes('passes without the change') && same.restored, same);

const red = judge((f) => { put(f, WATER, 'export const water = () => 2;\n'); put(f, TEST, OLD + 'it breaks FAIL\n'); });
say('red', red.result.verdict === 'missing' && red.result.reason === 'its tests do not pass with the change' && red.restored, red);

const reworded = judge((f) => { put(f, WATER, 'export const water = () => 2; // twice\n'); put(f, TEST, 'it waters the beds needs packages/garden/src/water.ts has twice\n'); });
say('old', reworded.result.verdict === 'missing' && reworded.result.reason.includes('adds no new test') && reworded.restored, reworded);

// New code in a new file, and a new test that cannot even load without it.
const loads = judge((f) => { put(f, 'packages/garden/src/sprinkler.ts', 'export const sprinkler = 1;\n'); put(f, 'packages/garden/test/sprinkler.test.ts', 'load packages/garden/src/sprinkler.ts\nit sprays needs packages/garden/src/sprinkler.ts has sprinkler\n'); });
say('load', loads.result.verdict === 'proven' && loads.restored && fs.existsSync(path.join(loads.folder, 'packages/garden/src/sprinkler.ts')), loads);

// A change with no code in it (a note, a style) needs no such test.
const quiet = judge((f) => put(f, 'packages/garden/notes.md', 'Water at dawn.\n'));
say('nocode', quiet.result.verdict === 'not-needed', quiet);

// The helper's own commit counts too: the base is where it started.
const folder = project('committed', true);
git(folder, 'switch', '-q', '-c', 'helper');
put(folder, WATER, 'export const water = () => 3; // thrice\n');
put(folder, TEST, OLD + 'it waters thrice needs packages/garden/src/water.ts has thrice\n');
git(folder, 'commit', '-qam', 'work');
say('committed', check(folder, 'main').verdict === 'proven', check(folder, 'main'));
