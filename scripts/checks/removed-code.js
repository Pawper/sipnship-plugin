'use strict';
// What a change took away. A small model asked to add something may delete or rename what was already there, and the change still
// opens. This reads the files plainly, before and after, and names what went: an exported function, class, value or type, and a test's
// title; and a test that stays but now checks something else. An export is matched by its name alone, per file, so `const water = ...`
// written as `function water`, or moved into `export { water }`, is still there. It does not set a job aside, because an issue can rightly ask for a removal; it makes the held change say so first.
//
// What it cannot see, and says so when it speaks: anything inside a function (a line removed, what it does changed), a name that is
// not exported, what a function does inside, an export made another way (`export * from`), a test written another way, and any file that is not script or test code.
// A name that went and another that came in the same file may be a rename; it cannot tell the two apart, so it says "removed or renamed".

const { spawnSync } = require('../../console/child');
const fs = require('fs');
const path = require('path');

const READABLE = /\.(ts|tsx|js|jsx|mjs|cjs)$/;
const DECLARED = /^[ \t]*export\s+(?:declare\s+)?(?:default\s+)?(?:abstract\s+)?(?:async\s+)?(function\*?|class|const|let|var|type|interface|enum)\s+([A-Za-z_$][\w$]*)/gm;
const LISTED = /^[ \t]*export\s*(?:type\s*)?\{([^}]*)\}/gm;
const DEFAULT_ANON = /^[ \t]*export\s+default\s+(?!(?:async\s+)?(?:function|class|abstract)\b)/m;
const COMMONJS = /^[ \t]*(?:module\.)?exports\.([A-Za-z_$][\w$]*)\s*=/gm;
const COMMONJS_OBJECT = /^[ \t]*module\.exports\s*=\s*\{([^}]*)\}/gm;
const TITLE = /\b(?:test|it|describe)(?:\.(?:only|skip|each|concurrent|todo))*\s*\(\s*(['"`])((?:\\.|(?!\1)[^\\])*)\1/g;

const KIND = { function: 'function', 'function*': 'function', class: 'class', const: 'value', let: 'value', var: 'value', type: 'type', interface: 'type', enum: 'type' };

/** The names a file's text exports and the titles of the tests in it. Plain reading with patterns, nothing is run. */
function namesIn(text) {
  const items = new Map();
  const add = (kind, name) => items.set(`export\u0000${name}`, { kind, name });
  const clean = String(text).replace(/\/\*[\s\S]*?\*\//g, '').replace(/^[ \t]*\/\/.*$/gm, '');
  for (const m of clean.matchAll(DECLARED)) add(KIND[m[1]], m[2]);
  for (const m of clean.matchAll(LISTED)) {
    for (const part of m[1].split(',')) {
      const name = part.trim().split(/\s+as\s+/).pop().trim();
      if (/^[A-Za-z_$][\w$]*$/.test(name)) add('export', name);
    }
  }
  for (const m of clean.matchAll(COMMONJS)) add('function', m[1]);
  for (const m of clean.matchAll(COMMONJS_OBJECT)) {
    for (const part of m[1].split(',')) {
      const name = part.split(':')[0].trim();
      if (/^[A-Za-z_$][\w$]*$/.test(name)) add('function', name);
    }
  }
  if (DEFAULT_ANON.test(clean)) add('export', 'default');
  // A test is its title and its text, from the title to the end of its call, spacing ignored. When the end cannot be found plainly
  // (a quote or bracket left open), the text runs to where the next test starts.
  const starts = [...clean.matchAll(TITLE)];
  starts.forEach((m, i) => {
    const end = endOfCall(clean, m.index + m[0].indexOf('('));
    const stop = end >= 0 ? end : (starts[i + 1] ? starts[i + 1].index : clean.length);
    const key = `test\u0000${m[2]}`;
    const text = clean.slice(m.index, stop).replace(/\s+/g, '');
    items.set(key, { kind: 'test', name: m[2], group: /^describe/.test(m[0]), text: (items.has(key) ? items.get(key).text : '') + text });
  });
  return items;
}

/** Where the call whose opening bracket is at `open` ends: the index after its closing bracket, or -1 when it cannot be found plainly. */
function endOfCall(text, open) {
  let depth = 0;
  for (let i = open; i < text.length; i++) {
    const c = text[i];
    if (c === '"' || c === "'" || c === '`') {
      i++;
      while (i < text.length && text[i] !== c) { if (text[i] === '\\') i++; i++; }
      if (i >= text.length) return -1;
    } else if (c === '(') depth++;
    else if (c === ')' && --depth === 0) return i + 1;
  }
  return -1;
}

const gitShow = (copy, base, file) => {
  const r = spawnSync('git', ['-c', 'core.hooksPath=/dev/null', '-c', 'core.fsmonitor=false', '-C', copy, 'show', `${base}:${file}`], { encoding: 'utf8', timeout: 30000 });
  return r.status === 0 ? r.stdout : null;
};

/**
 * What the changed files took away from what was there at `base`. `paths` are the changed files (relative to the copy).
 * Returns { removed: [{ file, kind, name, gone }], changed: [{ file, name }] (tests kept whose text changed), unread: [files not read] }. A file that is no longer there has all of its names gone.
 */
function removedFrom(copy, base, paths) {
  const removed = [];
  const changed = [];
  const unread = [];
  for (const file of paths) {
    if (!READABLE.test(file)) { unread.push(file); continue; }
    const before = gitShow(copy, base, file);
    if (before === null) continue; // a new file took nothing away
    const here = path.join(copy, file);
    const gone = !fs.existsSync(here);
    const after = gone ? new Map() : namesIn(fs.readFileSync(here, 'utf8'));
    for (const [key, item] of namesIn(before)) {
      if (!after.has(key)) removed.push({ file, kind: item.kind, name: item.name, gone });
      else if (item.kind === 'test' && !item.group && after.get(key).text !== item.text) changed.push({ file, name: item.name });
    }
  }
  return { removed, changed, unread };
}

const WHAT = { function: 'the function', class: 'the class', value: 'the value', type: 'the type', export: 'the export', test: 'the test' };

/** Plain words for the held change, or '' when nothing was taken away. */
function words({ removed, changed = [] }) {
  if (!removed.length && !changed.length) return '';
  const rewritten = changed.slice(0, 8).map((c) => `the test "${c.name}" in ${c.file} now checks something else`);
  const rewrote = changed.length ? `${changed.length > rewritten.length ? `${rewritten.join('; ')}, and ${changed.length - rewritten.length} more` : rewritten.join('; ')}. ` : '';
  const limits = 'This was found by reading the files plainly (exported names, test titles and the text of each test); it cannot see a line taken out of inside a function, a change to what a function does, a name that is not exported, or any file that is not script or test code.';
  const ask = 'If the issue asked for that, nothing is wrong; if it only asked for something to be added, this should not land as it is. ';
  if (!removed.length) return `This change rewrites a test that was already there: ${rewrote}${ask}${limits}`;
  const shown = removed.slice(0, 8).map((r) => (r.kind === 'test' ? `${WHAT.test} "${r.name}"` : `${WHAT[r.kind]} ${r.name}`) + ` in ${r.file}${r.gone ? ' (the whole file is gone)' : ''}`);
  const more = removed.length > shown.length ? `, and ${removed.length - shown.length} more` : '';
  return `This change removes or renames code that was already there: ${shown.join('; ')}${more}. ${changed.length ? `It also changes tests that stay: ${rewrote}` : ''}${ask}${limits}`;
}

module.exports = { namesIn, removedFrom, words };
