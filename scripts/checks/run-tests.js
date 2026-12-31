'use strict';
// SipNShip runs the tests for the files an agent changed, so "the tests pass" is never the agent's word.
// One script for every agent runtime: a Claude hook or the Hermes plugin calls it and reads one line of JSON.
//
//   node run-tests.js FOLDER [--base REF] [FILE...]
//
// With no FILE, the code files that differ from REF (default: where the folder's branch left main) are used.
// Prints {verdict, sentence, files, tests, counts}; verdict is passed, failed, not-run, no-tests, broke or timeout.
// The command is fixed: no text an agent wrote reaches a shell. The tests run with the GitHub sign-in out of reach.

const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawnSync } = require('../../console/child');
const noSignIn = require('../../hooks/node/no-sign-in.js');
const noRun = require('./no-run-here.js');
const sandbox = require('./box.js');

const CODE = /\.(ts|tsx|js|jsx|mjs|cjs)$/;
const TEST = /\.(test|spec)\.[cm]?[jt]sx?$/;
const SUFFIXES = ['.test.ts', '.test.tsx', '.test.js', '.spec.ts', '.test.mjs'];
const MINUTES = 7;
const SECONDS = Number(process.env.SIPNSHIP_TESTS_SECONDS) || MINUTES * 60; // the one time limit; the variable is for the tests of this file
const REPORT = '.sipnship-report.json'; // where a sandboxed run leaves its report; the caller reads it and removes it

function git(folder, args) {
  const r = spawnSync('git', ['-C', folder, '-c', 'core.fsmonitor=false', ...args], { encoding: 'utf8', timeout: 60000 });
  return r.status === 0 ? r.stdout.trim() : null;
}

/** Where the folder's branch left main (or the remote's), else HEAD itself. */
function defaultBase(folder) {
  for (const main of ['origin/main', 'main']) {
    const found = git(folder, ['merge-base', 'HEAD', main]);
    if (found) return found;
  }
  return git(folder, ['rev-parse', 'HEAD']);
}

/** Code files that differ from base, committed or not, that still exist. */
function changedCode(folder, base) {
  const lines = (text) => (text || '').split('\n').filter(Boolean);
  const names = new Set([
    ...lines(git(folder, ['diff', '--no-ext-diff', '--no-textconv', '--name-only', '--no-renames', base])),
    ...lines(git(folder, ['ls-files', '-o', '--exclude-standard'])),
  ]);
  return [...names].filter((p) => CODE.test(p) && fs.existsSync(path.join(folder, p))).sort();
}

/** The tests named after the changed files, and changed test files themselves: a few files, never the suite. */
function testsFor(folder, paths) {
  const found = new Set();
  for (const p of paths) {
    if (TEST.test(p)) { found.add(p); continue; }
    const stem = path.posix.basename(p).replace(/\.[^.]+$/, '');
    const parts = p.split('/');
    const at = parts.indexOf('src');
    const pkg = at >= 0 ? parts.slice(0, at).join('/') : path.posix.dirname(p);
    const inside = path.posix.relative(pkg || '.', path.posix.dirname(p));
    for (const dir of ['test', 'tests', inside]) {
      for (const suffix of SUFFIXES) {
        const candidate = [pkg, dir, stem + suffix].filter((x) => x && x !== '.').join('/');
        if (fs.existsSync(path.join(folder, candidate))) found.add(candidate);
      }
    }
  }
  return [...found].sort();
}

function named(paths) {
  return paths.slice(0, 3).map((p) => path.posix.basename(p)).join(', ') + (paths.length > 3 ? ' and more' : '');
}

