'use strict';
// The caller's side of box.sh: whether the tests of an agent's code can run in a sandbox on this machine, how to start
// them there, and the plain words for the result either way. Nothing here pretends: a run without a sandbox says so.

const fs = require('fs');
const path = require('path');
const { spawnSync } = require('../../console/child');

const SCRIPT = path.join(__dirname, 'box.sh').replace(/\\/g, '/');

const WHY = {
  'not-linux': 'this computer is not running Linux (a Windows builder gets a sandbox through WSL)',
  'no-sandbox': 'bubblewrap is not installed here',
  'no-timeout': 'the timeout program is not installed here',
  'cannot-start': 'a sandbox cannot start here (user namespaces may be off)',
  'unfinished': 'the sandbox could not be set up here',
  'no-packages': 'the copy\'s installed packages are not an ordinary folder inside it',
};

let machine; // [ok, why]: asked once per process

/** {ok: true} when a sandbox can start for this folder here, else {ok: false, why: a word, words: plain words}. */
function available(folder) {
  if (!machine) {
    let why = null;
    if (process.env.BOX_WHY) why = Object.keys(WHY).includes(process.env.BOX_WHY) && process.env.BOX_WHY !== 'no-packages' ? process.env.BOX_WHY : 'unfinished'; // a test's stand-in for a machine without one
    else if (process.platform !== 'linux') why = 'not-linux';
    else {
      const r = spawnSync('sh', [SCRIPT, 'can-box'], { encoding: 'utf8', timeout: 30000, env: process.env });
      if (r.error) why = 'unfinished';
      else if (r.status !== 0) why = String(r.stdout || '').trim() || 'unfinished';
    }
    machine = [why === null, why];
  }
  if (!machine[0]) return { ok: false, why: machine[1], words: WHY[machine[1]] || WHY.unfinished };
  if (folder) {
    try {
      const nm = fs.lstatSync(path.join(folder, 'node_modules'));
      if (!nm.isDirectory()) return { ok: false, why: 'no-packages', words: WHY['no-packages'] };
    } catch { /* no packages at all: the caller says "not run" before it gets here */ }
  }
  return { ok: true };
}

/** Runs CMD ARGS in the sandbox on FOLDER (its only writable place), its packages laid over node_modules. spawnSync's result. */
function run(folder, cmd, args, { seconds }) {
  const nm = path.join(folder, 'node_modules');
  return spawnSync('sh', [SCRIPT, 'box', folder, fs.existsSync(nm) ? nm : '', cmd, ...args], {
    encoding: 'utf8', env: { ...process.env, BOX_SECONDS: String(seconds) }, timeout: (seconds + 30) * 1000, killSignal: 'SIGKILL',
  });
}

/** The sentence that says where the tests ran. Always said when tests ran. */
function words(sandboxed, why) {
  return sandboxed
    ? 'They ran in a sandbox: no network, no sign-in, and nothing to read or change but this copy.'
    : `They ran WITHOUT a sandbox (${why || WHY.unfinished}), on this computer's own account with no sign-in in their environment.`;
}

module.exports = { available, run, words, WHY };

if (require.main === module) process.stdout.write(JSON.stringify(available(process.argv[2])) + '\n');
