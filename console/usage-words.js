'use strict';
// Whether the coding agent stopped because the account is out of usage, from the agent's own words (#4201), read the way
// signedOutOf reads a sign-out: only from a run that failed, so an agent that merely writes about limits never counts.
// The words below are the ones Claude Code wrote in desktop sessions (a weekly or monthly spend limit, out of usage
// credits, credits that ran out); the output of a headless `claude -p` run for a limit was not seen. A session limit
// that resets in hours is read by the same shape. An ordinary 429 (too many requests, overloaded) is not out of usage.
// Nothing here makes a call; the reset is kept as the words say, but Claude is asked again within the hour.

const HOUR = 3600000;
const MAX_AHEAD = 8 * 24 * HOUR; // a reset further ahead than this is never trusted
// A line that starts with one of these. The line, not the run, so a quoted sentence in the middle of prose is not it.
const LIMIT = /^(API Error: )?(You['’]ve hit your (weekly|monthly spend|session|5-hour|hourly|daily) limit|You['’]re out of usage credits|Usage credits ran out)/i;
const RESETS = /\bresets (?:(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]* (\d{1,2}),? )?(\d{1,2})(?::(\d{2}))?\s*(am|pm)\s*\(([A-Za-z_]+(?:\/[A-Za-z_+\-0-9]+)*)\)/i;
const MONTHS = ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec'];

/** The minutes a time zone is ahead of UTC at an instant. Throws for a name that is not a zone. */
function offsetMinutes(zone, at) {
  const parts = new Intl.DateTimeFormat('en-US', { timeZone: zone, timeZoneName: 'longOffset' }).formatToParts(new Date(at));
  const name = (parts.find((p) => p.type === 'timeZoneName') || {}).value || '';
  const m = /GMT(?:([+-])(\d{2}):?(\d{2})?)?$/.exec(name);
  if (!m) throw new Error('no offset');
  return m[1] ? (m[1] === '-' ? -1 : 1) * (Number(m[2]) * 60 + Number(m[3] || 0)) : 0;
}

/** The instant a stated reset falls at, or null when the words cannot be read into one. */
function resetAt(text, now) {
  const m = RESETS.exec(text);
  if (!m) return null;
  try {
    let hour = Number(m[3]) % 12 + (m[5].toLowerCase() === 'pm' ? 12 : 0);
    const minute = Number(m[4] || 0);
    if (Number(m[3]) < 1 || Number(m[3]) > 12 || minute > 59) return null;
    const zone = m[6];
    const local = (year, month, day) => {
      const guess = Date.UTC(year, month, day, hour, minute);
      let at = guess - offsetMinutes(zone, guess) * 60000;
      at = guess - offsetMinutes(zone, at) * 60000;
      return at;
    };
    const here = new Date(now + offsetMinutes(zone, now) * 60000);
    let at;
    if (m[1]) {
      const month = MONTHS.indexOf(m[1].toLowerCase());
      at = local(here.getUTCFullYear(), month, Number(m[2]));
      if (at < now - 24 * HOUR) at = local(here.getUTCFullYear() + 1, month, Number(m[2]));
    } else {
      at = local(here.getUTCFullYear(), here.getUTCMonth(), here.getUTCDate());
      if (at <= now) at = local(here.getUTCFullYear(), here.getUTCMonth(), here.getUTCDate() + 1);
    }
    return Number.isFinite(at) && at > now && at <= now + MAX_AHEAD ? at : null;
  } catch {
    return null;
  }
}

/**
 * null for a run that did not fail or does not say it is out of usage. Otherwise { resetAt, retryAt, words }: the
 * reset time when the words give one that can be read, null when not, and the instant to try Claude again, which is
 * the earlier of the stated reset and an hour from now.
 */
function outOfUsage(text, status, now = Date.now()) {
  if (status === 0) return null;
  const lines = String(text || '').replace(/\u001b\[[0-9;]*m/g, '').split(/\r?\n/).map((l) => l.trim());
  const line = lines.find((l) => LIMIT.test(l));
  if (line === undefined) return null;
  const reset = resetAt(line, now);
  // Credits can be bought, or a usage reset used, in the middle of the week, so Claude is tried again within the hour
  // even when the stated reset is later; the stated reset is only the words, and the earlier of the two is when to ask.
  return { resetAt: reset, retryAt: reset === null ? now + HOUR : Math.min(reset, now + HOUR), words: line.length > 200 ? `${line.slice(0, 197)}...` : line };
}

/**
 * Claude's weekly usage, from the `rate_limit_event` line a headless run printed with `--output-format stream-json --verbose`
 * (spec 044-model-providers, step 2). Read only from a run already made, never asked for. Returns the last weekly reading as
 * { fraction, resetAt, status } (fraction is 0 to 1, resetAt an instant or null), or null when the run printed none. A run
 * with no number is treated as below every line, so the caller does nothing. Only the seven-day window was proven.
 */
function weeklyUsage(text, now = Date.now()) {
  let found = null;
  for (const raw of String(text || '').split(/\r?\n/)) {
    const line = raw.trim();
    if (!line.startsWith('{') || !line.includes('rate_limit_event')) continue;
    let o;
    try { o = JSON.parse(line); } catch { continue; }
    if (!o || o.type !== 'rate_limit_event') continue;
    const info = o.rate_limit_info && typeof o.rate_limit_info === 'object' ? o.rate_limit_info : o;
    if (info.rateLimitType !== 'seven_day') continue;
    const u = info.utilization;
    if (typeof u !== 'number' || !Number.isFinite(u) || u < 0 || u > 1) continue;
    let at = typeof info.resetsAt === 'number' && Number.isFinite(info.resetsAt) ? info.resetsAt : null;
    if (at !== null && at < 1e11) at *= 1000; // seconds
    if (at !== null && !(at > now && at <= now + MAX_AHEAD)) at = null;
    found = { fraction: u, resetAt: at, status: typeof info.status === 'string' ? info.status : '' };
  }
  return found;
}

/** The lines Settings offers for rule 1, as fractions: Off until Maya chooses. */
const USAGE_LINES = [0.75, 0.85, 0.95];

/**
 * Rule 1: whether Claude's weekly usage is past the line Maya chose. `line` is a fraction from USAGE_LINES, or undefined for
 * Off; a reading that is missing, or whose reset has passed, never holds. Returns { past, until } with `until` the reset.
 */
function pastUsageLine(reading, line, now = Date.now()) {
  if (!USAGE_LINES.includes(line) || !reading) return { past: false, until: null };
  if (reading.resetAt !== null && reading.resetAt <= now) return { past: false, until: null };
  return reading.fraction >= line ? { past: true, until: reading.resetAt } : { past: false, until: null };
}

module.exports = { outOfUsage, resetAt, weeklyUsage, pastUsageLine, USAGE_LINES, HOUR, MAX_AHEAD };
