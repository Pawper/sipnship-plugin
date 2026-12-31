'use strict';
// Proof that the fence round a Hermes round's copy is on, before the model is given the job and with no model call:
// Hermes's own Python loads the round's profile and its plugins, and its own before-tool dispatcher is asked about calls it
// never runs (hermes-fence-probe.py); the profile's own settings are read for the language servers and tool servers.
// Anything but a clear yes is no: the round does not start. The Hermes version is asked every time and named in a refusal;
// what this was read against is kept, so a different version is visible, and is asked again, never assumed.

const path = require('path');
const { spawnSync } = require('../../console/child');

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
  model_is_the_chosen_one: 'the model and provider Hermes would use are not the chosen ones',
  no_fallback: 'a fallback model is set',
  no_plugin_but_ours: 'a plugin other than SipNShip\'s is enabled',
  root_of_our_own: 'the Hermes root is not SipNShip\'s own empty one, so saved sign-ins could be reached',
  resolver_lands_on_the_chosen_one: 'Hermes\'s own resolver does not land on the chosen provider, address and key',
  no_key_but_the_chosen_ones: 'a key other than the chosen provider\'s is loaded',
  no_sign_in_file_in_the_profile: 'the profile holds a sign-in file',
};

/** {ok, why, version, readAgainst}. `python` is Hermes's own; `env` is the round's; `names` the files the issue names; `run` is spawnSync, replaced in tests. */
function proveFence({ python, copy, env = {}, names = [], expect = {}, run = spawnSync }) {
  const full = { ...(('PATH' in env || 'Path' in env) ? {} : process.env), ...env, SIPNSHIP_FENCE_COPY: copy, SIPNSHIP_EXPECT_PROVIDER: expect.provider || '', SIPNSHIP_EXPECT_MODEL: expect.model || '', SIPNSHIP_EXPECT_KEY: expect.key || '', SIPNSHIP_EXPECT_BASE_URL: expect.base_url || '', SIPNSHIP_EXPECT_ROOT: expect.root || '', SIPNSHIP_BLOCKED_VALUE: require('../../hooks/node/no-sign-in.js').BLOCKED, SIPNSHIP_FENCE_NAMES: JSON.stringify(names.length ? names : (env.SIPNSHIP_FENCE_NAMES ? JSON.parse(env.SIPNSHIP_FENCE_NAMES) : ['fence-probe.ts'])) };
  let said;
  try {
    const first = JSON.parse(full.SIPNSHIP_FENCE_NAMES)[0] || '';
    const r = run(python, [PROBE, copy, first], { cwd: copy, env: full, encoding: 'utf8', timeout: 120000 });
    if (!r || r.status !== 0) return { ok: false, why: 'the fence could not be asked about: its check did not finish' };
    said = JSON.parse(String(r.stdout).trim().split('\n').pop());
  } catch { return { ok: false, why: 'the fence could not be asked about: its answer could not be read' }; }
  return judge(said);
}

/** The answers the probe gave, judged: {ok, why, version, readAgainst, no, answers}. Anything but a clear yes is no. */
function judge(said) {
  said = said || {};
  const version = typeof said.version === 'string' ? said.version : 'unknown';
  const failed = Object.keys(WORDS).filter((k) => said[k] !== true);
  const answers = Object.fromEntries(Object.keys(WORDS).map((k) => [k, said[k] === true]));
  const known = version.includes(READ_AGAINST);
  if (failed.length) return { ok: false, version, readAgainst: READ_AGAINST, no: failed, answers, why: `the fence is not on: ${failed.map((k) => WORDS[k]).join('; ')} (Hermes ${version}${known ? '' : `, not the version this was read against, ${READ_AGAINST}`})` };
  return { ok: true, version, readAgainst: READ_AGAINST, sameVersion: known, no: [], answers };
}

module.exports = { proveFence, judge, PROBE, READ_AGAINST };
