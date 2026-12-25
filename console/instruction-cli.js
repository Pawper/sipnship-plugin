'use strict';
// `sipnship instruction ...`: the three calls the plugin makes on an instruction from the dashboard
// (specs/040-instructions), kept out of cli.js. Nothing here puts an instruction's words in an argument.
//
//   look  [--root DIR]                 asks what waits for this folder's repository and keeps what is new
//   hand                               the prompt hook: reads the hook's JSON from standard input and prints the
//                                      added words for the coordinator's turn (nothing for any other session)
//   say ID working|answered|stopped    the agent's own words from standard input; --asks marks a question

const fs = require('fs');
const tokens = require('./tokens');
const instructions = require('./instructions');

const readAll = () => { try { return fs.readFileSync(0, 'utf8'); } catch { return ''; } };

function repoOf(cwd, env) {
  try { return tokens.find(require('./connect').remoteRepo(cwd), env); } catch { return undefined; }
}

async function run({ rest, env = process.env, out = process.stdout, input = readAll, cwd = process.cwd() }) {
  const value = (name) => { const i = rest.indexOf(name); return i >= 0 ? rest[i + 1] : undefined; };
  const here = value('--root') || cwd;
  if (rest[0] === 'look') {
    const entry = repoOf(here, env);
    if (entry) await instructions.look({ env, repoId: entry.repoId });
    return;
  }
  if (rest[0] === 'hand') {
    let given = {};
    try { given = JSON.parse(input()); } catch { /* no input says nothing */ }
    const where = typeof given.cwd === 'string' && given.cwd ? given.cwd : here;
    const entry = repoOf(where, env);
    if (!entry) return;
    const added = instructions.hand({ env, repoId: entry.repoId, cwd: where, mainRoot: require('./wake').mainRoot, agent: given.session_id });
    if (added) out.write(`${JSON.stringify({ hookSpecificOutput: { hookEventName: 'UserPromptSubmit', additionalContext: added } })}\n`);
    return;
  }
  if (rest[0] === 'say') {
    const entry = repoOf(here, env) || tokens.find(value('--repo'), env);
    const said = entry ? await instructions.say({ env, repoId: entry.repoId, id: rest[1], what: rest[2], words: input(), asks: rest.includes('--asks'), agent: value('--agent') }) : 'none';
    out.write(said === 'sent' ? 'Told the dashboard.\n' : 'The dashboard was not told.\n');
  }
}

module.exports = { run };
