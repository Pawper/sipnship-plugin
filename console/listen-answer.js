'use strict';
// One answer to "is this computer listening for this project, and will a round start by itself", in the same
// words for `listen status` and `wake status` (#7189). It reads only this machine's own marks.

const wake = require('./wake');
const { command } = require('./command');

/** The answer for one project: { listening, line }. `line` is plain words, never a file to go and read. */
function answer({ env = process.env, entry, now = Date.now(), connection = false } = {}) {
  const s = wake.listenerState(env);
  const held = !!(s.roots && s.roots[String(entry.repoId)]);
  if (s.on !== true || !held) {
    if (connection) return { listening: true, line: `This computer is listening for ${entry.fullName} while a session is open: a press on the dashboard starts your drive here. Nothing starts a round by itself otherwise; turn the listener on from the project's main folder (${command('listen on')}) and a ready issue or a landing does.` };
    return { listening: false, line: `This computer is not listening for ${entry.fullName}. Turn the listener on from the project's main folder (${command('listen on')}); until then a round starts only from your timed drive's next look.` };
  }
  if (!wake.listenerAlive(env, now)) {
    return { listening: false, line: `This computer is set to listen for ${entry.fullName}, but the listener is not running now. It starts again when you sign in, or start it now with: ${command('listen')}` };
  }
  if (wake.sessionsAlive(env, now)) {
    return { listening: true, line: `This computer is listening for ${entry.fullName}, but a session is open here, so the listener steps back and does not start a round by itself. That open session (or your timed drive, or a press on the dashboard) runs the drive now; the listener takes over again once no session is open.` };
  }
  return { listening: true, line: `This computer is listening for ${entry.fullName}: a press on the dashboard, a ready issue or a landing starts a round here within minutes, with no session open.` };
}

module.exports = { answer };
