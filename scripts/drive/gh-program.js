'use strict';
// The one place the drive's Node code starts `gh` (specs/046, rule 6). A test hands in a stand-in program here, so
// the real readers run from GitHub's own JSON shape with only the outside program faked. SIPNSHIP_GH names a stand-in
// that is a shell script (a recorded look's, a test's): Node on Windows cannot start one found on the path, so it is
// run with sh.

const { spawnSync } = require('../../console/child');

let program = null;

/** The program a call starts now: the one handed to use(), else SIPNSHIP_GH run with sh, else gh. */
function current(env = process.env) {
  if (program) return program;
  return env.SIPNSHIP_GH ? { command: 'sh', prefix: [env.SIPNSHIP_GH] } : { command: 'gh', prefix: [] };
}

/** Use another program for `gh` (tests): { command, prefix }. Returns the one it replaced. */
function use(p) { const old = program; program = p || null; return old; }

/** Runs `gh` with ARGS in ROOT; the result is spawnSync's. */
function gh(root, args, options = {}) {
  const { command, prefix } = current(options.env);
  return spawnSync(command, [...prefix, ...args], { cwd: root, encoding: 'utf8', timeout: 60000, ...options });
}

module.exports = { gh, use, current };