/** Runs the test files with the project's own vitest. Returns {status, passed, failed, total, cases}, or just {status}. */
function runOnce(folder, tests) {
  if (noRun.marked()) return { status: 'refused' }; // a Hermes round: nothing an agent wrote runs on this computer
  const runner = path.join(folder, 'node_modules', 'vitest', 'vitest.mjs');
  if (!fs.existsSync(runner)) return { status: 'not-run' };
  // Where the machine can make a sandbox (Linux, WSL) the tests run in it: no sign-in, no network, only this copy to read or
  // change, and the time limit kills it. Elsewhere they run as before (no sign-in in their environment, an empty home) and the
  // result says plainly that there was no sandbox.
  const box = sandbox.available(folder);
  const flags = ['run', '--minWorkers=1', '--maxWorkers=4', '--reporter=json'];
  let out;
  let r;
  if (box.ok) {
    out = path.join(folder, REPORT);
    fs.rmSync(out, { force: true });
    r = sandbox.run(folder, 'node', ['node_modules/vitest/vitest.mjs', ...flags, `--outputFile=${REPORT}`, ...tests], { seconds: SECONDS });
    if ((r.error && r.error.code === 'ETIMEDOUT') || r.status === 124 || r.status === 137) return { status: 'timeout', sandbox: true };
  } else {
    out = path.join(fs.mkdtempSync(path.join(os.tmpdir(), 'sipnship-run-')), 'report.json');
    r = spawnSync(process.execPath, [runner, ...flags, `--outputFile=${out}`, ...tests], {
      cwd: folder, encoding: 'utf8', timeout: SECONDS * 1000,
      // The tests are code an agent wrote: they start with no sign-in of any kind from this process, only the blocked settings.
      env: { ...noSignIn.scrub(process.env), ...noSignIn.emptyHome(), ...noSignIn.environment(), NO_COLOR: '1', CI: '1' },
    });
    if (r.error && r.error.code === 'ETIMEDOUT') return { status: 'timeout', sandbox: false, why: box.words };
  }
  let report;
  try { report = JSON.parse(fs.readFileSync(out, 'utf8')); } catch { return { status: 'broke', sandbox: box.ok, why: box.words }; }
  const cases = {};
  for (const suite of report.testResults || []) {
    const named = box.ok ? path.join(folder, path.posix.relative('/work', String(suite.name).replace(/\\/g, '/'))) : suite.name; // a sandboxed run names files under /work
    const file = path.relative(folder, named).replace(/\\/g, '/');
    for (const c of suite.assertionResults || []) cases[`${file}\u0000${c.fullName}`] = c.status;
  }
  const loaded = [...new Set(Object.keys(cases).map((k) => k.split("\u0000")[0]))];
  return { status: r.status === 0 ? "passed" : "failed", passed: report.numPassedTests, failed: report.numFailedTests, total: report.numTotalTests || 0, cases, loaded, sandbox: box.ok, why: box.words };
}

/** Runs the tests; the sandboxed run's report file never stays in the copy, whichever way the run ended. */
function runVitest(folder, tests) {
  try { return runOnce(folder, tests); } finally { fs.rmSync(path.join(folder, REPORT), { force: true }); }
}

function check(folder, base, files) {
  if (noRun.marked()) return { verdict: 'refused', files: [], tests: [], counts: null, sentence: noRun.SENTENCE };
  const code = files && files.length ? files : changedCode(folder, base || defaultBase(folder));
  const result = { verdict: 'no-tests', files: code, tests: [], counts: null, sentence: '' };
  if (!code.length) { result.sentence = 'No code changed, so there is nothing for SipNShip to test.'; return result; }
  const who = named(code);
  result.tests = testsFor(folder, code);
  if (!result.tests.length) {
    result.sentence = `${who} changed, and no test is named for it, so "tests pass" is not checked.`;
    return result;
  }
  const ran = runVitest(folder, result.tests);
  if (ran.total === 0) ran.status = 'broke';
  result.verdict = ran.status;
  if (ran.status === 'not-run') result.sentence = `${who} changed, and SipNShip could not run the tests here, so nothing about them is checked.`;
  else if (ran.status === 'timeout') result.sentence = `${who} changed, and the tests did not finish in ${SECONDS >= 60 ? Math.round(SECONDS / 60) + ' minutes' : SECONDS + ' seconds'}, so they are not passing yet.`;
  else if (ran.status === 'broke') result.sentence = `${who} changed, and the test run broke before running a test, so nothing about them is checked.`;
  else {
    result.counts = { passed: ran.passed, failed: ran.failed, total: ran.total };
    const words = ran.failed ? `${ran.failed} failed, ${ran.passed} passed` : `${ran.passed} passed`;
    result.sentence = `SipNShip ran the tests for ${who}: ${ran.status === 'passed' ? 'PASSED' : 'FAILED'} (${words}).`;
  }
  if (ran.sandbox !== undefined) { // tests were started: where, always said
    result.sandbox = ran.sandbox;
    result.sentence += ' ' + sandbox.words(ran.sandbox, ran.why);
  }
  return result;
}

module.exports = { check, changedCode, testsFor, defaultBase, runVitest, CODE, TEST };

if (require.main === module) {
  const args = process.argv.slice(2);
  const at = args.indexOf('--base');
  const base = at >= 0 ? args.splice(at, 2)[1] : null;
  const [folder, ...files] = args;
  if (!folder) { process.stderr.write('usage: run-tests.js FOLDER [--base REF] [FILE...]\n'); process.exit(2); }
  process.stdout.write(JSON.stringify(check(path.resolve(folder), base, files)) + '\n');
}
