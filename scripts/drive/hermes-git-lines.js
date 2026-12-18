'use strict';
// What a git config says, read as text (no git command), and the one rule for the two kinds of line git writes by itself when a branch
// is made to track another (a push with -u): they cannot run a command, so neither the guard that sets a job aside (hermes-guard.js) nor
// the hold that keeps the next job back (hermes-hold.js) counts them as a change. One rule, used by both.

/** The setting names in a git config text, each with its value: [section "sub"] and key lines, read as text. Last one wins. */
function keysOf(text) {
  const out = {};
  let section = '';
  for (const raw of String(text || '').split(/\r?\n/)) {
    const s = raw.match(/^\s*\[([^\s\]"]+)(?:\s+"([^"]*)")?\s*\]/);
    if (s) { section = s[2] === undefined ? s[1].toLowerCase() : `${s[1].toLowerCase()}.${s[2]}`; continue; }
    const k = raw.match(/^\s*([A-Za-z][\w-]*)\s*(?:=\s*(.*))?$/);
    if (k && section) out[`${section}.${k[1].toLowerCase()}`] = (k[2] || '').trim();
  }
  return out;
}

/** The remotes a config text names: [remote "NAME"] sections. */
const remotesOf = (text) => new Set(Object.keys(keysOf(text)).map((k) => (k.match(/^remote\.(.+)\.[^.]+$/) || [])[1]).filter(Boolean));

/**
 * Lines ordinary git writes by itself that cannot run a command: branch.NAME.remote naming "." or a remote the config already had
 * (`wasText`), and branch.NAME.merge naming a branch (refs/heads/...). Anything else, including a branch.NAME.remote that is a URL or a
 * remote the config did not have, is a setting like any other.
 */
function harmlessLine(key, value, wasText) {
  if (/^branch\..+\.remote$/.test(key)) return value === '.' || remotesOf(wasText).has(value);
  if (/^branch\..+\.merge$/.test(key)) return /^refs\/heads\//.test(value);
  return false;
}

/**
 * Every line of a config as entries (section, key, value, in order, duplicates kept) and the comment lines; null when any line is not
 * plainly one of those (a continuation, text after a header, an odd form): a config read that way is never called the same.
 */
function entriesOf(text) {
  const entries = [];
  const comments = [];
  let section = null;
  for (const raw of String(text || '').split(/\r?\n/)) {
    const line = raw.trim();
    if (!line) continue;
    if (/^[#;]/.test(line)) { comments.push(line); continue; }
    const s = line.match(/^\[([^\s\]"]+)(?:\s+"([^"]*)")?\s*\]$/);
    if (s) { section = s[2] === undefined ? s[1].toLowerCase() : `${s[1].toLowerCase()}.${s[2]}`; continue; }
    if (line.endsWith('\\') || section === null) return null;
    const k = line.match(/^([A-Za-z][\w-]*)\s*(?:=\s*(.*))?$/);
    if (!k) return null;
    entries.push({ key: `${section}.${k[1].toLowerCase()}`, value: (k[2] || '').trim() });
  }
  return { entries, comments };
}

/**
 * Are two readings of one config the same as far as git can run anything? Identical text is. Otherwise they are when, after setting
 * aside the harmless lines (judged against the `before` text) that were added, removed or changed between them, every other entry and
 * comment is the same. Text that cannot be read as plain entries is never the same.
 */
function sameConfig(before, after) {
  if (before === after) return true;
  if (typeof before !== 'string' || typeof after !== 'string') return false;
  const a = entriesOf(before);
  const b = entriesOf(after);
  if (!a || !b) return false;
  const rest = (x) => x.entries.filter((e) => !harmlessLine(e.key, e.value, before)).map((e) => `${e.key}\u0000${e.value}`);
  if (JSON.stringify(a.comments) !== JSON.stringify(b.comments)) return false;
  // The other entries, in order, must be the same: nothing added, removed or changed besides the harmless lines.
  const ra = rest(a);
  const rb = rest(b);
  if (ra.length !== rb.length) return false;
  for (let i = 0; i < ra.length; i += 1) if (ra[i] !== rb[i]) return false;
  return true;
}

module.exports = { keysOf, remotesOf, harmlessLine, entriesOf, sameConfig };
