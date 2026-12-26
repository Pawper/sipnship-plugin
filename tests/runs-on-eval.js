// Where a workflow job would run, worked out the way GitHub reads its runs-on and shell lines, for tests.
// Usage: node runs-on-eval.js WORKFLOW_FILE JOB runs-on|shell [EVENT] [NAME=VALUE ...]
// NAME=VALUE are repository variables (vars.NAME), inputs.NAME=VALUE the run's inputs; EVENT is github.event_name;
// github.head_ref is empty and github.run_id is 1. JOB "concurrency" reads the workflow's own concurrency block.
// It reads only the job's own line, takes `${{ ... }}` off it, and runs what is left with GitHub's four functions
// (startsWith, contains, fromJSON, format) and its `&&`, `||`, `!`, `==`, `!=`, which JavaScript reads the same way
// for these lines (an operand, not a truth value, comes back). A plain value is returned as written.
'use strict';
const fs = require('fs');
const [file, job, key, event = '', ...pairs] = process.argv.slice(2);
const vars = {};
const inputs = {};
for (const p of pairs) {
  const i = p.indexOf('='); if (i <= 0) continue;
  const n = p.slice(0, i);
  if (n.startsWith('inputs.')) inputs[n.slice(7)] = p.slice(i + 1); else vars[n] = p.slice(i + 1);
}
const lines = fs.readFileSync(file, 'utf8').replace(/\r/g, '').split('\n');
let at = lines.findIndex((l) => l === (job === 'concurrency' ? 'concurrency:' : `  ${job}:`));
if (at < 0) { console.error(`no job ${job}`); process.exit(2); }
let value = null;
for (let i = at + 1; i < lines.length && !/^  [A-Za-z0-9_-]+:\s*$/.test(lines[i]); i++) {
  const m = lines[i].match(new RegExp(`^\\s+${key}:\\s*(.*)$`));
  if (m) { value = m[1].replace(/\s+#.*$/, ''); break; }
}
if (value === null) { console.error(`no ${key} on ${job}`); process.exit(2); }
const m = value.match(/^\$\{\{\s*(.*?)\s*\}\}$/);
if (!m) { console.log(value.replace(/^'(.*)'$/, '$1')); process.exit(0); }
// string literals: '...' with '' for a quote, read into JSON strings first
let js = '';
for (let i = 0; i < m[1].length; i++) {
  const c = m[1][i];
  if (c === "'") {
    let s = ''; i++;
    for (; i < m[1].length; i++) { if (m[1][i] === "'") { if (m[1][i + 1] === "'") { s += "'"; i++; continue; } break; } s += m[1][i]; }
    js += JSON.stringify(s);
  } else js += c;
}
js = js.replace(/\bvars\.([A-Za-z0-9_]+)/g, (_, n) => `V(${JSON.stringify(n)})`).replace(/\bgithub\.event_name\b/g, 'EV').replace(/\bgithub\.head_ref\b/g, '""').replace(/\bgithub\.run_id\b/g, '"1"')
  .replace(/\bgithub\.event\.repository\.default_branch\b/g, '"main"');
const V = (n) => (n in vars ? vars[n] : '');
const startsWith = (a, b) => String(a).toLowerCase().startsWith(String(b).toLowerCase());
const contains = (a, b) => (Array.isArray(a) ? a.some((x) => String(x).toLowerCase() === String(b).toLowerCase()) : String(a).toLowerCase().includes(String(b).toLowerCase()));
const fromJSON = (s) => JSON.parse(s);
const format = (f, ...a) => f.replace(/\{(\d+)\}/g, (_, i) => String(a[Number(i)]));
const r = new Function('V', 'EV', 'startsWith', 'contains', 'fromJSON', 'format', 'inputs', `return (${js});`)(V, event, startsWith, contains, fromJSON, format, inputs);
console.log(Array.isArray(r) ? JSON.stringify(r) : String(r));
