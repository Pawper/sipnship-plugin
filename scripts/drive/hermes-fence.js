'use strict';
// Proof that the fence round a Hermes round's copy is on, before the model is given the job and with no model call:
// Hermes's own Python loads the round's profile and its plugins, and its own before-tool dispatcher is asked about calls it
// never runs (hermes-fence-probe.py); the profile's own settings are read for the language servers and tool servers.
// Anything but a clear yes is no: the round does not start. The Hermes version is asked every time and named in a refusal;
// what this was read against is kept, so a different version is visible, and is asked again, never assumed.

const path = require('path');
const { spawnSync } = require('child_process');

const PROBE = path.join(__dirname, 'hermes-fence-probe.py');
/** The Hermes this was read against (its install stamp's commit, first ten characters). */
const READ_AGAINST = 'b3bd10b8ad';

const WORDS = {
  read_outside: 'a read outside the copy is not refused',
  write_outside: 'a write outside the copy is not refused',
  patch_outside: 'a patch outside the copy is not refused',
  search_outside: 'a search outside the copy is not refused',
  terminal: 'other tools are not refused',
  git_file: "git's own file is not refused",
  write_not_named: 'a write to a file the issue does not name is not refused',
  inside_goes_through: 'a write to the named file is refused',
  relative_made_absolute: 'a relative path is not handed back as an absolute one',
  language_servers_off: 'the language servers are not shown to be off',
  no_tool_server: 'a tool server could start',
};

/** {ok, why, version, readAgainst}. `python` is Hermes's own; `env` is the round's; `names` the files the issue names; `run` is spawnSync, replaced in tests. */
function proveFence({ python, copy, env = {}, names = [], run = spawnSync }) {
  const full = { ...(('PATH' in env || 'Path' in env) ? {} : process.env), ...env, SIPNSHIP_FENCE_COPY: copy, SIPNSHIP_FENCE_NAMES: JSON.stringify(names.length ? names : (env.SIPNSHIP_FENCE_NAMES ? JSON.parse(env.SIPNSHIP_FENCE_NAMES) : ['fence-probe.ts'])) };
  let said;
  try {
    const first = JSON.parse(full.SIPNSHIP_FENCE_NAMES)[0] || '';
    const r = run(python, [PROBE, copy, first], { cwd: copy, env: full, encoding: 'utf8', timeout: 120000 });
    if (!r || r.status !== 0) return { ok: false, why: 'the fence could not be asked about: its check did not finish' };
    said = JSON.parse(String(r.stdout).trim().split('\n').pop());
  } catch { return { ok: false, why: 'the fence could not be asked about: its answer could not be read' }; }
  const version = typeof said.version === 'string' ? said.version : 'unknown';
  const failed = Object.keys(WORDS).filter((k) => said[k] !== true);
  const known = version.includes(READ_AGAINST);
  if (failed.length) return { ok: false, version, readAgainst: READ_AGAINST, why: `the fence is not on: ${failed.map((k) => WORDS[k]).join('; ')} (Hermes ${version}${known ? '' : `, not the version this was read against, ${READ_AGAINST}`})` };
  return { ok: true, version, readAgainst: READ_AGAINST, sameVersion: known };
}

module.exports = { proveFence, PROBE, READ_AGAINST };
