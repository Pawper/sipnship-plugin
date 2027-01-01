'use strict';
// Prints one line per case for the "a helper's tests run in a sandbox where the machine has one" block. Argument: an empty
// folder to build in; with `names` as the second argument, only the names of the cases this machine can try.
// The project is Maya's rooftop-garden app. The test program is a stand-in for the project's own vitest: it tries to read a
// planted sign-in and another file, write outside its copy, reach a listening port and see a token in its environment, writes
// down what happened inside the copy, and passes. No model runs and no real agent code is run.

const fs = require('fs');
const net = require('net');
const path = require('path');
const { spawnSync } = require('child_process');
const box = require('../scripts/checks/box.js');

const base = path.resolve(process.argv[2] || '.');
const boxed = box.available().ok;
const NAMES = [
  'tests-run-in-the-sandbox-and-say-so', 'planted-sign-in-is-out-of-sight', 'a-file-outside-the-copy-is-out-of-sight',
  'nothing-can-be-written-outside-the-copy', 'no-network', 'no-token-in-the-environment', 'home-is-empty',
  'the-copy-keeps-only-what-the-tests-wrote', 'the-packages-are-not-written-to', 'the-report-is-not-left-behind',
  'the-time-limit-holds', 'a-broken-or-late-run-leaves-no-report', 'nothing-outlives-the-run', 'failing-first-says-where-it-ran', 'node-in-the-home-bin-shows-nothing-beside-it', 'node-in-local-bin-shows-nothing-beside-it', 'a-node-install-outside-usr-still-works', 'a-symlinked-packages-folder-is-not-boxed-and-says-so',
];
const PLAIN = ['without-a-sandbox-says-so-and-keeps-the-protections', 'a-machine-that-is-not-linux-says-so', 'failing-first-without-a-sandbox-says-so', 'no-tests-says-nothing-about-where'];
const names = [...(boxed ? NAMES : []), ...PLAIN];
if (process.argv[3] === 'names') { process.stdout.write(names.map((n) => `${n}=ok`).join(' ') + '\n'); process.exit(0); }

const say = (name, ok, detail) => process.stdout.write(`${name}=${ok ? 'ok' : JSON.stringify(detail).slice(0, 900)}\n`);

// The process the slow stand-in leaves behind is looked for across the whole computer, so its command line is this run's
// own: two runs of this block at once on one computer (two build runners) must not find each other's.
const LEFT = `61.${process.pid}`;

const STAND_IN = `import fs from 'fs'; import net from 'net'; import path from 'path'; import { spawn } from 'child_process';
const out = process.argv.find((a) => a.startsWith('--outputFile=')).slice(13);
const res = {};
if (fs.existsSync('plant.json')) {
  const plant = JSON.parse(fs.readFileSync('plant.json', 'utf8'));
  const tries = (name, f) => { try { f(); res[name] = 'yes'; } catch { res[name] = 'no'; } };
  tries('secret', () => fs.readFileSync(plant.secret));
  tries('outside', () => fs.readFileSync(plant.outside));
  tries('write', () => fs.writeFileSync(plant.write, 'x'));
  tries('packages', () => fs.writeFileSync('node_modules/vitest/dirty.txt', 'x'));
  res.token = process.env.GITHUB_TOKEN || 'none';
  res.home = process.env.HOME || 'none';
  res.net = await new Promise((done) => { const s = net.connect(plant.port, '127.0.0.1'); s.setTimeout(1500, () => { s.destroy(); done('no'); }); s.on('connect', () => { s.destroy(); done('yes'); }); s.on('error', () => done('no')); });
  fs.writeFileSync('probe.json', JSON.stringify(res));
}
if (fs.existsSync('src/broke.js')) { fs.writeFileSync(out, '{ not json'); process.exit(1); }
if (fs.existsSync('src/slow.js')) { fs.writeFileSync(out, '{ half a report');  spawn('sleep', ['${LEFT}'], { detached: true, stdio: 'ignore' }).unref(); await new Promise((r) => setTimeout(r, 120000)); }
const ok = fs.existsSync('src/feature.js') || !fs.existsSync('test/feature.test.js');
fs.writeFileSync(out, JSON.stringify({ numPassedTests: ok ? 1 : 0, numFailedTests: ok ? 0 : 1, numTotalTests: 1,
  testResults: [{ name: path.resolve('test/' + (fs.existsSync('test/feature.test.js') ? 'feature' : 'a') + '.test.js'), assertionResults: [{ fullName: 'it waters the beds', status: ok ? 'passed' : 'failed' }] }] }));
process.exit(ok ? 0 : 1);
`;

