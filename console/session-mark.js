'use strict';
// The mark each agent in the session sample carries (specs/013-refusal-reports, "An agent's mark"): the same key the
// refusal reports of its session carry, made the same way (refusal-report.js, sessionKey), so the dashboard can put a
// rule that stopped an agent on that agent's card by equality alone, never by working the key out itself. The
// runtime gives an agent started inside a session that session's id, so its refusals carry the session's key and
// the agent carries the same mark. Nothing is marked while the reports are off (HOOK_LOG=0).

const { sessionKey } = require('./refusal-report');

/** The mark of one sampled session: the key of the runtime session its refusals are logged under. */
function markOf(s, repoId) {
  const id = s && (s.parent || s.session);
  return typeof id === 'string' && id && repoId ? sessionKey(id, repoId) : undefined;
}

/** Puts each session's mark on the brief's body, in place; returns the body. */
function markSessions(body, repoId, env = process.env) {
  if ((env.HOOK_LOG ?? '1') === '0' || !body || !Array.isArray(body.sessions)) return body;
  body.sessions = body.sessions.map((s) => {
    const mark = markOf(s, repoId);
    return mark ? { ...s, mark } : s;
  });
  return body;
}

module.exports = { markOf, markSessions };
