'use strict';
// Who a running process is, so the drive ends a Hermes agent only when it is still the one it started. A process number is
// handed to another program after a crash or a restart; ending the number alone could end something that is not ours.
// The identity is the start time as the system gives it and the program's own path, kept when the agent starts and
// compared before anything is ended.

const { spawnSync } = require('child_process');

/** The system's own reading of one process: { start, program }, { gone: true }, or { unreadable: true }. */
function read(pid, run = spawnSync) {
  if (!/^[1-9]\d{0,9}$/.test(String(pid))) return { unreadable: true };
  try {
    if (process.platform === 'win32') {
      const script = `$p = Get-CimInstance Win32_Process -Filter 'ProcessId=${pid}'; if (-not $p) { 'gone' } else { $p.CreationDate.ToUniversalTime().ToString('o') + '|' + $p.ExecutablePath }`;
      const r = run('powershell', ['-NoProfile', '-NonInteractive', '-Command', script], { encoding: 'utf8', timeout: 30000, windowsHide: true });
      const out = String(r.stdout || '').trim();
      if (r.status !== 0 || !out) return { unreadable: true };
      if (out === 'gone') return { gone: true };
      const at = out.indexOf('|');
      const start = out.slice(0, at), program = out.slice(at + 1);
      return start && program ? { start, program } : { unreadable: true };
    }
    const s = run('ps', ['-o', 'lstart=', '-p', String(pid)], { encoding: 'utf8', timeout: 30000 });
    const c = run('ps', ['-o', 'comm=', '-p', String(pid)], { encoding: 'utf8', timeout: 30000 });
    const start = String(s.stdout || '').trim(), program = String(c.stdout || '').trim();
    if (s.status !== 0 && !start) return { gone: true };
    return start && program ? { start, program } : { unreadable: true };
  } catch { return { unreadable: true }; }
}

const same = (a, b) => String(a.program).toLowerCase() === String(b.program).toLowerCase() && String(a.start) === String(b.start);

/**
 * Ends the process a state file names, only when it is still the one that was started. Returns one of:
 * 'ended' (it was ours and was ended), 'gone' (nothing runs under that number), 'not-ours' (a live process with another
 * start or program: left alone), 'unreadable' (the system would not say who it is: left alone), 'unknown' (the state file
 * kept no identity: left alone).
 */
function endIfOurs(state, kill, who = read) {
  if (!state || !state.pid) return 'gone';
  if (!state.identity || !state.identity.start || !state.identity.program) return 'unknown';
  const now = who(state.pid);
  if (now.gone) return 'gone';
  if (now.unreadable) return 'unreadable';
  if (!same(now, state.identity)) return 'not-ours';
  kill(state.pid);
  return 'ended';
}

/** What a person is told when a process was left alone. */
const LEFT_ALONE = {
  'not-ours': 'That number now belongs to another program, so it was left alone.',
  unreadable: 'The system would not say which program that is, so it was left alone.',
  unknown: 'This job did not keep who its program was, so it was left alone.',
};

module.exports = { read, same, endIfOurs, LEFT_ALONE };
