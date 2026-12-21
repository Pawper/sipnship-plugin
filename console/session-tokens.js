'use strict';
// What a session's log says it used in tokens: each reply once, its whole
// life so far and each of its latest days (specs/005-github-app, "Agent
// tokens"), so the history counts each token on one day only.

/** The most days a session's tokens are split over in the sample: the latest ones; earlier days were sent while they ran. */
const TOKEN_DAYS_MAX = 3;

/** The day of a time on this machine's clock, YYYY-MM-DD; nothing for a time that does not read. */
function localDate(at) {
  const d = new Date(at);
  if (Number.isNaN(d.getTime())) return undefined;
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
}

/** What the replies used, summed by the day each was said: the latest days only, oldest first. */
function byDay(used, started) {
  const days = new Map();
  for (const u of used) {
    const day = localDate(u.at || started);
    if (!day) continue;
    const d = days.get(day) || { day, tokensIn: 0, tokensCached: 0, tokensOut: 0 };
    d.tokensIn += u.tokensIn;
    d.tokensCached += u.tokensCached;
    d.tokensOut += u.tokensOut;
    days.set(day, d);
  }
  return [...days.values()].sort((a, b) => (a.day < b.day ? -1 : 1)).slice(-TOKEN_DAYS_MAX);
}

/**
 * A tally of one log's usage. The runtime writes a reply's usage again on each
 * of the reply's lines, so a reply is kept by its id and counted once.
 */
function tally() {
  const used = new Map();
  return {
    add(message, at) {
      const u = message.usage;
      if (!u) return;
      const id = message.id || `line ${used.size}`;
      used.set(id, {
        at: used.has(id) ? used.get(id).at : at,
        tokensIn: (u.input_tokens || 0) + (u.cache_creation_input_tokens || 0),
        tokensCached: u.cache_read_input_tokens || 0,
        tokensOut: u.output_tokens || 0,
      });
    },
    /** The sample's token fields, or none when nothing was counted. */
    fields(started) {
      const sum = (key) => [...used.values()].reduce((n, u) => n + u[key], 0);
      const [tokensIn, tokensCached, tokensOut] = [sum('tokensIn'), sum('tokensCached'), sum('tokensOut')];
      const tokens = tokensIn + tokensCached + tokensOut;
      return tokens > 0 ? { tokens, tokensIn, tokensCached, tokensOut, tokenDays: byDay(used.values(), started) } : {};
    },
  };
}

module.exports = { tally, TOKEN_DAYS_MAX };
