'use strict';
// A workflow run's sessions, as its report sends them. Nobody typed in a
// terminal there: a run's session the drive left no note for was started by
// the run, so it says "round", never "hand". The run's own session in the
// project's checkout, on the main branch and started by no other, is the
// drive itself: marked as a timed run, so the dashboard shows it as the drive
// and not as an agent on each issue it read.

const SHARED = /^(main|master)$/;

function runSessions(sessions) {
  return (sessions || []).map((s) => {
    const out = { ...s };
    if (!out.startedWith) out.startedWith = 'round';
    if (!out.drive && !out.parent && SHARED.test(String(out.branch || '').trim())) out.drive = 'timed';
    return out;
  });
}

module.exports = { runSessions };
