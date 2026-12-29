#!/usr/bin/env node
// Fail when a workflow file is one GitHub would refuse to read. GitHub refuses a file that is not valid YAML as a
// whole, or has no `on`, no `jobs`, a job with neither `runs-on` nor `uses`, a step with neither `run` nor `uses`, a
// `needs` naming no job, a key at the wrong depth, or a value with ${{ }} past 21000 characters: it then runs nothing, and every push makes a failed run with no
// job in it. A check that reads lines of text cannot see that (a plain value holding a colon and a space once passed
// every check and stopped the drive's wake for 21 hours). Node only, no package: a small reader for the part of YAML
// workflow files use (mappings, lists, quoted and plain values, block text, flow lists, anchors and aliases).
// It also fails on what GitHub reads but every run would then fail on: a job reading needs or steps it does not have,
// a repository script run with no checkout or that is not there, and a call its job's permissions refuse.
// Usage: node scripts/ci/workflows-check.mjs [FILE...]   (no file: every workflow here and every one the plugin ships)
import { readdirSync, readFileSync, existsSync } from "node:fs";

const COLON = "a plain value holds a colon and a space, which YAML reads as the start of a key; put the value in quotes";

function fail(line, msg) { throw Object.assign(new Error(msg), { line }); }

/** Closing quote's index for a quoted text starting at s[at], or -1. */
function closeAt(s, at) {
  const q = s[at];
  for (let i = at + 1; i < s.length; i++) {
    if (q === '"' && s[i] === "\\") i++;
    else if (s[i] === q) { if (q === "'" && s[i + 1] === "'") i++; else return i; }
  }
  return -1;
}

/** The value of a flow list or map written in one piece, `[a, b]` or `{a: 1}`; throws on what is not closed. */
function flow(s, line) {
  let i = 0;
  const skip = () => { while (i < s.length && /\s/.test(s[i])) i++; };
  const one = (inMap) => {
    skip();
    if (s[i] === "[" || s[i] === "{") {
      const open = s[i], close = open === "[" ? "]" : "}";
      i++;
      const list = [], map = new Map();
      for (;;) {
        skip();
        if (i >= s.length) fail(line, "a list or map in [ ] or { } is never closed");
        if (s[i] === close) { i++; break; }
        const key = one(open === "{");
        skip();
        if (open === "{" && s[i] === ":") { i++; map.set(String(key), one(false)); } else list.push(key);
        skip();
        if (s[i] === ",") i++;
        else if (s[i] !== close) fail(line, "a list or map in [ ] or { } has something where a comma should be");
      }
      return open === "[" ? list : map;
    }
    if (s[i] === '"' || s[i] === "'") {
      const e = closeAt(s, i);
      if (e < 0) fail(line, "a quoted value is never closed");
      const v = s.slice(i + 1, e); i = e + 1; return v;
    }
    const from = i;
    while (i < s.length && !(",]}".includes(s[i]) || (inMap && s[i] === ":" && /[\s,]|$/.test(s[i + 1] ?? "")))) i++;
    return s.slice(from, i).trim();
  }
  const v = one(false);
  skip();
  if (i < s.length && s[i] !== "#") fail(line, "there is text after the closing bracket");
  return v;
}

const balanced = (s) => { // are the brackets of a flow value closed, ignoring quoted text
  let d = 0;
  for (let i = 0; i < s.length; i++) {
    if (s[i] === '"' || s[i] === "'") { const e = closeAt(s, i); if (e < 0) return true; i = e; }
    else if (s[i] === "[" || s[i] === "{") d++;
    else if (s[i] === "]" || s[i] === "}") d--;
  }
  return d <= 0;
};

