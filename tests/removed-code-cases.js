'use strict';
// Prints one line per case for the "a held Hermes change says first what it removed" block. Argument: an empty folder.
// Maya's rooftop-garden app in a throwaway folder, a bare folder standing in for GitHub, and stand-ins for the project's own issue and
// pull request scripts and for `gh`. No model, no network, nothing real.

process.env.GIT_AUTHOR_NAME = process.env.GIT_COMMITTER_NAME = 'Maya';
process.env.GIT_AUTHOR_EMAIL = process.env.GIT_COMMITTER_EMAIL = 'maya@example.com';
const { openChange } = require('../scripts/checks/open-change.js');
const { namesIn, removedFrom, words } = require('../scripts/checks/removed-code.js');
const { brief } = require('../scripts/drive/hermes-round.js');
const { put, git, say, project, base, fs, path } = require('./hermes-fake-project.js')(process.argv[2]);
const { spawnSync } = require('child_process');

const WATER = 'packages/garden/src/water.ts';
const TEST = 'packages/garden/test/water.test.ts';
const ASK = `The herb bed is watered once a day. Add a second watering in ${WATER}.`;
const ISSUE = '#!/bin/sh\necho "issue-open: $1" >> "$(dirname "$0")/../calls.log"\necho "https://github.com/maya/roof/issues/41"\n';
const PULL = '#!/bin/sh\necho "pr-open: $1 | labels=$PR_LABELS" >> "$(dirname "$0")/../calls.log"\ncat "$2" >> "$(dirname "$0")/../calls.log"\necho "Opened pull request #42: https://github.com/maya/roof/pull/42"\n';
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
const calls = () => (fs.existsSync(path.join(home, 'calls.log')) ? fs.readFileSync(path.join(home, 'calls.log'), 'utf8') : '');
let n = 0;
const copyWith = (edits) => { const copy = path.join(base, `copy${n}`); git(home, 'worktree', 'add', '-q', '--no-track', '-b', `keep${n++}`, copy, 'origin/main'); edits(copy); return copy; };
const gh = () => { const f = () => ({ status: 0, stdout: 'ci:full,queue:hold' }); return f; };
const held = (edits) => { const copy = copyWith(edits); const before = calls().length; const result = openChange(home, copy, { agent: 'hermes', ask: ASK, issue: { number: 41, title: 'Add a second watering' }, gh: gh() }); return { copy, result, said: calls().slice(before) }; };

const ORIGINAL = `export function water() { return 1; }
export const evening = 2;
export type Bed = { name: string };
export class Schedule {}
export { water as waterNow };
`;
const TESTS = `describe('water', () => {
  it('waters the beds', () => {});
  test("skips a rainy day", () => {});
});
`;

// 1. What the plain reading finds.
const found = namesIn(ORIGINAL + TESTS);
const has = (kind, name) => [...found.values()].some((i) => i.kind === kind && i.name === name);
say('finds-exported-function-class-value-type-and-listed-name', has('function', 'water') && has('value', 'evening') && has('type', 'Bed') && has('class', 'Schedule') && has('export', 'waterNow'), [...found.values()]);
say('finds-test-titles-in-either-quote', has('test', 'waters the beds') && has('test', 'skips a rainy day') && has('test', 'water'), [...found.values()]);
say('ignores-names-inside-comments', !namesIn('// export function gone() {}\n/* export const old = 1 */\nexport const kept = 1;\n').has('function\u0000gone') && namesIn('// export function gone() {}\nexport const kept = 1;\n').size === 1, 'a commented name was read');

