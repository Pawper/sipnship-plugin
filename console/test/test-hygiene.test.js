'use strict';
// How the console's own tests are written (#3611), on Maya's rooftop-garden app: a test that opens a server never
// lets it hold the process, and a test that runs a script against the real clock never hands it a fixed day.
// Main's check once hung for hours because a fake server was closed only on a test's last line, after the fixed
// day in its sample had aged out and the test had failed first.
const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const path = require('path');

const here = __dirname;
const files = fs.readdirSync(here).filter((f) => f.endsWith('.js') && f !== 'test-hygiene.test.js');
const read = (f) => fs.readFileSync(path.join(here, f), 'utf8');

test('every fake server a console test opens is let go of when the test is over, whether it passed or not', () => {
  const bad = [];
  for (const f of files) {
    const src = read(f);
    const makes = (src.match(/\b(?:http|https|net)\.createServer\(/g) || []).length;
    const unref = (src.match(/\.unref\(\)\s*\.listen\(|\.unref\(\);/g) || []).length;
    if (makes > unref) bad.push(`${f}: ${makes} servers made, ${unref} let go of with unref()`);
  }
  assert.deepStrictEqual(bad, [], `call server.unref().listen(...) so an open server never keeps the process alive:\n${bad.join('\n')}`);
});

// A test that makes a temporary folder and has no removal of its own takes its folder from own-temp.js, which removes
// the whole of it when the file ends, so a run straight with node --test leaves nothing in the Temp folder (#6449).
test('a test that makes a temporary folder removes it, or takes its folder from own-temp.js', () => {
  const bad = [];
  for (const f of files) {
    const src = read(f);
    if (f === 'own-temp.js' || !/\btmpdir\b/.test(src)) continue;
    if (!/\b(?:rmSync|rm)\(/.test(src) && !/require\('\.\/own-temp'\)/.test(src)) bad.push(f);
  }
  assert.deepStrictEqual(bad, [], `add require('./own-temp'); as the second line, so the folder is removed when the test ends:\n${bad.join('\n')}`);
});

// A test that runs a script or a process against the real clock, with a fixed day in its sample and no clock of its
// own handed in. The days a test says on purpose (a record that is meant to be old) are named here with the reason.
const FIXED_DAY = /20[2-9]\d-[01]\d-[0-3]\dT\d\d:\d\d/;
const RUNS_PROCESS = /\b(?:execFileSync|execSync|spawnSync|spawn|execFile)\(/;
const HANDS_CLOCK = /\b(?:now|NOW)\b\s*[:=,)]|Date\.now\(\)|new Date\(/;

// Reviewed in #3611 and fine as they are: the process they run is git, and the day is a record the test only reads
// back, never one a script ages out against the clock.
const REVIEWED = new Set(['older-copy.test.js', 'session-agent-card.test.js']);

test('a test that runs a process with a fixed day in its sample hands in a clock or makes the day from now', () => {
  const bad = [];
  for (const f of files) {
    const src = read(f);
    if (REVIEWED.has(f)) continue;
    if (RUNS_PROCESS.test(src) && FIXED_DAY.test(src) && !HANDS_CLOCK.test(src)) bad.push(f);
  }
  assert.deepStrictEqual(bad, [], `make the day relative to the run (Date.now() minus some hours), or hand the script a clock:\n${bad.join('\n')}`);
});
