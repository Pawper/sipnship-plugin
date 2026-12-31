'use strict';
// Running one command for the drive's wake (specs/025-drive-wake) without holding up the connection, and ending all it
// started when it runs too long. Moved out of wake-tick.js, which re-exports both.

const { spawn, execFileSync } = require('child_process');

/**
 * A command's whole process tree ends when the command itself does (#3434): on Windows, `child.kill()` alone signals
 * only the one process it names, which with `shell: true` (the look's own `claude` call) is the `cmd.exe` wrapper,
 * never the coding agent it started, and never whatever the agent itself spawned (a background shell command, a
 * nested look). Those are left running, invisibly spending the machine's own time and GitHub's budget, after the
 * look that started them has already given up and the drive's next tick has moved on. `taskkill /T` ends the named
 * process and everything it is still a parent of; elsewhere, ending the one process is enough, since nothing here
 * spawns a shell to wrap it.
 */
function killTree(pid, platform, run = execFileSync) {
  if (!pid) return;
  if (platform === 'win32') { try { run('taskkill', ['/PID', String(pid), '/T', '/F'], { stdio: 'ignore' }); } catch { /* already gone */ } return; }
  try { process.kill(pid); } catch { /* already gone */ }
}

/**
 * Takes a long run's output line by line and passes on only the lines asked for, so what is read at the end is not lost
 * behind everything said on the way. A single line past eight million characters is let go.
 */
function keptLines(keep, add) {
  let part = '';
  let long = false;
  const take = (line) => { if (keep(line)) add(line + '\n'); };
  return {
    add: (d) => {
      const all = (part + d).split('\n');
      part = all.pop();
      for (const line of all) { if (long) long = false; else take(line); }
      if (part.length > 8e6) { part = ''; long = true; }
    },
    end: () => { if (part && !long) take(part); part = ''; },
  };
}

/** Runs a command without holding up the connection: the heartbeat goes on while a look runs. */
/** Git and its sign-in helper never open a window and wait: a missing sign-in fails at once (#3506). */
const noPrompt = (env) => ({ ...(env || process.env), GIT_TERMINAL_PROMPT: '0', GCM_INTERACTIVE: 'never' });

const exec = (cmd, args, { cwd, timeoutMs = 5 * 60000, env, shell = false, withErrors = false, platform = process.platform, keep } = {}) => new Promise((resolve) => {
  let out = '';
  let child;
  const add = (d) => { if (out.length < 1e6) out += d; };
  const lines = keep ? keptLines(keep, add) : null;
  try {
    child = spawn(cmd, args, { cwd, env: noPrompt(env), shell, stdio: ['ignore', 'pipe', withErrors ? 'pipe' : 'ignore'], windowsHide: true });
    if (withErrors) child.stderr.on('data', add);
  } catch {
    resolve({ status: -1, stdout: '' });
    return;
  }
  const timer = setTimeout(() => { killTree(child.pid, platform); }, timeoutMs);
  if (lines) child.stdout.setEncoding('utf8');
  child.stdout.on('data', lines ? lines.add : add);
  child.on('error', () => { clearTimeout(timer); resolve({ status: -1, stdout: out }); });
  child.on('close', (code) => { clearTimeout(timer); if (lines) lines.end(); resolve({ status: code === null ? -1 : code, stdout: out }); });
});

module.exports = { killTree, exec };
