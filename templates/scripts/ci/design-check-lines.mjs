// The design check's reading of added lines (part of design-check.mjs): raw
// literals, token names, multiples, browser tooltips and words, as
// scripts/design/design-lib.sh reads them.
import { writeSync } from 'node:fs';

const err = (s) => writeSync(2, `${s}\n`);
export const lines = (text) => String(text ?? '').replace(/\r/g, '').split('\n');
const escaped = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');

// ------------------------------------------------------------- the allow lists
const CLASSES = { space: '\\s', digit: '0-9', alpha: 'a-zA-Z', alnum: 'a-zA-Z0-9', upper: 'A-Z', lower: 'a-z', blank: ' \\t',
  xdigit: '0-9A-Fa-f', punct: '!-\\/:-@\\[-`{-~', word: '\\w' };
/** awk -v reads backslash escapes before the pattern is one. */
const awkV = (s) => s.replace(/\\(.)/g, (all, c) => (c === 't' ? '\t' : c === 'n' ? '\n' : c));
/** A pattern as awk reads it, as a JavaScript one. */
function ere(pattern) {
  const source = pattern.replace(/\[\[:([a-z]+):\]\]|\[:([a-z]+):\]/g, (all, whole, inner) => {
    if (whole) return CLASSES[whole] ? `[${CLASSES[whole]}]` : all;
    return CLASSES[inner] ?? all;
  });
  try {
    return new RegExp(source);
  } catch {
    err(`A line in the check's allow list is not a readable pattern: ${pattern}`);
    process.exit(1);
  }
}

