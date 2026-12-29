'use strict';
// The desktop app's own id for a session, and whether it is the drive, read
// from what the start hook noted beside the runtime's own session id
// (specs/025-drive-wake, "An agent's chip opens its session", "The timed
// drive's look is reported by the machine"). Split out of sessions.js so
// that file stays under its line limit.

const fs = require('fs');

/**
 * The desktop app's own id for a session, and whether it is a scheduled
 * (timed) run, noted by the start hook beside the runtime's id:
 * brief-send/host-sessions.tsv, SESSION-ID<TAB>APP-SESSION-ID<TAB>SCHEDULED
 * (0 or 1); a row with neither set is never written. A session named more
 * than once keeps its latest row.
 */
function hostSessions(file) {
  const out = new Map();
  try {
    for (const row of fs.readFileSync(file, 'utf8').split(/\r?\n/)) {
      if (!row.trim()) continue;
      const [id, appSession, scheduled] = row.split('\t');
      if (!id) continue;
      out.set(id.trim(), { appSession: appSession ? appSession.trim() : '', scheduled: Boolean(scheduled) && scheduled.trim() === '1' });
    }
  } catch { /* none noted yet */ }
  return out;
}

/**
 * Marks a session with the app's own id and whether it is the drive: an
 * agent a session started has no app id of its own, so its chip opens the
 * session that started it instead. The "round" note names an agent a round
 * started (keyed by its worktree), never the session that planned the
 * round, so it marks nothing here; how a session acting as the drive by
 * hand is marked is designed in specs/025-drive-wake.
 */
function markHost(s, hosts, agent) {
  if (!agent) {
    const host = hosts.get(s.session);
    if (host && host.appSession) s.appSession = host.appSession;
    if (host && host.scheduled) s.drive = 'timed';
  }
}

module.exports = { hostSessions, markHost };
