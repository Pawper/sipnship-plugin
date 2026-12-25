'use strict';
// The runner watch's names files, as the brief reads them.

/** The name of a project's own names file beside the machine file: one computer serves several projects (#5724). */
function namesFile(repo) {
  return `${String(repo || '').replace('/', '-').toLowerCase()}.names.tsv`;
}

/**
 * The runner watch's names file (one runner a line) as runners.names: only a
 * line that is a runner's name (lowercase letters, numbers and dashes), each
 * once, at most 20. Anything else is dropped, so no path or text rides along.
 */
function runnerNames(text) {
  const out = [];
  for (const raw of String(text || '').replace(/\r/g, '').split('\n')) {
    const name = raw.trim();
    if (/^[a-z][a-z0-9-]{1,30}[a-z0-9]$/.test(name) && !out.includes(name)) out.push(name);
  }
  return out.slice(0, 20);
}

module.exports = { namesFile, runnerNames };
