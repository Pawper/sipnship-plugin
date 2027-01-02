'use strict';
// What a finished database update leaves behind (spec 050, "Record"): the words on the change, and the manual's
// line marked as run with the date, on the change's own branch. Pure: the script that calls it does the writing.

const MARK = '<!-- sipnship-database -->';

const pad = (n) => String(n).padStart(2, '0');
// This computer's own day and time, never UTC.
const day = (now) => `${now.getFullYear()}-${pad(now.getMonth() + 1)}-${pad(now.getDate())}`;
const clock = (now) => `${now.getHours() % 12 || 12}:${pad(now.getMinutes())} ${now.getHours() < 12 ? 'AM' : 'PM'}`;

const WORDS = {
  table: (o) => `a new table, ${o.table}`,
  column: (o) => `a new column, ${o.name}, on ${o.table}`,
  index: (o) => `a quicker way to look things up in ${o.table}`,
  type: (o) => `a new kind of value, ${o.name}`,
  value: (o) => `a new choice, ${o.name}, for ${o.type}`,
};

const list = (items) => (items.length < 2 ? items.join('') : `${items.slice(0, -1).join(', ')} and ${items[items.length - 1]}`);

function comment(files, objects, now) {
  const added = objects.filter((o) => WORDS[o.kind]).map((o) => WORDS[o.kind](o));
  return [
    MARK,
    `Your database was updated at ${clock(now)}: it now has ${added.length ? list(added) : 'the change\'s additions'}. Nothing already stored was changed. This change can land.`,
    '',
    'What ran:',
    ...files.map((f) => `- \`${f.name}\` (fingerprint ${f.sha.slice(0, 12)}), on ${day(now)}`),
    '',
  ].join('\n');
}

const names = (line, file) => line.includes(file) || line.includes(file.replace(/\.sql$/, ''));
const DATED = /\d{4}-\d{2}-\d{2}/;

// Whether the manual already says every one of these ran: a line that names it and carries the date.
const recorded = (manual, fileNames) => fileNames.every((f) => manual.split(/\r?\n/).some((l) => names(l, f) && DATED.test(l.split(f.replace(/\.sql$/, '')).join('')) && !/not yet run/i.test(l)));

// The manual with each file's line saying the day it ran; a missing line is added to the migrations table.
function markRun(manual, fileNames, date) {
  const eol = manual.includes('\r\n') ? '\r\n' : '\n';
  const lines = manual.split(/\r?\n/);
  for (const file of fileNames) {
    const bare = file.replace(/\.sql$/, '');
    const at = lines.findIndex((l) => names(l, file));
    if (at >= 0) {
      const line = lines[at];
      if (/not yet run/i.test(line)) lines[at] = line.replace(/not yet run/i, `Done ${date}`);
      else if (line.includes('YYYY-MM-DD')) lines[at] = line.replace('YYYY-MM-DD', date);
      else if (!DATED.test(line.split(bare).join(''))) lines[at] = line.trimEnd().endsWith('|') ? line.replace(/\|\s*$/, `Done ${date} |`) : `${line.trimEnd()} Done ${date}`;
      continue;
    }
    let head = lines.findIndex((l) => /^##\s+Migrations/i.test(l));
    if (head < 0) {
      while (lines.length && lines[lines.length - 1] === '') lines.pop();
      lines.push('', '## Migrations run', '', '| Migration | Ran in production |', '|---|---|', '');
      head = lines.findIndex((l) => /^##\s+Migrations/i.test(l));
    }
    let end = head + 1;
    let last = -1;
    while (end < lines.length && !/^##\s/.test(lines[end])) { if (lines[end].startsWith('|')) last = end; end += 1; }
    if (last >= 0) lines.splice(last + 1, 0, `| \`${bare}\` | ${date} |`);
    else {
      while (lines[end - 1] === '') end -= 1;
      lines.splice(end, 0, `- \`${bare}\`: Done ${date}`);
    }
  }
  return lines.join(eol);
}

module.exports = { MARK, day, clock, comment, recorded, markRun };
