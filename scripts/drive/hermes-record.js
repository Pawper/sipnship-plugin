'use strict';
const fs = require('fs');

/**
 * What a round's record says about where the agent wrote: `outside` holds every path written outside the copy by a call the fence let
 * through (a refused call wrote nothing, and the fence's own proof plants refused ones before the turn), and `whole` is true only when the
 * record loaded, has lines of calls, and every call line carries its paths. Anything else is not whole.
 */
function writesOf(file) {
  let lines;
  try { lines = fs.readFileSync(file, 'utf8').split('\n').filter(Boolean).map((l) => JSON.parse(l)); } catch { return { whole: false, outside: [] }; }
  const calls = lines.filter((x) => x && x.event === 'call');
  const whole = lines.some((x) => x && x.event === 'loaded') && calls.length > 0 && calls.every((x) => Array.isArray(x.writes) && Array.isArray(x.outside));
  return { whole, outside: calls.filter((x) => x.verdict !== 'refuse').flatMap((x) => (Array.isArray(x.outside) ? x.outside : []).map(String)) };
}

module.exports = { writesOf };
