'use strict';
// A listener that is on but not running (spec 012, "The listener"): why, and starting it again by itself. The person
// already said Yes on this machine, so nothing is asked again and no step is theirs.

const fs = require('fs');
const path = require('path');
const launcher = require('./listen-launch');
const olderCopy = require('./older-copy');
const tokens = require('./tokens');
const { readState, writeState, ALIVE_MS } = require('./listen-state');

// Not tried again for this long, so a listener that cannot start is not started at every brief.
const HEAL_AGAIN_MS = 10 * 60000;

// The release folder a task's line names, when it names one rather than the launcher.
const namedIn = (line) => {
  const m = /[\\/](\d{1,4}\.\d{1,5}\.\d{1,6})[\\/]/.exec(line || '');
  const file = /"([^"]*cli\.js)"/.exec(line || '');
  return m ? { release: m[1], gone: !!file && !fs.existsSync(file[1]) } : undefined;
};

/** Why it is not running, in plain words. */
function why({ run, platform = process.platform, env = process.env } = {}) {
  const old = platform === 'win32' && !launcher.signInKind(env) ? namedIn(launcher.queryTask(run)) : undefined;
  if (old && old.gone) return 'its sign-in task points at a release of the plugin that is no longer there';
  return 'it has not checked in since it last ran';
}

/** What `listen status` says of the sign-in task: the release its own action starts, never one it only might. */
function taskLine({ dir, run, platform = process.platform, env = process.env } = {}) {
  const kind = launcher.signInKind(env);
  if (kind === 'none') return 'Nothing starts the listener when you sign in here, so listening stops at the next restart.';
  const old = platform === 'win32' && !kind ? namedIn(launcher.queryTask(run)) : undefined;
  if (old) return `The sign-in task starts release ${old.release}${old.gone ? ', which is no longer on this computer' : ''}.`;
  const release = launcher.taskRelease(dir);
  return release ? `The sign-in task starts release ${release}.` : undefined;
}

const listenerRuns = (env) => {
  try {
    const mark = path.join(tokens.home(env), 'listener.pid');
    const x = JSON.parse(fs.readFileSync(mark, 'utf8'));
    return Number.isInteger(x.pid) && olderCopy.stillOurs(x.pid, mark);
  } catch { return false; }
};

/**
 * Puts the sign-in task right and starts the listener, when it is on, has not been seen, and no listener process
 * stands. Returns true when one was started. Never from a test or a copy of the plugin in a working folder.
 */
function heal({ env = process.env, now = Date.now(), start, fix, runs = listenerRuns } = {}) {
  const s = readState(env);
  const alive = Date.parse(s.aliveAt || '');
  if (!s.on || !Object.keys(s.roots).length || now - alive < ALIVE_MS) return false;
  if (now - Date.parse(s.healAt || '') < HEAL_AGAIN_MS) return false;
  if (!start && require('./ask-window').rawRaiseRefusal(env, __dirname, __dirname)) return false;
  if (runs(env)) return false;
  writeState({ ...s, healAt: new Date(now).toISOString() }, env);
  const listen = require('./listen');
  try { (fix || listen.fixStaleTask)({ env }); } catch { /* the start below still runs this release */ }
  return (start || listen.startApart)(env) === true;
}

module.exports = { why, taskLine, heal, HEAL_AGAIN_MS };
