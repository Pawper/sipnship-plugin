'use strict';
// When a Hermes turn moves a job along its row's list (specs/044-model-providers, rules 2 and 3), used by hermes-turn.js:
// a hosted provider that refused for its limit is left alone for a while, and a job the local model failed goes on. What
// moved, and why, is kept as a code for the project to say in words (spec 044, step 4).

const fs = require('fs');
const path = require('path');
const { workflowParam, listOf } = require('../../console/workflow-rules.js');
const { HOUR } = require('../../console/usage-words.js');
const paidMonth = require('../../console/paid-month.js');

const scratch = (root, name) => path.join(root, '.scratch', 'drive', name);
const readJson = (file) => { try { return JSON.parse(fs.readFileSync(file, 'utf8')); } catch { return null; } };
const writeJson = (file, value) => { fs.mkdirSync(path.dirname(file), { recursive: true }); fs.writeFileSync(file, JSON.stringify(value)); };

/**
 * A hosted provider that refused a job for its limit is not asked again until the time it gave, an hour at most, and an hour
 * when it gave none (spec 044, rule 2 and "Switching back").
 */
const limitsFile = (root) => scratch(root, 'provider-limits.json');
const heldUntil = (root, provider, now) => { const at = (readJson(limitsFile(root)) || {})[provider]; return typeof at === 'number' && at > now && at <= now + HOUR ? at : 0; };
function holdLimit(root, provider, resetsAt, now) {
  const until = typeof resetsAt === 'number' && resetsAt > now ? Math.min(resetsAt, now + HOUR) : now + HOUR;
  writeJson(limitsFile(root), { ...(readJson(limitsFile(root)) || {}), [provider]: until });
  return until;
}
const providerName = (provider) => paidMonth.PAID[provider] || 'The provider';

/**
 * Whether the choice that ran is the local model with an entry after it that could take the job: a Claude one, or a Hermes one
 * that is not off, over its limit or held. With none, the job stays as a failed or unready local job always has.
 */
function hasNext(line, kind, choice, paidWhy) {
  const canon = workflowParam(line);
  if (!canon || choice.provider !== 'local') return false;
  const list = listOf(JSON.parse(canon).kinds[kind]);
  const at = list.findIndex((c) => c.provider === 'local');
  return at >= 0 && list.slice(at + 1).some((c) => c.harness === 'claude' || !paidWhy(c));
}

/** The closed list's code for why a turn passed over its first helper (core's MovedCode); undefined when the reason is not one of them. */
function codeOf(why) {
  const text = String(why || '');
  const provider = (name) => Object.keys(paidMonth.PAID).find((k) => paidMonth.PAID[k] === name);
  let m = /^Claude's weekly usage is past (75|85|95)%/.exec(text);
  if (m) return { code: 'usage-line', line: Number(m[1]) };
  if (text.startsWith('Your Claude plan is used up')) return { code: 'plan-used-up' };
  if (text.startsWith('Claude is out of usage')) return { code: 'claude-limit' };
  if (text.startsWith('the local model could not finish')) return { code: 'local-no-answer' };
  if ((m = /^(\w+) is not allowed yet/.exec(text)) && provider(m[1])) return { code: 'not-allowed', provider: provider(m[1]) };
  if ((m = /^this month's (\w+) limit is reached/.exec(text)) && provider(m[1])) return { code: 'month-limit', provider: provider(m[1]) };
  if ((m = /^(\w+)'s limit is reached/.exec(text)) && provider(m[1])) return { code: 'provider-limit', provider: provider(m[1]) };
  if (/^(this computer is\s+busy|another program is using the graphics card|waiting for room)/i.test(text)) return { code: 'busy' };
  return undefined;
}

const whoOf = (c) => (c ? { harness: c.harness, provider: c.provider, model: c.model } : null);

/**
 * What one turn says about a row: null when its first helper has the work, the move when another has it or nothing can, and
 * undefined when it says nothing either way (the job is waiting for room, or the reason is not one the project shows).
 */
function movedFrom(root, turn, { usage, weekly, now }) {
  if (!turn || turn.waiting) return undefined;
  if (turn.who === 'first') return null;
  const why = codeOf(turn.why);
  if (!why) return undefined;
  const reading = weekly || {};
  const ends = (r) => (r ? (typeof r.resetAt === 'number' ? r.resetAt : r.at + HOUR) : null);
  const month = new Date(now);
  const until = {
    'usage-line': ends(reading.weekly),
    'plan-used-up': ends(reading.credits),
    'claude-limit': usage ? usage.retryAt : null,
    'month-limit': new Date(month.getFullYear(), month.getMonth() + 1, 1).getTime(),
    'provider-limit': heldUntil(root, why.provider, now) || null,
  }[why.code];
  return { ...why, who: whoOf(turn.choice), until: until || null };
}

const movedFile = (root) => scratch(root, 'moved.json');
const JOBS_KEPT = 20;
const JOB_KEPT_MS = 30 * 86400000;
const SAY_AGAIN_MS = HOUR / 2;
const sameMove = (a, b) => ['code', 'line', 'provider', 'until'].every((k) => a[k] === b[k]) && JSON.stringify(a.who) === JSON.stringify(b.who);

/**
 * Keeps what moved, to go with the next report to the project. `row` is movedFrom's answer for the kind of work; `job` one
 * issue's own move. True when there is something the project has not been told.
 */
function noteMoved(root, { kind, row, job }, now) {
  const kept = readJson(movedFile(root)) || {};
  const jobs = (Array.isArray(kept.jobs) ? kept.jobs : []).filter((j) => now - j.at < JOB_KEPT_MS);
  let { standing } = kept;
  let changed = false;
  if (row === null && standing && standing.code) { standing = { kind, at: now }; changed = true; }
  // An unchanged move with no end is said again now and then, since the project drops it after an hour.
  if (row && !(standing && standing.code && sameMove(standing, row) && now - standing.at < SAY_AGAIN_MS)) { standing = { kind, at: now, ...row }; changed = true; }
  let next = jobs;
  if (job) { next = [...jobs.filter((j) => j.job !== job.job), { kind, at: now, ...job }].slice(-JOBS_KEPT); changed = true; }
  if (changed) writeJson(movedFile(root), { ...(standing ? { standing } : {}), jobs: next });
  return changed;
}

/** What goes in the report to the project; undefined when nothing has ever moved. */
function movedReport(root) {
  const kept = readJson(movedFile(root));
  if (!kept) return undefined;
  return { rows: kept.standing ? [kept.standing] : [], jobs: Array.isArray(kept.jobs) ? kept.jobs : [] };
}

module.exports = { heldUntil, holdLimit, providerName, hasNext, codeOf, whoOf, movedFrom, noteMoved, movedReport };