// ------------------------------------------------------------ reading a diff
/** Each added line of a zero-context diff, with its file and line number. */
function added(diff) {
  const list = [];
  let file = '';
  let line = 0;
  for (const l of lines(diff)) {
    if (l.startsWith('+++ ')) file = l.replace(/^\+\+\+ b\//, '').replace(/^\+\+\+ /, '');
    else if (l.startsWith('@@')) line = parseInt(l.replace(/^@@ -[0-9,]+ \+/, ''), 10) || 0;
    else if (l.startsWith('+')) list.push({ file, line: line++, text: l.slice(1) });
  }
  return list;
}
const found = (a, hits) => `${a.file}:${a.line}: [${hits.join(', ')}] ${a.text}`;

/** design_literals: a raw colour, a size or a font name on an added line. */
export function literals(diff, fonts, allow) {
  const skip = ere(awkV(`^[[:space:]]*(//|/\\\\*|\\\\*|#)|@media${allow ? `|${allow}` : ''}`));
  const font = fonts.length ? new RegExp(`["'](${fonts.map(escaped).join('|')})["']`) : null;
  const out_ = [];
  for (const a of added(diff)) {
    const t = a.text;
    if (skip.test(t)) continue;
    const hits = [];
    for (const m of t.matchAll(/#[0-9a-fA-F]{3}([0-9a-fA-F]{3})?([0-9a-fA-F]{2})?([^0-9a-zA-Z_-]|$)/g)) hits.push(m[0].replace(/[^0-9a-fA-F#]$/, ''));
    for (const m of t.matchAll(/0[xX][fF][fF][0-9a-fA-F]{6}/g)) hits.push(m[0]);
    const size = /[0-9]+(\.[0-9]+)?\.?(px|dp|sp)([^a-zA-Z0-9_]|$)/;
    let s = t;
    for (let m = size.exec(s); m; m = size.exec(s)) {
      const value = m[0].replace(/[^a-z0-9.]$/, '');
      const number = Number(value.replace(/\.?(px|dp|sp).*/, ''));
      const before = m.index > 0 ? s[m.index - 1] : ' ';
      if (!/[a-zA-Z0-9_.-]/.test(before) && number !== 0 && number !== 0.5 && number !== 1) hits.push(value);
      s = s.slice(m.index + m[0].length);
    }
    const f = font?.exec(t);
    if (f) hits.push(f[1]);
    if (hits.length) out_.push(found(a, hits));
  }
  return out_;
}

/** css_var_gaps: a token name read that nothing defines. */
export function varGaps(diff, defined) {
  const known = new Set([...defined.matchAll(/(--[A-Za-z0-9_-]+)[^\S\n]*:/g)].map((m) => m[1]));
  const gaps = [];
  for (const a of added(diff)) {
    const seen = new Set();
    for (const [, name] of a.text.matchAll(/var\(\s*(--[A-Za-z0-9_-]+)/g)) {
      if (known.has(name) || seen.has(name)) continue;
      seen.add(name);
      gaps.push(`${a.file}:${a.line}: ${name}`);
    }
  }
  return gaps;
}

/** token_multiples: the rule "sizes by name". */
export function multiples(diff) {
  const tok = 'var\\(\\s*--(space|radius|icon)-[A-Za-z0-9_-]+\\s*\\)';
  const num = '-?[0-9]*\\.?[0-9]+';
  const after = new RegExp(`${tok}\\s*[*/]\\s*${num}`);
  const before = new RegExp(`${num}\\s*\\*\\s*${tok}`);
  const negA = new RegExp(`${tok}\\s*\\*\\s*-1([^0-9.]|$)`, 'g');
  const negB = new RegExp(`(^|[^0-9.])-1\\s*\\*\\s*${tok}`, 'g');
  const list = [];
  for (const a of added(diff)) {
    if (!a.file.endsWith('.css')) continue;
    let s = a.text.replace(/\/\*[\s\S]*?\*\//g, '');
    if (/^\s*(\/\*|\*)/.test(s)) continue;
    const hits = [];
    for (let i = s.indexOf('calc('); i >= 0; i = s.indexOf('calc(')) {
      const rest = s.slice(i);
      let end = 0;
      for (let k = 0, depth = 0; k < rest.length; k++) {
        if (rest[k] === '(') depth++;
        else if (rest[k] === ')' && --depth === 0) { end = k + 1; break; }
      }
      if (!end) break;
      const x = rest.slice(0, end);
      s = rest.slice(end);
      if (/[0-9.](%|vw|vh|vmin|vmax|dvh|svh|lvh|dvw|svw|lvw)([^a-zA-Z]|$)/.test(x)) continue;
      const y = x.replace(negA, 'N').replace(negB, 'N');
      if (after.test(y) || before.test(y)) hits.push(x);
    }
    if (hits.length) list.push(found(a, hits));
  }
  return list;
}

/** The browser's own tooltip added to a web file. */
export function tooltips(diff, allow) {
  const skip = ere(awkV(allow));
  const list = [];
  for (const a of added(diff)) {
    const t = a.text;
    if (!/\.(tsx?|jsx?|mjs|cjs|html?|css|vue|svelte|astro)$/.test(a.file) || /\.(test|spec)\./.test(a.file) || skip.test(t)) continue;
    if (/(^|[^-a-zA-Z0-9_.])title=(["']|\$\{)/.test(t) || /\.title\s*=([^=]|$)/.test(t) || /setAttribute\(\s*["']title["']/.test(t)) {
      list.push(`${a.file}:${a.line}: ${t}`);
    }
  }
  return list;
}

export const section = (text, want) => {
  const list = [];
  let on = false;
  for (const l of lines(text)) {
    if (/^\s*#/.test(l) || /^\s*$/.test(l)) continue;
    if (/^[a-z][a-z -]*:\s*$/.test(l)) { on = l.trimEnd() === `${want}:`; continue; }
    if (on) list.push(l.trim());
  }
  return list;
};

/** copy_literals: words put on a screen as a literal. */
export function copyLiterals(diff, calls, allowed) {
  const allow = allowed ? ere(`^(${allowed})$`) : null;
  const call = calls.length ? new RegExp(`(${calls.map(escaped).join('|')})\\s*\\(\\s*["'\`]`) : null;
  const attribute = /(title|label|placeholder|alt|aria-label)\s*[=:]\s*\{?\s*["'`]/;
  const quoted = (s) => {
    const k = s.indexOf(s[0], 1);
    return k < 0 ? '' : s.slice(0, k + 1);
  };
  const inner = (lit) => (lit[0] === '`' && lit.includes('${') ? '' : lit.slice(1, -1));
  const list = [];
  for (const a of added(diff)) {
    const t = a.text;
    if (/^\s*(\/\/|\/\*|\*|#|<!--)/.test(t)) continue;
    const hits = [];
    const add = (s) => { if (/[A-Za-z]/.test(s) && !allow?.test(s)) hits.push(s); };
    if (/\.(tsx|jsx|vue|svelte|html?)$/.test(a.file)) {
      const child = />[^<>{}]*</;
      let s = t;
      for (let m = child.exec(s); m; m = child.exec(s)) {
        const c = m[0].slice(1, -1).trim();
        const pre = m.index > 0 ? s[m.index - 1] : '';
        if (pre !== '=' && pre !== '-' && !/[=&|();]/.test(c)) add(c);
        s = s.slice(m.index + m[0].length - 1);
      }
    }
    for (const re of [attribute, call]) {
      if (!re) continue;
      let s = t;
      for (let m = re.exec(s); m; m = re.exec(s)) {
        if (m.index === 0 || !/[A-Za-z0-9_$.-]/.test(s[m.index - 1])) {
          const lit = quoted(s.slice(m.index + m[0].length - 1));
          if (lit) add(inner(lit));
        }
        s = s.slice(m.index + m[0].length);
      }
    }
    if (hits.length) list.push(found(a, hits));
  }
  return list;
}
