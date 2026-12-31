'use strict';
// A code change is sent up only with a new test that fails without it. Run here by SipNShip, never taken from a model.
// One script for every agent runtime: it prints one line of JSON.
//
//   node failing-first.js FOLDER [--base REF]
//
// Three runs of the changed test files: the change as it stands (they must pass), everything as it was (to know
// which tests are old), then the new tests against the old code (at least one new test must fail there, or its
// file must be unable to load there). A change with no code in it needs no such test and is let through.
// This cannot tell whether the new test asks for the right thing: the model writes it too.
// A file that must not be there during a run is moved aside and put back, never deleted.

const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawnSync } = require('../../console/child');
const { runVitest, defaultBase, TEST, CODE } = require('./run-tests.js');
const noRun = require('./no-run-here.js');
const sandbox = require('./box.js');

let ranTests = false; // whether the last check started any tests, so its result says where they ran only then

const SUPPORT = /(^|\/)(test|tests)\//; // helpers and fixtures travel with the tests, not with the code

function git(folder, args) {
  const r = spawnSync('git', ['-C', folder, '-c', 'core.fsmonitor=false', ...args], { encoding: 'utf8', timeout: 60000 });
  return r.status === 0 ? r.stdout : null;
}

function changedFiles(folder, base) {
  const lines = (t) => (t || '').split('\n').filter(Boolean);
  return [...new Set([...lines(git(folder, ['diff', '--no-ext-diff', '--no-textconv', '--name-only', '--no-renames', base])), ...lines(git(folder, ['ls-files', '-o', '--exclude-standard']))])].sort();
}

function before(folder, base, p) {
  const r = spawnSync('git', ['-C', folder, 'show', `${base}:${p}`], { timeout: 60000 });
  return r.status === 0 ? r.stdout : null;
}

function now(folder, p) {
  try { return fs.readFileSync(path.join(folder, p)); } catch { return null; }
}

function put(folder, p, data, aside) {
  const full = path.join(folder, p);
  if (data === null) {
    if (fs.existsSync(full)) fs.renameSync(full, path.join(aside, `${fs.readdirSync(aside).length}-${path.basename(p)}`));
    return;
  }
  fs.mkdirSync(path.dirname(full), { recursive: true });
  fs.writeFileSync(full, data);
}

/** Why this change has no new test that fails without it, or null when it has one. */
function missing(folder, base, paths) {
  if (noRun.marked()) return noRun.SENTENCE; // a Hermes round: nothing an agent wrote runs on this computer
  const tests = paths.filter((p) => TEST.test(p) && fs.existsSync(path.join(folder, p)));
  const code = paths.filter((p) => !TEST.test(p) && !SUPPORT.test(p) && CODE.test(p));
  if (!code.length) return null;
  if (!tests.length) return 'it adds no test, and SipNShip sends only a change with a new test that fails without it';
  const mine = Object.fromEntries(paths.map((p) => [p, now(folder, p)]));
  const theirs = Object.fromEntries(paths.map((p) => [p, before(folder, base, p)]));
  const aside = fs.mkdtempSync(path.join(os.tmpdir(), 'sipnship-proof-'));
  try {
    const withIt = runVitest(folder, tests);
    ranTests = withIt.status !== 'not-run' && withIt.status !== 'refused';
    if (withIt.status === 'not-run') throw new Error('the tests cannot be run here');
    if (withIt.status !== 'passed') return 'its tests do not pass with the change';
    let old = {};
    let without;
    try {
      for (const p of paths) put(folder, p, theirs[p], aside);
      const existing = tests.filter((p) => theirs[p] !== null);
      if (existing.length) old = runVitest(folder, existing).cases || {};
      for (const p of paths) if (!code.includes(p)) put(folder, p, mine[p], aside); // tests and their helpers stay, the code goes back
      without = runVitest(folder, tests);
    } finally {
      for (const p of paths) put(folder, p, mine[p], aside);
    }
    if (without.status === 'not-run' || without.status === 'timeout') throw new Error('the run without the change did not finish');
    const fresh = Object.keys(withIt.cases).filter((k) => withIt.cases[k] === 'passed' && !(k in old));
    if (!fresh.length) return 'it adds no new test (changing what an old test expects does not count)';
    const loaded = new Set(without.loaded || []);
    const shows = fresh.some((k) => (without.cases || {})[k] === 'failed' || !loaded.has(k.split('\u0000')[0]));
    if (without.status === 'passed' || !shows) return 'its new test passes without the change, so it does not show the change does anything';
    return null;
  } catch (error) {
    return `SipNShip could not check that its new test fails without the change (${String(error.message).slice(0, 150)})`;
  }
}

function check(folder, base) {
  if (noRun.marked()) return { verdict: 'refused', reason: noRun.SENTENCE, sentence: noRun.SENTENCE };
  const paths = changedFiles(folder, base || defaultBase(folder));
  if (!paths.some((p) => !TEST.test(p) && !SUPPORT.test(p) && CODE.test(p))) {
    return { verdict: 'not-needed', reason: null, sentence: 'No code changed, so no new test is needed.' };
  }
  ranTests = false;
  const why = missing(folder, base || defaultBase(folder), paths);
  const box = sandbox.available(folder); // the runs above all went where this says, so the result says it too
  const where = ranTests ? ' ' + sandbox.words(box.ok, box.words) : ''; // said only when tests were started
  return why
    ? { verdict: 'missing', reason: why, sandbox: box.ok, sentence: `SipNShip found no proof for this change: ${why}.${where}` }
    : { verdict: 'proven', reason: null, sandbox: box.ok, sentence: `A new test fails without this change and passes with it, shown by SipNShip's own run.${where}` };
}

module.exports = { check, missing, changedFiles };

if (require.main === module) {
  const args = process.argv.slice(2);
  const at = args.indexOf('--base');
  const base = at >= 0 ? args.splice(at, 2)[1] : null;
  if (!args[0]) { process.stderr.write('usage: failing-first.js FOLDER [--base REF]\n'); process.exit(2); }
  process.stdout.write(JSON.stringify(check(path.resolve(args[0]), base)) + '\n');
}