/** Reads YAML text into {v, line} nodes: a Map for a mapping, an array for a list, else a string or null. Throws {line}. */
export function parse(text) {
  const raw = text.replace(/\r/g, "").split("\n");
  const anchors = {};
  let pos = 0;
  const ind = (s) => /^ */.exec(s)[0].length;
  const blank = (s) => s.trim() === "" || s.trim().startsWith("#");
  const skip = () => { while (pos < raw.length && blank(raw[pos])) pos++; };
  const tabbed = (n) => { if (/^ *\t/.test(raw[n])) fail(n + 1, "a tab is used to indent; YAML indents with spaces only"); };
  const keyOf = (t) => {
    let key, at;
    if (t[0] === '"' || t[0] === "'") {
      const e = closeAt(t, 0);
      if (e < 0) return null;
      key = t.slice(1, e); at = e + 1;
      while (t[at] === " ") at++;
      if (t[at] !== ":" || !/^:(\s|$)/.test(t.slice(at))) return null;
    } else {
      if (/^[[{|>*%@`#]/.test(t)) return null;
      const m = /^(.*?)\s*:(\s|$)/.exec(t);
      if (!m || m[1] === "" || /\s#/.test(m[1])) return null;
      key = m[1]; at = m[0].length - m[2].length - 0;
      return { key, rest: t.slice(m[0].length).trim() };
    }
    return { key, rest: t.slice(at + 1).trim() };
  };

  function block(min, parent) {
    skip();
    if (pos >= raw.length) return { v: null, line: raw.length };
    tabbed(pos);
    const i = ind(raw[pos]), t = raw[pos].trim();
    if (i < min) return { v: null, line: pos + 1 };
    if (t === "-" || t.startsWith("- ")) return seq(i);
    if (keyOf(t)) return map(i);
    const n = pos + 1; pos++;
    return { v: value(t, parent, n), line: n };
  }

  function map(i0) {
    const m = new Map(), first = pos + 1;
    for (;;) {
      skip();
      if (pos >= raw.length) break;
      tabbed(pos);
      const i = ind(raw[pos]), t = raw[pos].trim(), n = pos + 1;
      if (i < i0) break;
      if (i > i0) fail(n, "this line is indented further than the keys above it, and follows no key that opens a block");
      if (t === "-" || t.startsWith("- ")) break;
      const k = keyOf(t);
      if (!k) fail(n, "expected a 'key: value' line here");
      if (m.has(k.key)) fail(n, `the key "${k.key}" appears twice in the same block`);
      pos++;
      m.set(k.key, { v: value(k.rest, i0, n, true), line: n });
    }
    return { v: m, line: first };
  }

  function seq(i0) {
    const a = [], first = pos + 1;
    for (;;) {
      skip();
      if (pos >= raw.length) break;
      tabbed(pos);
      const i = ind(raw[pos]), t = raw[pos].trim(), n = pos + 1;
      if (i < i0) break;
      if (i > i0) fail(n, "this line is indented further than the list items above it");
      if (!(t === "-" || t.startsWith("- "))) break;
      const after = t.slice(1), lead = after.length - after.trimStart().length, body = after.trim();
      if (body === "" || body.startsWith("#")) { pos++; skip(); const next = pos < raw.length && ind(raw[pos]) > i0 ? block(ind(raw[pos]), i0) : { v: null, line: n }; a.push({ v: next.v, line: n }); continue; }
      raw[pos] = " ".repeat(i + 1 + lead) + body;
      const node = block(i + 1, i0);
      a.push({ v: node.v, line: n });
    }
    return { v: a, line: first };
  }

  /** The value written after a key (or a list dash) on line n; the lines it spreads over are taken. */
  function value(rest, parent, n, afterKey) {
    let name = null, m;
    while ((m = /^(&\S+|!\S*)\s*/.exec(rest))) { if (m[1][0] === "&") name = m[1].slice(1); rest = rest.slice(m[0].length); }
    const keep = (v) => { if (name) anchors[name] = v; return v; };
    if (rest === "" || rest.startsWith("#")) {
      skip();
      if (pos >= raw.length) return keep(null);
      tabbed(pos);
      const i = ind(raw[pos]), t = raw[pos].trim();
      if (i > parent) return keep(block(i, parent).v);
      if (afterKey && i === parent && (t === "-" || t.startsWith("- "))) return keep(seq(i).v);
      return keep(null);
    }
    if (rest[0] === "*") {
      const a = rest.slice(1).split(/\s/)[0];
      if (!(a in anchors)) fail(n, `the alias *${a} has no &${a} anchor before it`);
      return anchors[a];
    }
    if (rest[0] === "|" || rest[0] === ">") {
      if (!/^[|>][+-]?[0-9]?[+-]?\s*(#.*)?$/.test(rest)) fail(n, "the line that opens a block of text has something after | or > that YAML does not accept");
      const lines = [];
      let bi = -1;
      while (pos < raw.length) {
        const s = raw[pos];
        if (s.trim() === "") { lines.push(""); pos++; continue; }
        const i = ind(s);
        if (bi < 0) { if (i <= parent) break; bi = i; }
        if (i < bi) break;
        lines.push(s.slice(bi)); pos++;
      }
      return keep(lines.join("\n"));
    }
    if (rest[0] === "[" || rest[0] === "{") {
      let s = rest;
      while (!balanced(s) && pos < raw.length) s += "\n" + raw[pos++];
      return keep(flow(s, n));
    }
    if (rest[0] === '"' || rest[0] === "'") {
      let s = rest, e = closeAt(s, 0);
      while (e < 0 && pos < raw.length) { s += "\n" + raw[pos++]; e = closeAt(s, 0); }
      if (e < 0) fail(n, "a quoted value is never closed");
      const tail = s.slice(e + 1).trim();
      if (tail !== "" && !tail.startsWith("#")) fail(n, "there is text after the closing quote of this value");
      return keep(s.slice(1, e));
    }
    // A plain value: it ends at a space and #, and may go on over the lines indented further than its key.
    const cut = rest.search(/\s#/);
    let text = cut < 0 ? rest : rest.slice(0, cut);
    if (cut >= 0) {
      const q = (text.match(/"/g) || []).length % 2 || (text.match(/'/g) || []).length % 2;
      const o = (text.match(/\$\{\{/g) || []).length > (text.match(/\}\}/g) || []).length;
      if (q || o) fail(n, "a plain value is cut short by a space and #, which starts a comment, and leaves a quote or ${{ }} open; put the value in quotes");
    }
    if (/:(\s|$)/.test(text)) fail(n, COLON);
    for (;;) {
      let j = pos;
      while (j < raw.length && raw[j].trim() === "") j++;
      if (j >= raw.length || ind(raw[j]) <= parent || blank(raw[j])) break;
      tabbed(j);
      const more = raw[j].trim().replace(/\s#.*$/, "");
      if (/:(\s|$)/.test(more)) fail(j + 1, COLON);
      text += " " + more; pos = j + 1;
    }
    return keep(text);
  }

  skip();
  if (raw[pos] && raw[pos].trim() === "---") pos++;
  const root = block(0, -1);
  skip();
  if (pos < raw.length) fail(pos + 1, "this line is indented less than the lines above it and belongs to no block");
  return root;
}

const WORKFLOW = ["name", "run-name", "on", "permissions", "env", "defaults", "concurrency", "jobs"];
const JOB = ["name", "permissions", "needs", "if", "runs-on", "snapshot", "environment", "concurrency", "outputs", "env", "defaults", "steps", "timeout-minutes", "strategy", "continue-on-error", "container", "services", "uses", "with", "secrets"];
const STEP = ["id", "if", "name", "uses", "run", "working-directory", "shell", "with", "env", "continue-on-error", "timeout-minutes"];

// GitHub reads any value holding ${{ }} as one expression, and refuses the whole file when it passes 21000
// characters. It counts the value as it rewrites it, format('text {0}', expr), where each quote and brace in
// the text is doubled, so a long script is refused before it looks 21000 long.
export const LONGEST = 21000;
export function expressionLength(s) {
  const parts = s.split(/\$\{\{([\s\S]*?)\}\}/), twice = (t) => t.replace(/['{}]/g, "$&$&");
  const text = parts.map((p, i) => (i % 2 ? `{${(i - 1) / 2}}` : twice(p))).join("");
  return `format('${text}'${parts.filter((_, i) => i % 2).map((e) => `, ${e.trim()}`).join("")})`.length;
}

/** Every value too long to be an expression, anywhere in the file, as { line, msg }. */
function tooLong(node, line, out, key) {
  if (node && typeof node === "object" && "v" in node && "line" in node) return tooLong(node.v, node.line, out, key);
  if (node instanceof Map) for (const [k, n] of node) tooLong(n, line, out, k);
  else if (Array.isArray(node)) for (const n of node) tooLong(n, line, out, key);
  else if (typeof node === "string" && node.includes("${{")) {
    const length = expressionLength(node);
    if (length > LONGEST) out.push({ line, msg: `"${key}:" holds \${{ }}, so GitHub reads all of it as one expression, and it is ${length} characters where ${LONGEST} is the most; move the script into a file under scripts/ci/ that the step runs` });
  }
  return out;
}

/** A node's value; a flow list or map ([ ], { }) holds its values bare. */
const raw = (n) => (n && typeof n === "object" && "line" in n ? n.v : n);

/** Every text under a node. */
function texts(v, out = []) {
  if (typeof v === "string") out.push(v);
  else if (v instanceof Map) for (const [k, n] of v) { if (k === "if" && typeof raw(n) === "string") out.push(`\${{ ${raw(n)} }}`); texts(raw(n), out); }
  else if (Array.isArray(v)) for (const n of v) texts(raw(n), out);
  return out;
}
const names = (text, re) => [...new Set([...text.matchAll(re)].map((m) => m[1]))];
const SCRIPT = /(?:^|[\s;&|(])(?:sh|bash|node|\.)[ \t]+(?:\.\/)?((?:scripts|status)\/[\w./-]*\w)/gm;
// Calls that need a grant beyond reading the code: [what the step runs, scope, level].
const GRANTS = [
  [/failure-report\.sh"? cancel/, "actions", "write"],
  [/signoff-line\.sh/, "statuses", "write"],
  [/report-(?:red|green)\.sh(?![^\n]*\|\| true)/, "issues", "write"],
];

/** Whether a permissions node grants scope:level; null when nothing is declared, which cannot be judged. */
function grants(node, scope, level) {
  if (!node) return null;
  const v = node.v instanceof Map ? raw(node.v.get(scope)) : node.v;
  return v === "write" || v === "write-all" || (level === "read" && (v === "read" || v === "read-all"));
}

/** Whether a step's own condition is a hashFiles('file') test of a file that is absent, so the step never runs here. */
function switchedOff(cond, exists) {
  if (typeof cond !== "string" || !exists) return false;
  const c = cond.trim().replace(/^\$\{\{\s*|\s*\}\}$/g, "");
  if (/\|\||!(?!=)/.test(c)) return false;
  return c.split("&&").some((part) => {
    const m = /^\s*hashFiles\(\s*'([^'*]+)'\s*\)\s*(?:!=\s*'')?\s*$/.exec(part);
    return !!m && !exists(m[1]);
  });
}

/** What a job's runs would fail on: a list of { line, msg }. `exists(path)`, when given, says a script is in the tree. */
function wouldFail(top, name, job, exists) {
  const out = [], j = job.v, bad = (line, msg) => out.push({ line, msg });
  const steps = Array.isArray(j.get("steps")?.v) ? j.get("steps").v.filter((s) => s.v instanceof Map) : [];
  const need = j.get("needs")?.v;
  const needs = new Set(Array.isArray(need) ? need.map(raw) : [need]);
  const ids = new Set(steps.map((s) => s.v.get("id")?.v));
  const read = texts(j).join("\n").match(/\$\{\{[\s\S]*?\}\}/g)?.join("\n") ?? "";
  for (const x of names(read, /(?<![\w.])needs\.([A-Za-z_][\w-]*)/g)) if (!needs.has(x)) bad(job.line, `the job "${name}" reads needs.${x}, but does not list "${x}" under "needs:"`);
  for (const x of names(read, /(?<![\w.])steps\.([A-Za-z_][\w-]*)\./g)) if (!ids.has(x)) bad(job.line, `the job "${name}" reads steps.${x}, but no step of it has "id: ${x}"`);
  let checkedOut = false, elsewhere = !!(j.get("defaults") || top.get("defaults")?.v?.get?.("run")?.v?.get?.("working-directory"));
  for (const s of steps) {
    const uses = s.v.get("uses")?.v, run = s.v.get("run")?.v;
    if (typeof uses === "string" && uses.startsWith("actions/checkout")) {
      checkedOut = true;
      const w = s.v.get("with")?.v;
      if (w instanceof Map && ["path", "repository", "ref"].some((k) => w.has(k))) elsewhere = true;
    }
    if (typeof run !== "string") continue;
    if (switchedOff(s.v.get("if")?.v, exists)) continue;
    const code = run.split("\n").filter((l) => !/^\s*(#|echo\s)/.test(l)).join("\n");
    if (/\bgit\s+(clone|init|fetch)\b/.test(code)) checkedOut = true;
    const moved = s.v.has("working-directory") || /(^|[;&|]\s*)(cd|pushd)\s/m.test(code);
    for (const f of moved ? [] : names(code, SCRIPT)) {
      if (code.includes(`-f ${f}`) || code.includes(`-f "${f}"`)) continue;
      if (!checkedOut) bad(s.line, `the job "${name}" runs ${f} with no actions/checkout step before it`);
      else if (!elsewhere && exists && !exists(f)) bad(s.line, `the job "${name}" runs ${f}, which is not in this repository`);
    }
    const env = [s.v.get("env"), j.get("env"), top.get("env")].map((e) => e?.v?.get?.("GH_TOKEN")?.v).find(Boolean);
    if (env && /secrets\.|steps\./.test(env)) continue;
    for (const [re, scope, level] of GRANTS) {
      if (re.test(code) && grants(j.get("permissions") ?? top.get("permissions"), scope, level) === false) bad(s.line, `the job "${name}" needs "${scope}: ${level}" under "permissions:" for this step`);
    }
  }
  return out;
}

/** What GitHub refuses in a workflow that is valid YAML, and what its runs would fail on: a list of { line, msg }. */
export function problems(root, exists) {
  const out = tooLong(root, root.line, []), bad = (line, msg) => out.push({ line, msg });
  if (!(root.v instanceof Map)) return [{ line: root.line, msg: "a workflow is a set of 'key: value' lines at the top, and this is not" }];
  const top = root.v, keys = (m, ok, what) => { for (const [k, n] of m) if (!ok.includes(k)) bad(n.line, `"${k}:" is not a key a ${what} can have here; is it indented wrongly?`); };
  keys(top, WORKFLOW, "workflow");
  const on = top.get("on");
  if (!on || on.v === null || on.v === "") bad(root.line, 'the workflow has no "on:" saying what starts it');
  else if (on.v instanceof Map) for (const [k, n] of on.v) if (["runs-on", "steps", "needs", "jobs"].includes(k)) bad(n.line, `"on:" holds "${k}:", which belongs under a job`);
  const jobs = top.get("jobs");
  if (!jobs || !(jobs.v instanceof Map) || jobs.v.size === 0) { bad(jobs ? jobs.line : root.line, 'the workflow has no "jobs:" with a job in it'); return out; }
  for (const [name, job] of jobs.v) {
    if (!(job.v instanceof Map)) { bad(job.line, `"${name}:" under "jobs:" is not a job (a job is a set of 'key: value' lines); is it at the wrong depth?`); continue; }
    const j = job.v;
    keys(j, JOB, "job");
    out.push(...wouldFail(top, name, job, exists));
    if (!j.has("runs-on") && !j.has("uses")) bad(job.line, `the job "${name}" has neither "runs-on:" nor "uses:"`);
    const need = j.get("needs");
    if (need) for (const x of Array.isArray(need.v) ? need.v.map((e) => e.v) : [need.v]) if (typeof x === "string" && !jobs.v.has(x)) bad(need.line, `"needs:" in the job "${name}" names "${x}", which is no job`);
    const steps = j.get("steps");
    if (!steps) continue;
    if (!Array.isArray(steps.v)) { bad(steps.line, `"steps:" in the job "${name}" is not a list`); continue; }
    steps.v.forEach((s, i) => {
      if (!(s.v instanceof Map)) return bad(s.line, `step ${i + 1} of the job "${name}" is not a set of 'key: value' lines`);
      keys(s.v, STEP, "step");
      if (!s.v.has("run") && !s.v.has("uses")) bad(s.line, `step ${i + 1} of the job "${name}" has neither "run:" nor "uses:"`);
      if (s.v.has("run") && s.v.has("uses")) bad(s.line, `step ${i + 1} of the job "${name}" has both "run:" and "uses:"`);
    });
  }
  return out;
}

/** Every refusal in one file's text, as { line, msg }. */
export function check(text, exists) {
  if (text.trim() === "") return [{ line: 1, msg: "the file is empty" }];
  let root;
  try { root = parse(text); } catch (e) { if (e.line) return [{ line: e.line, msg: e.message }]; throw e; }
  return problems(root, exists);
}

if (process.argv[1] && import.meta.url.endsWith(process.argv[1].replace(/\\/g, "/").split("/").pop())) {
  const given = process.argv.slice(2);
  const list = (d) => (existsSync(d) ? readdirSync(d).filter((f) => /\.ya?ml$/.test(f)).map((f) => `${d}/${f}`) : []);
  const files = given.length ? given : [...list(".github/workflows"), ...list("plugin/templates/.github/workflows")];
  let bad = 0;
  for (const f of files) {
    if (!existsSync(f)) continue;
    // A workflow's scripts are looked for beside its .github folder: here, or in the plugin's templates.
    const root = /^(.*?)\.github\/workflows\//.exec(f.replace(/\\/g, "/"));
    for (const p of check(readFileSync(f, "utf8"), root && ((s) => existsSync(root[1] + s)))) { bad++; console.error(`${f}:${p.line}: ${p.msg}`); }
  }
  if (bad) { console.error(`${bad} problem(s): GitHub would refuse a workflow file like this and run nothing from it.`); process.exit(1); }
  console.log(`${files.length} workflow files read; each one is valid.`);
}