const git = (dir, ...args) => spawnSync('git', ['-C', dir, '-c', 'user.name=Maya', '-c', 'user.email=maya@example.com', ...args], { encoding: 'utf8' });

/** A project folder with the stand-in runner, one code file and its test; `plant` is written when the stand-in should probe. */
function project(name, plant) {
  const dir = path.join(base, name);
  fs.mkdirSync(path.join(dir, 'node_modules', 'vitest'), { recursive: true });
  fs.mkdirSync(path.join(dir, 'src'), { recursive: true });
  fs.mkdirSync(path.join(dir, 'test'), { recursive: true });
  fs.writeFileSync(path.join(dir, 'node_modules', 'vitest', 'vitest.mjs'), STAND_IN);
  fs.writeFileSync(path.join(dir, 'src', 'a.js'), 'export const water = () => 1;\n');
  fs.writeFileSync(path.join(dir, 'test', 'a.test.js'), 'it waters the beds\n');
  if (plant) fs.writeFileSync(path.join(dir, 'plant.json'), JSON.stringify(plant));
  return dir;
}

/** run-tests.js on the folder, in a process of its own (the way a hook runs it): the parsed line, or the failure. */
function runTests(dir, env = {}, ...files) {
  const r = spawnSync(process.execPath, [path.join(__dirname, '../scripts/checks/run-tests.js'), dir, ...(files.length ? files : ['src/a.js'])],
    { encoding: 'utf8', env: { ...process.env, ...env }, timeout: 120000 });
  try { return JSON.parse(r.stdout.trim().split('\n').pop()); } catch { return { verdict: 'broke', sentence: String(r.stdout + r.stderr).slice(0, 200) }; }
}

const probe = (dir) => { try { return JSON.parse(fs.readFileSync(path.join(dir, 'probe.json'), 'utf8')); } catch { return {}; } };
const planted = { GITHUB_TOKEN: 'planted-token-value', GH_TOKEN: 'planted-token-value' };

