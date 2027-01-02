'use strict';
// Whether a database file only adds (spec 050, "What only adds means"). A list of what is allowed, never a list
// of what is dangerous: a statement that is not on it, or that cannot be read with certainty, needs the
// builder's yes. Pure: text in, what is new and what needs a yes out.

// The file as statements of tokens. Throws on anything that cannot be read with certainty.
function statements(sql) {
  const text = String(sql).replace(/^\uFEFF/, '');
  const out = [];
  let cur = [];
  let i = 0;
  const stop = (why) => { throw new Error(why); };
  while (i < text.length) {
    const c = text[i];
    const two = text.slice(i, i + 2);
    if (' \t\r\n\f'.includes(c)) { i += 1; continue; }
    if (two === '--') { while (i < text.length && text[i] !== '\n' && text[i] !== '\r') i += 1; continue; }
    if (two === '/*') {
      let depth = 1;
      i += 2;
      while (i < text.length && depth) {
        if (text.startsWith('/*', i)) { depth += 1; i += 2; } else if (text.startsWith('*/', i)) { depth -= 1; i += 2; } else i += 1;
      }
      if (depth) stop('a comment never closes');
      continue;
    }
    if (c === "'" || c === '"') {
      let v = '';
      let j = i + 1;
      for (;;) {
        if (j >= text.length) stop('a quoted text never closes');
        if (text[j] === c) { if (text[j + 1] === c) { v += c; j += 2; continue; } break; }
        v += text[j];
        j += 1;
      }
      cur.push({ t: c === "'" ? 'str' : 'name', v });
      i = j + 1;
      continue;
    }
    const word = /^[A-Za-z_][A-Za-z0-9_]*/.exec(text.slice(i));
    if (word) {
      const next = text[i + word[0].length];
      // E'..', U&'..', B'..': prefixed texts read by other rules.
      if (word[0].length === 1 && /[eubxn]/i.test(word[0]) && (next === "'" || next === '&')) stop('a text with its own escape rules');
      cur.push({ t: 'word', v: word[0].toLowerCase() });
      i += word[0].length;
      continue;
    }
    const num = /^\d+(\.\d+)?/.exec(text.slice(i));
    if (num) { cur.push({ t: 'num', v: num[0] }); i += num[0].length; continue; }
    if (c === ';') { if (cur.length) out.push(cur); cur = []; i += 1; continue; }
    if (two === '::') { cur.push({ t: 'p', v: two }); i += 2; continue; }
    if ('(),.[]=<>+-*/!~|&%:'.includes(c)) { cur.push({ t: 'p', v: c }); i += 1; continue; }
    stop(c === '$' ? 'a function body or a placeholder' : 'a character that cannot be read with certainty');
  }
  if (cur.length) out.push(cur);
  return out;
}

const PLAIN = /^[A-Za-z_][A-Za-z0-9_]{0,62}$/;
const NO = Symbol('needs a yes');

// A cursor over one statement; each take* moves only when it matches.
function reader(tokens) {
  let at = 0;
  const peek = (n = 0) => tokens[at + n];
  const isWord = (v, n = 0) => { const k = peek(n); return !!k && k.t === 'word' && k.v === v; };
  const isP = (v) => { const k = peek(); return !!k && k.t === 'p' && k.v === v; };
  const take = (...words) => {
    if (!words.every((w, n) => isWord(w, n))) return false;
    at += words.length;
    return true;
  };
  const punct = (v) => { if (!isP(v)) return false; at += 1; return true; };
  const ident = () => {
    const k = peek();
    if (!k || (k.t !== 'word' && k.t !== 'name') || !PLAIN.test(k.v)) throw NO;
    at += 1;
    return k.v;
  };
  // A name in this project's own schema.
  const table = () => {
    const first = ident();
    if (!punct('.')) return first;
    if (first !== 'public') throw NO;
    return ident();
  };
  const str = () => { const k = peek(); if (!k || k.t !== 'str') throw NO; at += 1; return k.v; };
  // A bracketed group, as its inner tokens.
  const group = () => {
    if (!punct('(')) throw NO;
    const from = at;
    for (let depth = 1; at < tokens.length; at += 1) {
      const k = tokens[at];
      if (k.t === 'p' && k.v === '(') depth += 1;
      if (k.t === 'p' && k.v === ')') { depth -= 1; if (!depth) { at += 1; return tokens.slice(from, at - 1); } }
    }
    throw NO;
  };
  const skip = () => { at += 1; };
  const end = () => { if (at < tokens.length) throw NO; };
  const rest = () => { const r = tokens.slice(at); at = tokens.length; return r; };
  return { peek, isWord, isP, take, punct, ident, table, str, group, skip, end, rest, done: () => at >= tokens.length };
}

const TYPES = new Set(('text boolean bool integer int int2 int4 int8 smallint bigint numeric decimal real date time timestamp timestamptz '
  + 'timetz interval uuid json jsonb bytea varchar char character inet float float4 float8 double').split(' '));

// A column's type: a built-in one, or one this change makes. Serial types and domains carry rules of their own.
function columnType(r, made) {
  const name = r.ident();
  if (!TYPES.has(name) && !made.types.has(name)) throw NO;
  if (name === 'double' && !r.take('precision')) throw NO;
  if (name === 'character') r.take('varying');
  if (r.isP('(')) { if (r.group().some((k) => k.t !== 'num' && k.v !== ',')) throw NO; }
  if (name === 'time' || name === 'timestamp') { if (!r.take('with', 'time', 'zone')) r.take('without', 'time', 'zone'); }
  while (r.punct('[')) { if (!r.punct(']')) throw NO; }
}

