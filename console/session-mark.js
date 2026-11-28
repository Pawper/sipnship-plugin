'use strict';
// The mark each agent in the session sample carries (specs/013-refusal-reports, "An agent's mark"): the same key the
// refusal reports of its session carry, made the same way (refusal-report.js, sessionKey), so the dashboard can put a
// rule that stopped an agent on that agent's card by equality alone, never by working the key out itself. The
// runtime gives an agent started inside a session that session's id and its own agent id, so the hook log writes its
// refusals under SESSION/AGENT and the agent carries a mark of its own; the session keeps the session's. Nothing is marked while the reports are off (HOOK_LOG=0).

const { sessionKey } = require('./refusal-report');

/**
 * The mark of one sampled session: the key of the id its refusals are logged under. An agent started inside a session
 * is logged under SESSION/AGENT (the hook's own agent_id), so it carries a mark of its own; the session, and an
 * agent with no known parent, keep the session's.
 */
function markOf(s, repoId) {
  const agent = s && s.parent && typeof s.session === 'string' ? s.session.replace(/^agent-/, '').replace(/[^A-Za-z0-9_-]/g, '') : '';
  const id = s && (s.parent ? (agent ? `${s.parent}/${agent}` : s.parent) : s.session);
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