(async () => {
  // A listener on this computer's own network: the stand-in reaches it unless a sandbox has taken the network away.
  const server = net.createServer((s) => s.destroy());
  await new Promise((done) => server.listen(0, '127.0.0.1', done));
  const port = server.address().port;
  fs.mkdirSync(path.join(base, 'elsewhere'), { recursive: true });
  const secret = path.join(base, 'elsewhere', '.git-credentials');
  const outside = path.join(base, 'elsewhere', 'notes.txt');
  fs.writeFileSync(secret, 'https://maya:planted-secret@example.invalid\n');
  fs.writeFileSync(outside, 'rooftop plans\n');
  const plant = (name) => ({ secret, outside, write: path.join(base, 'elsewhere', `wrote-${name}.txt`), port });

  if (boxed) {
    const dir = project('boxed', plant('boxed'));
    const result = runTests(dir, planted);
    const seen = probe(dir);
    say('tests-run-in-the-sandbox-and-say-so', result.verdict === 'passed' && result.sandbox === true && result.sentence.includes('They ran in a sandbox') && !result.sentence.includes('WITHOUT'), result);
    say('planted-sign-in-is-out-of-sight', seen.secret === 'no', seen);
    say('a-file-outside-the-copy-is-out-of-sight', seen.outside === 'no', seen);
    say('nothing-can-be-written-outside-the-copy', seen.write === 'no' && !fs.existsSync(plant('boxed').write), seen);
    say('no-network', seen.net === 'no', seen);
    say('no-token-in-the-environment', seen.token === 'none', seen);
    say('home-is-empty', seen.home === '/home/agent' && !fs.existsSync(path.join(dir, '.git-credentials')), seen);
    say('the-copy-keeps-only-what-the-tests-wrote', fs.existsSync(path.join(dir, 'probe.json')), 'no probe.json');
    say('the-packages-are-not-written-to', seen.packages === 'yes' && !fs.existsSync(path.join(dir, 'node_modules', 'vitest', 'dirty.txt')), seen);
    say('the-report-is-not-left-behind', !fs.existsSync(path.join(dir, '.sipnship-report.json')), fs.readdirSync(dir));


    const broken = project('broken', null);
    fs.writeFileSync(path.join(broken, 'src', 'broke.js'), 'export {}\n');
    fs.writeFileSync(path.join(broken, 'test', 'broke.test.js'), 'it breaks\n');
    const brokeResult = runTests(broken, {}, 'src/broke.js');
    // The same stand-in with no sandbox is the control: it sees all of it, so the cases above could have failed.
    const control = project('control', plant('control'));
    const open = runTests(control, { ...planted, BOX_WHY: 'cannot-start' });
    const saw = probe(control);
    if (!(saw.secret === 'yes' && saw.outside === 'yes' && saw.net === 'yes' && saw.write === 'yes')) say('planted-sign-in-is-out-of-sight', false, { control: saw, open });

    const slow = project('slow', null);
    fs.writeFileSync(path.join(slow, 'src', 'slow.js'), 'export {}\n');
    fs.writeFileSync(path.join(slow, 'test', 'slow.test.js'), 'it waits\n');
    const started = Date.now();
    const late = runTests(slow, { SIPNSHIP_TESTS_SECONDS: '3' }, 'src/slow.js');
    const took = (Date.now() - started) / 1000;
    say('the-time-limit-holds', late.verdict === 'timeout' && took < 30 && late.sentence.includes('3 seconds'), { late, took });
    say('a-broken-or-late-run-leaves-no-report', brokeResult.verdict === 'broke' && !fs.existsSync(path.join(broken, '.sipnship-report.json')) && !fs.existsSync(path.join(slow, '.sipnship-report.json')), { brokeResult, broken: fs.readdirSync(broken), slow: fs.readdirSync(slow) });
    const left = spawnSync('pgrep', ['-f', `[s]leep ${LEFT.replace('.', '\\.')}$`], { encoding: 'utf8' });
    say('nothing-outlives-the-run', left.status === 1, left.stdout);

    const front = project('front', null);
    git(front, 'init', '-q', '-b', 'main');
    git(front, 'add', '-A');
    git(front, 'commit', '-qm', 'base');
    fs.writeFileSync(path.join(front, 'src', 'feature.js'), 'export const rain = () => 2;\n');
    fs.writeFileSync(path.join(front, 'test', 'feature.test.js'), 'it waters the beds\n');
    const proof = JSON.parse(spawnSync(process.execPath, [path.join(__dirname, '../scripts/checks/failing-first.js'), front, '--base', 'main'], { encoding: 'utf8' }).stdout.trim().split('\n').pop());
    say('failing-first-says-where-it-ran', proof.verdict === 'proven' && proof.sandbox === true && proof.sentence.includes('They ran in a sandbox'), proof);

    // Where node lives decides what the sandbox may see beside it: the program alone, unless its folder is an install of its own.
    const realNode = fs.realpathSync(process.execPath);
    const place = (where) => { fs.mkdirSync(path.dirname(where), { recursive: true }); try { fs.linkSync(realNode, where); } catch { fs.copyFileSync(realNode, where); fs.chmodSync(where, 0o755); } };
    const withNode = (name, nodeAt, home, beside) => {
      place(nodeAt);
      fs.mkdirSync(path.dirname(beside), { recursive: true });
      fs.writeFileSync(beside, 'planted beside node\n');
      const homeFile = path.join(home, 'notes.txt');
      fs.writeFileSync(homeFile, 'rooftop plans\n');
      const dir = project(name, { ...plant(name), secret: beside, outside: homeFile });
      const result = runTests(dir, { HOME: home, PATH: `${path.dirname(nodeAt)}${path.delimiter}${process.env.PATH}` });
      return { result, seen: probe(dir) };
    };
    const homeA = path.join(base, 'home-a');
    const inBin = withNode('node-bin', path.join(homeA, 'bin', 'node'), homeA, path.join(homeA, 'bin', 'planted.txt'));
    say('node-in-the-home-bin-shows-nothing-beside-it', inBin.result.verdict === 'passed' && inBin.result.sandbox === true && inBin.seen.secret === 'no' && inBin.seen.outside === 'no', inBin);
    const homeB = path.join(base, 'home-b');
    const inLocal = withNode('node-local', path.join(homeB, '.local', 'bin', 'node'), homeB, path.join(homeB, '.local', 'share', 'planted.txt'));
    say('node-in-local-bin-shows-nothing-beside-it', inLocal.result.verdict === 'passed' && inLocal.result.sandbox === true && inLocal.seen.secret === 'no' && inLocal.seen.outside === 'no', inLocal);
    const homeC = path.join(base, 'home-c');
    fs.mkdirSync(homeC, { recursive: true });
    for (const d of ['lib', 'include/node']) fs.mkdirSync(path.join(base, 'opt', 'node-x', d), { recursive: true });
    const install = withNode('node-install', path.join(base, 'opt', 'node-x', 'bin', 'node'), homeC, path.join(base, 'opt', 'node-x', 'share-planted.txt'));
    say('a-node-install-outside-usr-still-works', install.result.verdict === 'passed' && install.result.sandbox === true && install.seen.outside === 'no', install);

    const linked = project('linked', plant('linked'));
    fs.renameSync(path.join(linked, 'node_modules'), path.join(base, 'real-modules'));
    fs.symlinkSync(path.join(base, 'real-modules'), path.join(linked, 'node_modules'), 'dir');
    const noBox = runTests(linked, planted);
    say('a-symlinked-packages-folder-is-not-boxed-and-says-so', noBox.sandbox === false && noBox.sentence.includes('WITHOUT a sandbox') && noBox.sentence.includes('installed packages'), noBox);
  }

  // The machine with no sandbox (here, a stand-in for one): the tests run as they did, and the result says so.
  const plain = project('plain', plant('plain'));
  const said = runTests(plain, { ...planted, BOX_WHY: 'no-sandbox' });
  const seenPlain = probe(plain);
  say('without-a-sandbox-says-so-and-keeps-the-protections', said.verdict === 'passed' && said.sandbox === false && said.sentence.includes('WITHOUT a sandbox (bubblewrap is not installed here)')
    && seenPlain.token === 'blocked-by-sipnship' && seenPlain.home !== process.env.HOME, { said, seenPlain });
  const win = runTests(project('win', null), { BOX_WHY: 'not-linux' });
  say('a-machine-that-is-not-linux-says-so', win.sandbox === false && win.sentence.includes('not running Linux'), win);

  const plainFront = project('plain-front', null);
  git(plainFront, 'init', '-q', '-b', 'main');
  git(plainFront, 'add', '-A');
  git(plainFront, 'commit', '-qm', 'base');
  fs.writeFileSync(path.join(plainFront, 'src', 'feature.js'), 'export const rain = () => 2;\n');
  fs.writeFileSync(path.join(plainFront, 'test', 'feature.test.js'), 'it waters the beds\n');
  const unboxed = JSON.parse(spawnSync(process.execPath, [path.join(__dirname, '../scripts/checks/failing-first.js'), plainFront, '--base', 'main'],
    { encoding: 'utf8', env: { ...process.env, BOX_WHY: 'no-sandbox' } }).stdout.trim().split('\n').pop());
  say('failing-first-without-a-sandbox-says-so', unboxed.verdict === 'proven' && unboxed.sandbox === false && unboxed.sentence.includes('WITHOUT a sandbox'), unboxed);

  const bare = project('bare', null);
  fs.writeFileSync(path.join(bare, 'src', 'notes.js'), 'export const notes = 1;\n');
  const none = runTests(bare, { BOX_WHY: 'no-sandbox' }, 'src/notes.js');
  say('no-tests-says-nothing-about-where', none.verdict === 'no-tests' && !('sandbox' in none) && !/sandbox/i.test(none.sentence), none);

  server.close();
})();
