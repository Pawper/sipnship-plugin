'use strict';
// The listener's question, asked in a window on the machine's own screen
// (spec 012, "The listener"; spec 015, decision 3). An agent that runs a
// command from its shell can type into a terminal prompt but cannot press a
// button on a screen it does not see, so the answer is always a person's,
// at the machine. The default is No: Enter, closing the window and every
// failure mean No. With no screen to show it on (a session over SSH, a
// machine with no desktop, a system with no window tool) nothing is asked and
// the answer is No.

const { spawnSync } = require('./child');
const fs = require('fs');
const path = require('path');

const ICON = path.join(__dirname, '..', 'assets', 'icon.png');

const SENTENCE = 'SipNShip wants to know: let this machine carry out what you ask from the dashboard at sipnship.dev? It only does what you approve there, one thing at a time. Say No and nothing runs. You can change this later: ask your agent to turn the SipNShip listener off.';

function titleFor(machine) {
  return `SipNShip: may ${machine || 'this machine'} carry out what you ask?`;
}

// Whether there is a screen a person could be looking at.
function hasScreen(env = process.env, platform = process.platform) {
  if (env.SSH_CONNECTION || env.SSH_CLIENT || env.SSH_TTY) return false;
  // A build or test run has no person at the screen to answer.
  if (env.CI || env.GITHUB_ACTIONS) return false;
  if (platform === 'win32') return true;
  if (platform === 'darwin') return true;
  return !!(env.DISPLAY || env.WAYLAND_DISPLAY);
}

// A test run or a run from an agent's worktree must never raise the real window (issue 882): a person
// at the machine would see a question nobody asked. Tests inject `run`; the real raise refuses here.
function rawRaiseRefusal(env = process.env, cwd = process.cwd(), here = __dirname) {
  const e = (k) => env[k] || process.env[k];
  if (e('NODE_TEST_CONTEXT') || e('VITEST') || e('JEST_WORKER_ID') || e('NODE_ENV') === 'test') return 'test';
  const norm = (p) => String(p).replace(/\\/g, '/').toLowerCase();
  for (const p of [cwd, here].map(norm)) {
    if (p.includes('/.claude/worktrees/') || p.includes('/github/worktrees/')) return 'worktree';
  }
  return null;
}

// Why a session cannot put a window on this machine's screen, in plain words, or null when it can. A session that
// cannot says so on its brief, and an ask from the dashboard waits for one that can.
function noWindowWhy(env = process.env, cwd = process.cwd(), platform = process.platform, here = __dirname) {
  if (env.SSH_CONNECTION || env.SSH_CLIENT || env.SSH_TTY) return 'it is connected from another computer, with no screen of its own';
  if (env.CI || env.GITHUB_ACTIONS) return 'it is a build run, with no person at its screen';
  if (platform !== 'win32' && platform !== 'darwin' && !(env.DISPLAY || env.WAYLAND_DISPLAY)) return 'it has no screen of its own';
  if (rawRaiseRefusal(env, cwd, here) === 'worktree') return 'it works in a side copy of the project';
  return null;
}

const psQuote = (s) => `'${String(s).replace(/'/g, "''")}'`;

// The one command that shows the window and prints Yes or No; null when this system has none.
function windowCommand(title, text, platform = process.platform) {
  if (platform === 'win32') {
    const script = [
      'Add-Type -AssemblyName System.Windows.Forms',
      '[System.Windows.Forms.Application]::EnableVisualStyles()',
      `$r = [System.Windows.Forms.MessageBox]::Show(${psQuote(text)}, ${psQuote(title)}, 'YesNo', 'Question', 'Button2', 'DefaultDesktopOnly')`,
      "if ($r -eq 'Yes') { 'Yes' } else { 'No' }",
    ].join('; ');
    return { cmd: 'powershell', args: ['-NoProfile', '-NonInteractive', '-Command', script] };
  }
  if (platform === 'darwin') {
    const icon = fs.existsSync(ICON) ? ` with icon POSIX file ${JSON.stringify(ICON)}` : '';
    const q = (s) => `"${String(s).replace(/\\/g, '\\\\').replace(/"/g, '\\"')}"`;
    return { cmd: 'osascript', args: ['-e', `button returned of (display dialog ${q(text)} with title ${q(title)} buttons {"No", "Yes"} default button "No" cancel button "No"${icon})`] };
  }
  return null;
}

// askResult({ machine }) -> 'yes' or 'no' from a person at the machine, 'closed' when nobody answered, or
// { failed: why } when no window could be shown. `run` and `screen` are injected so tests show no window.
function askResult({ machine, env = process.env, platform = process.platform, run, screen, sentence, title } = {}) {
  const shown = screen === undefined ? hasScreen(env, platform) : screen;
  if (!shown) return { failed: noWindowWhy(env, process.cwd(), platform) || 'there is no screen to show it on' };
  if (!run && rawRaiseRefusal(env)) return { failed: 'this copy of the plugin never raises it from a test or a working folder' };
  // Another of this machine's own questions (join-all) brings its own words; the answer rules stay the same.
  const c = windowCommand(title || titleFor(machine), sentence || SENTENCE, platform);
  if (!c) return { failed: 'this system has no tool to draw a window' };
  // The one call that does not ask for a hidden window (#7033): what it starts is the question itself, which a
  // person has to see, and a hidden start could hide it with the console.
  const exec = run || ((cmd, args) => {
    const r = spawnSync(cmd, args, { encoding: 'utf8', timeout: 10 * 60000, stdio: ['ignore', 'pipe', 'ignore'], windowsHide: false });
    return { status: r.status === null ? -1 : r.status, stdout: r.stdout || '', code: r.error && r.error.code };
  });
  try {
    const r = exec(c.cmd, c.args);
    if (r.code === 'ETIMEDOUT') return 'closed';
    if (r.status !== 0) return { failed: 'this computer could not draw the window' };
    return String(r.stdout).trim() === 'Yes' ? 'yes' : 'no';
  } catch {
    return { failed: 'the window could not be started' };
  }
}

// askWindow({ machine }) -> true only when a person at the machine pressed Yes.
function askWindow(o) { return askResult(o) === 'yes'; }

module.exports = { askResult, noWindowWhy, askWindow, rawRaiseRefusal, hasScreen, windowCommand, titleFor, SENTENCE };
