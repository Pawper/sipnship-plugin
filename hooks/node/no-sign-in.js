'use strict';
// For an agent that holds no GitHub sign-in: SipNShip's own steps write to GitHub, never the agent.
//
// Two layers, because wording alone can be got around:
//   reason(cmd)    why a command is refused (run.js asks this first when SIPNSHIP_NO_SIGN_IN=1)
//   environment()  settings that put the sign-in out of reach of whatever the command goes on to run
// `node no-sign-in.js` prints environment() as JSON, for an adapter written in another language.

const os = require('os');
const path = require('path');

const GIT = String.raw`\bgit(?:\.exe)?["']?(?:\s+-[Cc]\s+(?:"[^"]*"|'[^']*'|\S+)|\s+--?[\w-]+(?:=\S+)?)*\s+`;
const GH = String.raw`(?:^|[;&|(\s/\\])gh(?:\.exe)?["']?\s+`;
const RULES = [
  ['pushing', GIT + String.raw`(?:push|send-pack)\b`],
  ['changing where a copy pushes', GIT + String.raw`remote\s+(?:add|set-url|rename|remove|rm)\b`],
  ["changing git's sign-in or addresses", GIT + String.raw`config\b[^;&|\n]*\b(?:remote\.|url\.|credential|alias\.)`],
  ['writing to GitHub', GH + String.raw`(?:auth|secret|variable|alias)\b`],
  ['writing to GitHub', GH + String.raw`(?:issue|pr|release|repo|workflow|run|label|project|ruleset|cache|gist)\s+(?:create|edit|close|reopen|merge|comment|delete|review|ready|upload|run|rerun|cancel|enable|disable|rename|archive|transfer|fork|sync|lock|unlock|pin|develop|item-\w+|field-\w+)\b`],
  ['writing to GitHub', GH + String.raw`api\b[^;&|\n]*\s(?:-X\s*(?!GET)|--method[\s=]+(?!GET)|-f\b|-F\b|--field\b|--raw-field\b|--input\b)`],
  ['writing to GitHub', String.raw`\b(?:issue-open|pr-open|state|merge-queue)\.sh\b|\bworktrees\.sh\s+close\b`],
  ['calling GitHub directly', String.raw`\b(?:curl|wget|Invoke-RestMethod|Invoke-WebRequest)\b[^;&|\n]*github`],
  ['restoring the sign-in', String.raw`\b(?:GH_TOKEN|GITHUB_TOKEN|GH_CONFIG_DIR|GIT_CONFIG\w*|GIT_SSH\w*|GIT_ASKPASS|SIPNSHIP_NO_SIGN_IN)\b|\benv\s+-i\b`],
].map(([what, pattern]) => [what, new RegExp(pattern, 'i')]);

/** The refusal's words, or null. */
function reason(cmd) {
  const hit = RULES.find(([, pattern]) => pattern.test(String(cmd || '')));
  return hit ? `Blocked because ${hit[0]} is not for an agent here: SipNShip does the GitHub steps. Leave your work in your folder and report it.` : null;
}

/** What GH_TOKEN and GITHUB_TOKEN hold in an agent's environment so that they find nothing real; the one place it is written. */
const BLOCKED = 'blocked-by-sipnship';

function environment() {
  const blocked = [['credential.helper', ''], ['url.sipnship-blocked://.pushInsteadOf', 'https://github.com/'], ['url.sipnship-blocked://.pushInsteadOf', 'git@github.com:']];
  const env = {
    GH_TOKEN: BLOCKED, GITHUB_TOKEN: BLOCKED,
    GH_CONFIG_DIR: path.join(os.tmpdir(), 'sipnship-no-sign-in').replace(/\\/g, '/'),
    GIT_TERMINAL_PROMPT: '0', GCM_INTERACTIVE: 'never', GIT_ASKPASS: 'false', GIT_SSH_COMMAND: 'false',
    GIT_CONFIG_COUNT: String(blocked.length),
  };
  blocked.forEach(([key, value], i) => { env[`GIT_CONFIG_KEY_${i}`] = key; env[`GIT_CONFIG_VALUE_${i}`] = value; });
  return env;
}

// Names that hold a sign-in of any kind: a token, secret, password, credential or private key, a GitHub, Claude or
// Anthropic setting, the drive's and the queue's own tokens, an SSH agent. A hosted model's own key (a name ending in
// API_KEY) is kept only for the Hermes agent that needs it to reach its model.
const SIGN_IN_NAME = /(^|_)(TOKENS?|SECRETS?|PASSWORDS?|PASSWD|OAUTH|CREDENTIALS?|PRIVATE_?KEY|ACCESS_?KEY)(_|$)|^(GH|GITHUB|CLAUDE|CLAUDECODE|ANTHROPIC|DRIVE|QUEUE)(_|$)|^SSH_AUTH_SOCK$/i;
// Any name ending in _KEY (an API key, a release key, a payment key) is a sign-in too; and a value that is an address with a
// password in it (postgres://user:pass@host) is one whatever its name.
const KEY_NAME = /_KEY$/i;
const ADDRESS_WITH_PASSWORD = /[a-z][a-z0-9+.-]*:\/\/[^/\s:@]*:[^/\s@]+@/i;

