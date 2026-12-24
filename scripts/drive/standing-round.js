// Reads one proposed round's comment on stdin and prints it back as the round
// file publish-round.sh reads (#5697). Exits 1 when there is no round to read.
'use strict';
let text = require('fs').readFileSync(0, 'utf8');
// With "tsv" the comment is as jq's @tsv wrote it, its backslashes doubled.
if (process.argv[2] === 'tsv') {
  const plain = { '\\': '\\', n: '\n', t: '\t', r: '\r' };
  text = text.replace(/\\([\\ntr])/g, (_, c) => plain[c]);
}
const found = text.match(/sipnship-proposal (\{.*?\}) -->/);
if (!found) process.exit(1);
const round = JSON.parse(found[1]);
const one = (s) => String(s).replace(/[\r\n|]+/g, ' ');
const field = (name, value) => (value ? ` | ${name}: ${one(value)}` : '');
const list = (a) => (a || []).join(', ') || 'none';
const nums = (a) => (a || []).join(' ');
const out = ['status: proposed'];
for (const u of round.units || []) {
  const listed = u.listed ? ' | listed: yes' : '';
  out.push(`unit: ${nums(u.issues)}${field('why', u.whyTogether)}${field('pr', u.pr)} | areas: ${list(u.areas)}${listed}`);
}
for (const h of round.held || []) {
  out.push(`hold: ${nums(h.issues)}${field('why', h.why)}${field('after', nums(h.waitsOn))}${field('pr', h.pr)} | areas: ${list(h.areas)}`);
}
for (const a of round.apart || []) {
  out.push(`apart: ${nums(a.issues)}${field('why', a.why)} | areas: ${list(a.areas)}`);
}
if (round.waits) out.push(`waits: ${one(round.waits)}`);
if (round.waitsAfter) out.push(`waits-after: ${nums(round.waitsAfter)}`);
if (round.sized) out.push(`sized: ${one(round.sized)}`);
if (round.stall) out.push(`stall: ${one(round.stall)}`);
if (round.looked) out.push(`looked: ${round.looked}`);
process.stdout.write(out.join('\n') + '\n');
