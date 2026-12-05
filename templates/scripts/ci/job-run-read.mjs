// How scripts/ci/job-run.mjs reads a workflow: the YAML it is written in, and
// GitHub's expressions in its "if" lines and ${{ }} values, with GitHub's own
// rules (case-blind comparisons, && and || giving a value, a step's "if"
// read with success() unless it names a status). Anything it does not read is
// refused (Cannot), never guessed.
import { existsSync } from 'node:fs';
import { resolve } from 'node:path';

export class Cannot extends Error {}

// ---- the YAML a workflow is written in: block maps and lists, block and
// quoted scalars, one-line flow lists. Anchors are refused, never guessed.
export function parseYaml(text) {
  const lines = text.replace(/\r/g, '').split('\n');
  let i = 0;
  const indent = (l) => l.length - l.trimStart().length;
  const blank = (l) => /^\s*(#.*)?$/.test(l);
  const isItem = (l) => /^\s*-(\s|$)/.test(l);
  const keyRe = /^("(?:[^"\\]|\\.)*"|'(?:[^']|'')*'|[^\s'"#\-][^:]*?|-[^\s:][^:]*?)\s*:(?:\s+(.*)|\s*)$/;
  const skip = () => { while (i < lines.length && blank(lines[i])) i++; };
  function node(min) {
    skip();
    if (i >= lines.length || indent(lines[i]) < min) return null;
    return isItem(lines[i]) ? list(indent(lines[i])) : map(indent(lines[i]));
  }
  function more(s, ind) {
    // A plain value carried on to more deeply indented lines.
    while (i < lines.length && !blank(lines[i]) && indent(lines[i]) > ind && !isItem(lines[i]) && typeof s === 'string') { s += ' ' + lines[i].trim(); i++; }
    return s;
  }
  function blockScalar(head, ind) {
    const marks = /^[|>]([-+0-9]*)/.exec(head)[1];
    const style = head[0], chomp = marks.includes('-') ? 'strip' : marks.includes('+') ? 'keep' : 'clip';
    const body = [];
    let bi = -1;
    while (i < lines.length && (/^\s*$/.test(lines[i]) || indent(lines[i]) > ind)) {
      if (bi < 0 && !/^\s*$/.test(lines[i])) bi = indent(lines[i]);
      body.push(lines[i]); i++;
    }
    let out = body.map((l) => (bi < 0 ? '' : l.slice(bi)));
    if (style === '>') out = out.reduce((a, l) => { if (l === '') a.push(''); else if (a.length && a[a.length - 1] !== '' && !/^\s/.test(l)) a[a.length - 1] += ' ' + l; else a.push(l); return a; }, []);
    let s = out.join('\n').replace(/\n+$/, '');
    if (chomp === 'clip' && s) s += '\n';
    if (chomp === 'keep') s = out.join('\n') + '\n';
    return s;
  }
  function value(rest, ind) {
    if (rest === undefined || rest === '' || /^#/.test(rest)) {
      skip();
      if (i < lines.length && indent(lines[i]) === ind && isItem(lines[i])) return list(ind);
      return node(ind + 1);
    }
    if (/^[|>][-+0-9]*\s*(#.*)?$/.test(rest)) return blockScalar(rest, ind);
    return more(scalar(rest), ind);
  }
  function map(ind) {
    const out = {};
    for (;;) {
      skip();
      if (i >= lines.length || indent(lines[i]) !== ind || isItem(lines[i])) return out;
      const m = keyRe.exec(lines[i].trim());
      if (!m) throw new Cannot(`line ${i + 1} of the workflow could not be read`);
      i++;
      out[scalar(m[1])] = value(m[2], ind);
    }
  }
  function list(ind) {
    const out = [];
    for (;;) {
      skip();
      if (i >= lines.length || indent(lines[i]) !== ind || !isItem(lines[i])) return out;
      const after = lines[i].trimStart().slice(1);
      const content = after.trimStart();
      const at = ind + 1 + (after.length - content.length);
      if (content === '' || content.startsWith('#')) { i++; out.push(node(ind + 1)); continue; }
      if (keyRe.test(content) && !/^['"]/.test(content)) { lines[i] = ' '.repeat(at) + content; out.push(map(at)); continue; }
      i++;
      out.push(more(scalar(content), ind));
    }
  }
  return node(0) ?? {};
}

function scalar(s) {
  s = s.trim();
  if (s.startsWith("'")) {
    const m = /^'((?:[^']|'')*)'/.exec(s);
    if (!m) throw new Cannot('a quoted value runs on past its line');
    return m[1].replace(/''/g, "'");
  }
  if (s.startsWith('"')) {
    const m = /^"((?:[^"\\]|\\.)*)"/.exec(s);
    if (!m) throw new Cannot('a quoted value runs on past its line');
    return m[1].replace(/\\(.)/g, (_, c) => ({ n: '\n', t: '\t', r: '\r', '0': '\0' })[c] ?? c);
  }
  if (/^[&*!]/.test(s)) throw new Cannot('the workflow uses an anchor or a tag, which this run does not read');
  if (s.startsWith('[')) {
    const inner = s.slice(1, s.lastIndexOf(']'));
    const items = []; let cur = '', q = '';
    for (const c of inner) {
      if (q) { cur += c; if (c === q) q = ''; } else if (c === "'" || c === '"') { q = c; cur += c; } else if (c === ',') { items.push(cur); cur = ''; } else cur += c;
    }
    if (cur.trim()) items.push(cur);
    return items.map((x) => scalar(x));
  }
  s = s.replace(/\s+#.*$/, '').trim();
  if (s === 'true' || s === 'false') return s === 'true';
  if (s === 'null' || s === '~') return null;
  if (/^-?\d+(\.\d+)?$/.test(s)) return Number(s);
  return s;
}

