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

function environment() {
  const blocked = [['credential.helper', ''], ['url.sipnship-blocked://.pushInsteadOf', 'https://github.com/'], ['url.sipnship-blocked://.pushInsteadOf', 'git@github.com:']];
  const env = {
    GH_TOKEN: 'blocked-by-sipnship', GITHUB_TOKEN: 'blocked-by-sipnship',
    GH_CONFIG_DIR: path.join(os.tmpdir(), 'sipnship-no-sign-in').replace(/\\/g, '/'),
    GIT_TERMINAL_PROMPT: '0', GCM_INTERACTIVE: 'never', GIT_ASKPASS: 'false', GIT_SSH_COMMAND: 'false',
    GIT_CONFIG_COUNT: String(blocked.length),
  };
  blocked.forEach(([key, value], i) => { env[`GIT_CONFIG_KEY_${i}`] = key; env[`GIT_CONFIG_VALUE_${i}`] = value; });
  return env;
}

module.exports = { reason, environment };
if (require.main === module) process.stdout.write(JSON.stringify(environment()));