// 2. What was taken away, in a real copy compared with where it started.
const w = (c, text) => put(c, WATER, text);
const baseOf = (c) => git(c, 'rev-parse', 'origin/main').stdout.trim();
put(home, WATER, ORIGINAL);
put(home, TEST, TESTS);
git(home, 'add', '-A'); git(home, 'commit', '-q', '-m', 'richer start'); git(home, 'push', '-q', 'origin', 'main'); git(home, 'fetch', '-q', 'origin');
const added = copyWith((c) => w(c, ORIGINAL + 'export const twice = 2;\n'));
say('an-addition-takes-nothing-away', removedFrom(added, baseOf(added), [WATER]).removed.length === 0 && words(removedFrom(added, baseOf(added), [WATER])) === '', removedFrom(added, baseOf(added), [WATER]));
const renamed = copyWith((c) => w(c, ORIGINAL.replace('function water()', 'function watering()')));
const r1 = removedFrom(renamed, baseOf(renamed), [WATER]);
say('a-renamed-function-is-named', r1.removed.length === 1 && r1.removed[0].kind === 'function' && r1.removed[0].name === 'water', r1);
const dropped = copyWith((c) => { w(c, ORIGINAL.replace('export function water() { return 1; }\n', '')); put(c, TEST, TESTS.replace(/  it\('waters the beds'.*\n/, '')); });
const r2 = removedFrom(dropped, baseOf(dropped), [WATER, TEST]);
say('a-removed-function-and-its-test-are-both-named', r2.removed.some((x) => x.kind === 'function' && x.name === 'water' && x.file === WATER) && r2.removed.some((x) => x.kind === 'test' && x.name === 'waters the beds' && x.file === TEST), r2);
const emptied = copyWith((c) => fs.unlinkSync(path.join(c, WATER)));
const r3 = removedFrom(emptied, baseOf(emptied), [WATER]);
say('a-file-that-is-gone-has-all-its-names-gone', r3.removed.length >= 5 && r3.removed.every((x) => x.gone), r3);
const css = copyWith((c) => put(c, 'packages/garden/src/beds.css', '.bed { color: green; }\n'));
const r4 = removedFrom(css, baseOf(css), ['packages/garden/src/beds.css']);
say('a-file-it-cannot-read-is-listed-not-guessed', r4.removed.length === 0 && r4.unread.length === 1, r4);
const newFile = copyWith((c) => put(c, 'packages/garden/src/new.ts', 'export const fresh = 1;\n'));
say('a-new-file-takes-nothing-away', removedFrom(newFile, baseOf(newFile), ['packages/garden/src/new.ts']).removed.length === 0, 'a new file');
const text = words(r2);
say('the-words-name-what-went-and-what-cannot-be-seen', /removes or renames code that was already there/.test(text) && /the function water in packages\/garden\/src\/water\.ts/.test(text) && /the test "waters the beds"/.test(text) && /cannot see a line taken out of inside a function/.test(text) && !/#\d|issue \d/.test(text), text);

// 2b. A test that kept its title but whose own text changed is named, as changed; spacing alone is not a change; a name still exported is not gone.
// The real second trial: "waters the bed" kept its title and its body was rewritten from checking water('herb') to checking nextWatering(...).
const TRIAL_TEST = `import { water } from '../src/water';

describe('water', () => {
  it('waters the bed', () => {
    expect(water('herb')).toBe(1);
  });
  it('skips a rainy day', () => {
    expect(water('herb', { rain: true })).toBe(0);
  });
});
`;
put(home, TEST, TRIAL_TEST);
git(home, 'add', '-A'); git(home, 'commit', '-q', '-m', 'the trial test'); git(home, 'push', '-q', 'origin', 'main'); git(home, 'fetch', '-q', 'origin');
const rewrote = copyWith((c) => put(c, TEST, TRIAL_TEST.replace("expect(water('herb')).toBe(1);", "expect(nextWatering('herb', now)).toEqual(later);").replace("import { water }", "import { nextWatering }")));
const r5 = removedFrom(rewrote, baseOf(rewrote), [TEST]);
say('a-test-whose-own-text-changed-is-named-as-changed-not-removed', r5.removed.length === 0 && r5.changed.length === 1 && r5.changed[0].name === 'waters the bed' && r5.changed[0].file === TEST, r5);
const t5 = words(r5);
say('the-words-say-the-test-now-checks-something-else', /the test "waters the bed" in packages\/garden\/test\/water\.test\.ts now checks something else/.test(t5) && !/removes or renames/.test(t5) && /the text of each test/.test(t5) && !/skips a rainy day/.test(t5), t5);
const spaced = copyWith((c) => put(c, TEST, TRIAL_TEST.replace("    expect(water('herb')).toBe(1);", "\n      expect( water('herb') )\n        .toBe(1);\n")));
say('a-test-changed-only-in-spacing-is-not-named', removedFrom(spaced, baseOf(spaced), [TEST]).changed.length === 0 && words(removedFrom(spaced, baseOf(spaced), [TEST])) === '', removedFrom(spaced, baseOf(spaced), [TEST]));
const open2 = copyWith((c) => put(c, TEST, TRIAL_TEST.replace("it('waters the bed', () => {", "it('waters the bed', () => { // unclosed\n    const s = \"oops;")));
say('a-test-whose-end-cannot-be-found-is-compared-to-the-next-start', removedFrom(open2, baseOf(open2), [TEST]).changed.some((x) => x.name === 'waters the bed'), removedFrom(open2, baseOf(open2), [TEST]));
const both = copyWith((c) => { w(c, ORIGINAL.replace('export function water() { return 1; }\n', '')); put(c, TEST, TRIAL_TEST.replace("expect(water('herb')).toBe(1);", "expect(1).toBe(1);")); });
const t6 = words(removedFrom(both, baseOf(both), [WATER, TEST]));
say('a-removal-and-a-rewritten-test-are-both-said', /removes or renames code that was already there: the function water/.test(t6) && /also changes tests that stay: the test "waters the bed" in .* now checks something else/.test(t6), t6);

// 2c. A name still exported is not gone, whichever way it is written now.
const SHAPES = 'packages/garden/src/shapes.ts';
put(home, SHAPES, 'export const water = (b) => b;\nexport function dry(b) { return b; }\n');
git(home, 'add', '-A'); git(home, 'commit', '-q', '-m', 'shapes'); git(home, 'push', '-q', 'origin', 'main'); git(home, 'fetch', '-q', 'origin');
const asFunction = copyWith((c) => put(c, SHAPES, 'export function water(b) { return b; }\nexport function dry(b) { return b; }\n'));
say('a-value-written-as-a-function-is-not-removed', removedFrom(asFunction, baseOf(asFunction), [SHAPES]).removed.length === 0, removedFrom(asFunction, baseOf(asFunction), [SHAPES]));
const listed = copyWith((c) => put(c, SHAPES, 'export const water = (b) => b;\nfunction dry(b) { return b; }\nexport { dry };\n'));
say('a-function-moved-into-an-export-list-is-not-removed', removedFrom(listed, baseOf(listed), [SHAPES]).removed.length === 0, removedFrom(listed, baseOf(listed), [SHAPES]));
const unlisted = copyWith((c) => put(c, SHAPES, 'export const water = (b) => b;\n'));
say('a-name-no-longer-exported-at-all-is-still-removed', removedFrom(unlisted, baseOf(unlisted), [SHAPES]).removed.map((x) => x.name).join() === 'dry', removedFrom(unlisted, baseOf(unlisted), [SHAPES]));
say('a-test-title-is-never-matched-as-an-export', namesIn("export const water = 1;\nit('water', () => {});\n").size === 2, [...namesIn("export const water = 1;\nit('water', () => {});\n").keys()]);

// 3. A held change that took code away says so first, and is still opened (the job is not set aside); one that only added says nothing of it.
const took = held((c) => { w(c, ORIGINAL.replace('export function water() { return 1; }\n', 'export function watering() { return 2; }\n')); });
const afterBody = took.said.split('\n').slice(1).join('\n');
say('a-held-change-that-removed-code-is-still-opened', took.result.opened === true && took.result.held === true && took.result.pull === 42, took.result);
say('the-removal-is-the-first-thing-on-the-held-change', /^This change removes or renames code that was already there: the function water in packages\/garden\/src\/water\.ts/.test(afterBody), afterBody.slice(0, 200));
say('the-removal-is-in-the-outcome-too', /removes or renames code that was already there/.test(took.result.sentence) && /is holding it/.test(took.result.sentence), took.result.sentence);
const plain = held((c) => { w(c, ORIGINAL + 'export const twice = 2;\n'); });
say('a-change-that-only-added-says-nothing-of-removal', plain.result.opened === true && !/removes or renames/.test(plain.said) && !/removes or renames/.test(plain.result.sentence), plain.said);

// 4. The agent is told to keep what is there.
const told = brief({ number: 41, title: 'Add a second watering', body: ASK });
say('the-brief-says-keep-what-is-there-unless-asked', /Keep every function, value, type and test that is already there, unless the issue itself asks you to remove or rename it/.test(told), told);
