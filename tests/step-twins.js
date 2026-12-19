// For tests: a job's steps that come in a pair, one for Windows and one for the other systems (#4871).
// Usage: node step-twins.js WORKFLOW_FILE JOB
// Prints one line per pair: NAME<TAB>verdict. A pair is good when the step for Windows has no line of its own beyond the
// `if: runner.os == 'Windows'` that picks it, the other has `if: runner.os != 'Windows'`, `continue-on-error: true` and a plain
// bash shell, and everything else in the two is the same text. A job with a step that has only one of the two is "alone".
'use strict';
const fs = require('fs');
const [file, job] = process.argv.slice(2);
const lines = fs.readFileSync(file, 'utf8').replace(/\r/g, '').split('\n');
const at = lines.findIndex((l) => l === `  ${job}:`);
if (at < 0) { console.error(`no job ${job}`); process.exit(2); }
let end = lines.length;
for (let i = at + 1; i < lines.length; i++) if (/^  [A-Za-z0-9_-]+:\s*$/.test(lines[i])) { end = i; break; }
const steps = []; let cur = null;
for (let i = at + 1; i < end; i++) {
  const l = lines[i];
  if (/^      - /.test(l)) { cur = { name: (l.match(/^      - name: (.*)$/) || [])[1] || l, body: [l] }; steps.push(cur); }
  else if (cur && (/^        /.test(l) || l === '')) cur.body.push(l);
  else if (/^      #/.test(l)) cur = null;
}
const named = {};
for (const s of steps) {
  const text = s.body.join('\n');
  const kind = text.includes("if: runner.os == 'Windows'") ? 'win' : text.includes("if: runner.os != 'Windows'") ? 'other' : null;
  if (kind) (named[s.name] = named[s.name] || {})[kind] = s.body;
}
const names = Object.keys(named);
if (!names.length) { console.log('none\tno pair'); process.exit(0); }
for (const n of names) {
  const { win, other } = named[n];
  if (!win || !other) { console.log(`${n}\talone`); continue; }
  const strip = (b) => b.filter((l) => !/^        (if: runner\.os|continue-on-error: true|shell: )/.test(l));
  const same = strip(win).join('\n').trimEnd() === strip(other).join('\n').trimEnd();
  const winExtra = win.filter((l) => /^        (continue-on-error|shell: bash )/.test(l)).length;
  const oShell = other.filter((l) => l === '        shell: bash --noprofile --norc -eo pipefail {0}').length;
  const oCoe = other.filter((l) => l === '        continue-on-error: true').length;
  console.log(`${n}\t${same && !winExtra && oShell === 1 && oCoe === 1 ? 'pair' : 'differs'}`);
}