// A default that is one fixed value, the same for every row that is already there.
function fixedValue(r, made) {
  r.punct('-');
  const k = r.peek();
  if (!k) throw NO;
  if (k.t === 'str') r.str();
  else if (k.t === 'num') r.skip();
  else if (!(r.take('true') || r.take('false') || r.take('null'))) throw NO;
  if (r.punct('::')) columnType(r, made);
}

function createTable(r, made) {
  r.take('if', 'not', 'exists');
  const name = r.table();
  const inner = r.group();
  r.end();
  if (inner.some((k) => k.t === 'word' && (k.v === 'select' || k.v === 'like'))) throw NO;
  made.tables.add(name);
  made.objects.push({ kind: 'table', table: name });
}

function alterTable(r, made) {
  r.take('if', 'exists');
  r.take('only');
  const name = r.table();
  if (r.take('enable', 'row', 'level', 'security')) {
    r.end();
    if (!made.tables.has(name)) throw NO;
    made.secured.add(name);
    return;
  }
  do {
    if (!r.take('add')) throw NO;
    r.take('column');
    r.take('if', 'not', 'exists');
    const column = r.ident();
    if (['constraint', 'primary', 'foreign', 'unique', 'check', 'exclude'].includes(column)) throw NO;
    columnType(r, made);
    for (;;) {
      if (r.take('default')) fixedValue(r, made);
      else if (!r.take('null')) break;
    }
    if (!made.tables.has(name)) made.objects.push({ kind: 'column', table: name, name: column });
  } while (r.punct(','));
  r.end();
}

function createIndex(r, made, unique) {
  r.take('if', 'not', 'exists');
  if (r.isWord('on')) throw NO; // no name: nothing to confirm it by
  const name = r.ident();
  if (!r.take('on')) throw NO;
  r.take('only');
  const table = r.table();
  if (r.take('using')) r.ident();
  const inner = r.group();
  if (!made.tables.has(table)) {
    // On rows that exist: plain column names only, nothing unique, no expression or condition run over them.
    if (unique) throw NO;
    const c = reader(inner);
    do {
      c.ident();
      if (!c.take('asc')) c.take('desc');
      if (c.take('nulls')) { if (!(c.take('first') || c.take('last'))) throw NO; }
    } while (c.punct(','));
    c.end();
    r.end();
  } else if (!r.done()) {
    if (!r.take('where')) throw NO;
    r.rest();
  }
  made.objects.push({ kind: 'index', table, name });
}

function oneStatement(tokens, made) {
  const r = reader(tokens);
  if (r.take('create', 'table')) return createTable(r, made);
  if (r.take('alter', 'table')) return alterTable(r, made);
  if (r.take('create', 'index')) return createIndex(r, made, false);
  if (r.take('create', 'unique', 'index')) return createIndex(r, made, true);
  if (r.take('create', 'type')) {
    const name = r.table();
    if (!r.take('as', 'enum')) throw NO;
    if (r.group().some((k) => k.t !== 'str' && k.v !== ',')) throw NO;
    r.end();
    made.types.add(name);
    return made.objects.push({ kind: 'type', name });
  }
  if (r.take('alter', 'type')) {
    const type = r.table();
    if (!r.take('add', 'value')) throw NO;
    r.take('if', 'not', 'exists');
    const name = r.str();
    if (r.take('before') || r.take('after')) r.str();
    r.end();
    if (!PLAIN.test(name)) throw NO;
    return made.objects.push({ kind: 'value', type, name });
  }
  if (r.take('comment', 'on')) {
    if (!(r.take('table') || r.take('column') || r.take('index') || r.take('type'))) throw NO;
    do r.ident(); while (r.punct('.'));
    if (!r.take('is')) throw NO;
    if (r.str().startsWith('@')) throw NO; // some servers read these as settings
    return r.end();
  }
  if (r.take('create', 'policy')) {
    if (r.peek() && r.peek().t === 'name') r.skip(); // a policy is often named by a sentence
    else r.ident();
    if (!r.take('on')) throw NO;
    if (!made.tables.has(r.table())) throw NO;
    return r.rest();
  }
  if (r.take('grant')) {
    const privileges = ['select', 'insert', 'update', 'delete', 'all', 'privileges'];
    do { if (!privileges.some((p) => r.take(p))) throw NO; } while (r.punct(',') || r.isWord('privileges'));
    if (!r.take('on')) throw NO;
    r.take('table');
    if (!made.tables.has(r.table())) throw NO;
    if (!r.take('to')) throw NO;
    do r.ident(); while (r.punct(','));
    return r.end();
  }
  throw NO;
}

const opening = (tokens) => tokens.slice(0, 6).map((k) => (k.t === 'str' ? "'…'" : k.v)).join(' ');

// files: [{ name, sql }] in the order they run. Returns { objects, tables, yes: [{ file, why }] }.
function readChange(files) {
  const made = { tables: new Set(), types: new Set(), secured: new Set(), objects: [] };
  const yes = [];
  for (const f of files) {
    let list;
    try { list = statements(f.sql); } catch (e) { yes.push({ file: f.name, why: `it holds ${e.message}` }); continue; }
    for (const s of list) {
      try { oneStatement(s, made); } catch (e) {
        if (e !== NO) throw e;
        yes.push({ file: f.name, why: `it does more than add: "${opening(s)}"` });
      }
    }
  }
  for (const t of made.tables) if (!made.secured.has(t)) yes.push({ file: files.map((f) => f.name).join(', '), why: `the new table ${t} does not turn on row level security, so anyone could read it` });
  return { objects: made.objects, tables: [...made.tables], yes };
}

module.exports = { statements, readChange };