// ---- GitHub's expressions: literals, contexts, operators and functions.
function tokens(src) {
  const out = []; let i = 0;
  while (i < src.length) {
    const c = src[i];
    if (/\s/.test(c)) { i++; continue; }
    if (c === "'") { let j = i + 1, s = ''; for (;;) { if (j >= src.length) throw new Cannot('an expression has an unclosed text'); if (src[j] === "'") { if (src[j + 1] === "'") { s += "'"; j += 2; continue; } break; } s += src[j++]; } out.push({ t: 'str', v: s }); i = j + 1; continue; }
    const num = /^(0x[0-9a-f]+|\d+(\.\d+)?)/i.exec(src.slice(i));
    if (num) { out.push({ t: 'num', v: Number(num[0]) }); i += num[0].length; continue; }
    const id = /^[A-Za-z_][A-Za-z0-9_-]*/.exec(src.slice(i));
    if (id) { out.push({ t: 'id', v: id[0] }); i += id[0].length; continue; }
    const op = /^(==|!=|<=|>=|&&|\|\||[!<>()[\],.*])/.exec(src.slice(i));
    if (!op) throw new Cannot(`an expression has a sign this run does not read: ${c}`);
    out.push({ t: 'op', v: op[0] }); i += op[0].length;
  }
  return out;
}
export const lower = (v) => String(v).toLowerCase();
export function str(v) { return v === null || v === undefined ? '' : typeof v === 'object' ? JSON.stringify(v, null, 2) : String(v); }
export function truthy(v) { return !(v === null || v === undefined || v === false || v === 0 || v === '' || Number.isNaN(v)); }
function num(v) { if (v === null || v === undefined) return 0; if (typeof v === 'boolean') return v ? 1 : 0; if (typeof v === 'number') return v; if (typeof v === 'string') return v.trim() === '' ? 0 : Number(v); return NaN; }
function same(a, b) {
  if (typeof a === 'string' && typeof b === 'string') return lower(a) === lower(b);
  if (typeof a === typeof b && typeof a !== 'object') return a === b;
  if (a !== null && b !== null && typeof a === 'object' && typeof b === 'object') return a === b;
  return num(a) === num(b);
}
export function prop(o, k) {
  if (o === null || o === undefined) return null;
  if (Array.isArray(o) && typeof k === 'string' && o.filtered) return Object.assign(o.flatMap((x) => { const v = prop(x, k); return v === null ? [] : [v]; }), { filtered: true });
  if (typeof k === 'number') return Array.isArray(o) ? (o[k] ?? null) : null;
  if (typeof o !== 'object') return null;
  const key = Object.keys(o).find((x) => lower(x) === lower(k));
  // A secret the run was not handed whole is read from the job's own env, where its workflow named it.
  if (key === undefined && o[FROM_ENV] && typeof k === 'string') return process.env[k] ?? null;
  return key === undefined ? null : o[key];
}
export const FROM_ENV = Symbol('secrets from env');
const CONTEXTS = ['github', 'needs', 'steps', 'runner', 'secrets', 'vars', 'env', 'inputs', 'job'];
export function evaluate(src, ctx) {
  const ts = tokens(src); let p = 0;
  const peek = () => ts[p], eat = (v) => { if (ts[p] && ts[p].v === v) { p++; return true; } return false; };
  const want = (v) => { if (!eat(v)) throw new Cannot(`an expression lacks "${v}"`); };
  function or() { let a = and(); while (eat('||')) { const b = and(); a = truthy(a) ? a : b; } return a; }
  function and() { let a = eq(); while (eat('&&')) { const b = eq(); a = truthy(a) ? b : a; } return a; }
  function eq() { let a = cmp(); for (;;) { if (eat('==')) a = same(a, cmp()); else if (eat('!=')) a = !same(a, cmp()); else return a; } }
  function cmp() {
    let a = unary();
    for (const op of ['<=', '>=', '<', '>']) {
      if (eat(op)) { const b = unary(); const [x, y] = typeof a === 'string' && typeof b === 'string' ? [lower(a), lower(b)] : [num(a), num(b)]; a = op === '<' ? x < y : op === '>' ? x > y : op === '<=' ? x <= y : x >= y; }
    }
    return a;
  }
  function unary() { return eat('!') ? !truthy(unary()) : post(primary()); }
  function post(v) {
    for (;;) {
      if (eat('.')) { if (eat('*')) { v = Object.assign(v === null ? [] : Array.isArray(v) ? v.slice() : Object.values(v), { filtered: true }); continue; } const t = ts[p++]; if (!t || t.t !== 'id') throw new Cannot('an expression lacks a name after a dot'); v = prop(v, t.v); continue; }
      if (eat('[')) { if (eat('*')) { want(']'); v = Object.assign(v === null ? [] : Object.values(v), { filtered: true }); continue; } const k = or(); want(']'); v = prop(v, k); continue; }
      return v;
    }
  }
  function primary() {
    const t = ts[p++];
    if (!t) throw new Cannot('an expression ends too soon');
    if (t.t === 'str' || t.t === 'num') return t.v;
    if (t.v === '(') { const v = or(); want(')'); return v; }
    if (t.t !== 'id') throw new Cannot(`an expression has "${t.v}" where a value belongs`);
    if (/^(true|false|null)$/.test(t.v)) return t.v === 'null' ? null : t.v === 'true';
    if (peek() && peek().v === '(') {
      p++; const args = [];
      if (!eat(')')) { do args.push(or()); while (eat(',')); want(')'); }
      return call(t.v.toLowerCase(), args);
    }
    if (!CONTEXTS.includes(t.v.toLowerCase())) throw new Cannot(`the workflow reads "${t.v}", which this run does not have`);
    return ctx[t.v.toLowerCase()] ?? null;
  }
  function call(f, a) {
    switch (f) {
      case 'success': return ctx.status === 'success';
      case 'failure': return ctx.status === 'failure';
      case 'always': return true;
      case 'cancelled': return false;
      case 'contains': return Array.isArray(a[0]) ? a[0].some((x) => same(x, a[1])) : lower(str(a[0])).includes(lower(str(a[1])));
      case 'startswith': return lower(str(a[0])).startsWith(lower(str(a[1])));
      case 'endswith': return lower(str(a[0])).endsWith(lower(str(a[1])));
      case 'format': return str(a[0]).replace(/\{\{|\}\}|\{(\d+)\}/g, (m, n) => (m === '{{' ? '{' : m === '}}' ? '}' : str(a[Number(n) + 1])));
      case 'join': return Array.isArray(a[0]) ? a[0].map(str).join(a.length > 1 ? str(a[1]) : ',') : str(a[0]);
      case 'tojson': return JSON.stringify(a[0], null, 2);
      case 'fromjson': try { return JSON.parse(str(a[0])); } catch { throw new Cannot('an expression reads a value that is not JSON'); }
      case 'hashfiles':
        if (a.some((x) => /[*?[\]{}!]/.test(str(x)))) throw new Cannot('hashFiles with a pattern is not read here');
        return a.some((x) => existsSync(resolve(ctx.root || '.', str(x)))) ? 'present' : '';
      default: throw new Cannot(`the workflow calls ${f}(), which this run does not have`);
    }
  }
  const v = or();
  if (p < ts.length) throw new Cannot(`an expression has more after its end: ${ts[p].v}`);
  return v;
}
export const interp = (s, ctx) => (typeof s === 'string' ? s.replace(/\$\{\{([\s\S]*?)\}\}/g, (_, e) => str(evaluate(e, ctx))) : s);
export function holds(cond, ctx) {
  if (cond === undefined || cond === null) return ctx.status === 'success';
  if (typeof cond !== 'string') return truthy(cond);
  const whole = /^\s*\$\{\{([\s\S]*)\}\}\s*$/.exec(cond);
  const e = whole ? whole[1] : cond;
  const v = truthy(evaluate(e, ctx));
  return /\b(success|failure|always|cancelled)\s*\(/i.test(e) ? v : ctx.status === 'success' && v;
}
