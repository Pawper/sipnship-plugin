'use strict';
// The one place the drive's Hermes steps start `gh` (REST reads and notes only). A test hands in a stand-in program here, so
// the real readers run from GitHub's own JSON shape with only the outside program faked.

const { spawnSync } = require('child_process');

let program = { command: 'gh', prefix: [] };

/** Use another program for `gh` (tests): { command, prefix }. Returns the one it replaced. */
function use(p) { const old = program; program = p || { command: 'gh', prefix: [] }; return old; }

/** Runs `gh` with ARGS in ROOT; the result is spawnSync's. */
function gh(root, args, options = {}) {
  return spawnSync(program.command, [...program.prefix, ...args], { cwd: root, encoding: 'utf8', timeout: 60000, ...options });
}

module.exports = { gh, use };