/** A copy of `env` with every sign-in taken out. `providerKeys` is the names of the one hosted-model key the agent that calls it needs; every other key goes. */
function scrub(env, { providerKeys = [] } = {}) {
  const keep = new Set((Array.isArray(providerKeys) ? providerKeys : []).map((n) => String(n).toUpperCase()));
  const out = {};
  for (const [name, value] of Object.entries(env || {})) {
    if (SIGN_IN_NAME.test(name)) continue;
    if (KEY_NAME.test(name) && !keep.has(name.toUpperCase())) continue;
    if (ADDRESS_WITH_PASSWORD.test(String(value))) continue;
    out[name] = value;
  }
  return out;
}

/**
 * An empty home folder for a program that must not find a saved sign-in: every place one is looked up from the home and
 * profile settings (HOME and USERPROFILE, HOMEDRIVE and HOMEPATH, APPDATA and LOCALAPPDATA on Windows, the XDG folders on
 * Linux, GitHub's, Claude's and npm's own settings) points into a fresh folder, so GitHub's, Claude's, npm's, git's, ssh's and
 * the cloud tools' saved logins are not found. The package caches stay where they were, because a cache holds no sign-in
 * and a test run needs it. A git name is given so a test that commits still can. `dir` is where to make it (a new temporary
 * folder when none is given); `from` is the environment the caches are read from. Never deleted; it is in the temporary folder.
 */
function emptyHome(dir, from = process.env, platform = process.platform) {
  const fs = require('fs');
  const home = dir || fs.mkdtempSync(path.join(os.tmpdir(), 'sipnship-home-'));
  const sub = (...p) => path.join(home, ...p);
  for (const p of [home, sub('AppData', 'Roaming'), sub('AppData', 'Local'), sub('.config'), sub('.local', 'share'), sub('.cache'), sub('.local', 'state')]) fs.mkdirSync(p, { recursive: true });
  const root = path.parse(home).root;
  // The caches as the programs would have found them from the real home, named outright now that the home moves.
  const real = from.HOME || from.USERPROFILE || os.homedir();
  const local = from.LOCALAPPDATA || path.join(real, 'AppData', 'Local');
  const cache = from.npm_config_cache || from.NPM_CONFIG_CACHE || (platform === 'win32' ? path.join(local, 'npm-cache') : path.join(real, '.npm'));
  const store = from.npm_config_store_dir || from.NPM_CONFIG_STORE_DIR || (platform === 'win32' ? path.join(local, 'pnpm', 'store') : platform === 'darwin' ? path.join(real, 'Library', 'pnpm', 'store') : path.join(from.XDG_DATA_HOME || path.join(real, '.local', 'share'), 'pnpm', 'store'));
  return {
    HOME: home, USERPROFILE: home, HOMEDRIVE: root.replace(/[\\/]+$/, ''), HOMEPATH: home.slice(root.length - 1).replace(/\//g, '\\'),
    APPDATA: sub('AppData', 'Roaming'), LOCALAPPDATA: sub('AppData', 'Local'),
    XDG_CONFIG_HOME: sub('.config'), XDG_DATA_HOME: sub('.local', 'share'), XDG_CACHE_HOME: sub('.cache'), XDG_STATE_HOME: sub('.local', 'state'),
    GH_CONFIG_DIR: sub('.config', 'gh'), CLAUDE_CONFIG_DIR: sub('.claude'),
    NPM_CONFIG_USERCONFIG: sub('.npmrc'), npm_config_userconfig: sub('.npmrc'),
    npm_config_cache: cache, npm_config_store_dir: store,
    GIT_AUTHOR_NAME: 'SipNShip helper', GIT_AUTHOR_EMAIL: 'helper@example.invalid', GIT_COMMITTER_NAME: 'SipNShip helper', GIT_COMMITTER_EMAIL: 'helper@example.invalid',
  };
}

module.exports = { reason, environment, scrub, emptyHome, BLOCKED };
// `--home DIR` adds the empty home (emptyHome) at DIR, for a helper's terminal: the settings above, and every sign-in lookup moved into
// it. Paths are written with forward slashes, which both a POSIX shell and Windows read.
if (require.main === module) {
  const at = process.argv.indexOf('--home');
  if (at < 0) process.stdout.write(JSON.stringify(environment()));
  else {
    const env = { ...emptyHome(process.argv[at + 1] || undefined), ...environment() };
    process.stdout.write(JSON.stringify(Object.fromEntries(Object.entries(env).map(([k, v]) => [k, String(v).replace(/\\/g, '/')]))));
  }
}
