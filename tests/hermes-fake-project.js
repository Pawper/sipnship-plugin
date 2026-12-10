'use strict';
// A throwaway copy of Maya's rooftop-garden app with a stand-in test runner, for the cases of the Hermes checks.
// The runner understands a test file of lines like these, so no model and no packages are needed:
//   it NAME                          a test; it passes unless NAME holds FAIL
//   it NAME needs FILE has TEXT      a test that passes only while FILE holds TEXT
//   load FILE                        the whole file fails to load, with no test, unless FILE exists
// It also writes the GitHub token it was given into token-seen.txt, to show the sign-in was out of reach.

const fs = require('fs');
const path = require('path');
const { spawnSync } = require('child_process');

const RUNNER = `// stand-in for vitest
import fs from 'fs'; import path from 'path';
const a = process.argv.slice(2);
const out = a.find((x) => x.startsWith('--outputFile=')).slice(13);
const files = a.filter((x) => /\\.test\\./.test(x));
fs.writeFileSync('token-seen.txt', process.env.GH_TOKEN || 'none');
const run = (f) => {
  const lines = fs.readFileSync(f, 'utf8').split(/\\r?\\n/);
  const missing = lines.map((l) => /^load (\\S+)$/.exec(l)).find((m) => m && !fs.existsSync(m[1]));
  if (missing) return { name: path.resolve(f), status: 'failed', assertionResults: [] };
  return { name: path.resolve(f), assertionResults: lines.filter((l) => l.startsWith('it ')).map((l) => {
    const m = /^it (.*?)(?: needs (\\S+) has (.+))?$/.exec(l);
    const ok = m[2] ? fs.existsSync(m[2]) && fs.readFileSync(m[2], 'utf8').includes(m[3]) : !m[1].includes('FAIL');
    return { fullName: m[1], status: ok ? 'passed' : 'failed' };
  }) };
};
const results = files.map(run);
const all = results.flatMap((r) => r.assertionResults);
fs.writeFileSync(out, JSON.stringify({ numTotalTests: all.length, numPassedTests: all.filter((c) => c.status === 'passed').length, numFailedTests: all.filter((c) => c.status === 'failed').length, testResults: results }));
process.exit(all.some((c) => c.status === 'failed') || results.some((r) => r.status === 'failed') ? 1 : 0);
`;

module.exports = function fake(base) {
  base = path.resolve(base);
  const put = (folder, file, text) => { fs.mkdirSync(path.dirname(path.join(folder, file)), { recursive: true }); fs.writeFileSync(path.join(folder, file), text); };
  const git = (folder, ...args) => spawnSync('git', ['-C', folder, '-c', 'user.name=t', '-c', 'user.email=t@t', ...args], { encoding: 'utf8' });
  const say = (name, ok, got) => console.log(`${name}=${ok ? 'ok' : JSON.stringify(got)}`);

  /** A committed project; the old test only asks that the code still has water in it. */
  function project(name, withRunner) {
    const folder = path.join(base, name);
    fs.mkdirSync(folder, { recursive: true });
    git(folder, 'init', '-q', '-b', 'main');
    put(folder, 'packages/garden/src/water.ts', 'export const water = () => 1;\n');
    put(folder, 'packages/garden/src/notes.ts', 'export const notes = 1;\n');
    put(folder, 'packages/garden/test/water.test.ts', 'it waters the beds needs packages/garden/src/water.ts has water\n');
    if (withRunner) put(folder, 'node_modules/vitest/vitest.mjs', RUNNER);
    git(folder, 'add', '-A');
    git(folder, 'commit', '-q', '-m', 'start');
    return folder;
  }
  return { put, git, say, project, base, fs, path };
};
