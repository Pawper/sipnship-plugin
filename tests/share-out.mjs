#!/usr/bin/env node
// Shares the suite's blocks out over the test jobs by measured seconds, so no
// job runs much longer than the rest. Node, no dependencies. It never fails a
// check on time: it only prints (or writes) a share-out.
//
//   node tests/share-out.mjs read LOG...
//       Reads the "time  NAME: Ns (limit Ls)" lines the blocks print at their
//       ends (a job's log from a real run; a timestamp in front is fine) and
//       prints "SECONDS NAME", one line each, the block's longest time when
//       it appears twice. Redirect it to tests/block-seconds.txt.
//   node tests/share-out.mjs share [--seconds FILE] [--parts FILE] [--classes FILE] [--together FILE] [--pin JOB,...] [--write]
//       Prints each job's blocks and seconds, and the "!length" line for
//       scripts/ci/classes.txt. With --write it rewrites the parts file,
//       keeping its comment lines. The jobs are the "!parts" commands of the
//       classes file that run "tests/run.sh --part NAME". A pinned job
//       (shell-7 by default) keeps its blocks. A block without a measured
//       time counts as the median. tests/together.txt names blocks that lean
//       on a neighbour: a line "BLOCK | NEXT" keeps NEXT in the job BLOCK is in.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const TIME = /time {2}(.*): (\d+)s \(limit \d+s\)\s*$/;

export function readTimes(texts) {
  const best = new Map();
  for (const text of texts) {
    for (const raw of text.replace(/\r/g, '').split('\n')) {
      const m = TIME.exec(raw);
      if (!m) continue;
      const s = Number(m[2]);
      if (!best.has(m[1]) || best.get(m[1]) < s) best.set(m[1], s);
    }
  }
  return best;
}

export function readParts(text) {
  const header = [];
  const rows = [];
  for (const l of text.replace(/\r/g, '').split('\n')) {
    if (/^\s*(#|$)/.test(l)) { if (!rows.length && l) header.push(l); continue; }
    const i = l.indexOf(' ');
    rows.push({ part: l.slice(0, i), name: l.slice(i + 1) });
  }
  return { header, rows };
}

// jobs: [{ job, parts: [PART...] }] from the "!parts" lines of the classes file.
export function readJobs(text) {
  const jobs = [];
  for (const l of text.replace(/\r/g, '').split('\n')) {
    if (!/^!parts\s/.test(l) || !l.includes('tests/run.sh')) continue;
    const body = l.replace(/^!parts\s+\S+\s+/, '');
    for (const cmd of body.split(/;\s+/)) {
      const m = /^([^=\s]+)=(.*)$/.exec(cmd);
      if (!m) continue;
      const parts = [...m[2].matchAll(/--part ([^\s&;]+)/g)].map((x) => x[1]);
      if (parts.length) jobs.push({ job: m[1], parts });
    }
  }
  return jobs;
}

export function readTogether(text) {
  const next = new Map();
  for (const l of text.replace(/\r/g, '').split('\n')) {
    if (/^\s*(#|$)/.test(l)) continue;
    const [a, b] = l.split(' | ');
    if (a && b) next.set(a.trim(), b.trim());
  }
  return next;
}

// share: the blocks dealt to the jobs, longest first, each to the job with the
// least so far; a pinned job keeps what it has. Rows come out in the file's order.
export function share({ rows, seconds, jobs, pinned, together }) {
  const known = [...seconds.values()].sort((a, b) => a - b);
  const median = known.length ? known[Math.floor(known.length / 2)] : 1;
  const secs = (n) => (seconds.has(n) ? seconds.get(n) : median);
  const jobOfPart = new Map();
  for (const j of jobs) for (const p of j.parts) jobOfPart.set(p, j.job);
  const load = new Map(jobs.map((j) => [j.job, 0]));
  const placed = new Map();
  const follows = new Set(together.values());
  const put = (name, job) => { placed.set(name, job); load.set(job, load.get(job) + secs(name)); };
  for (const r of rows) if (pinned.has(jobOfPart.get(r.part))) put(r.name, jobOfPart.get(r.part));
  const free = rows.map((r) => r.name).filter((n) => !placed.has(n) && !follows.has(n));
  free.sort((a, b) => secs(b) - secs(a));
  for (const name of free) {
    let best = null;
    for (const j of jobs) if (!pinned.has(j.job) && (best === null || load.get(j.job) < load.get(best))) best = j.job;
    put(name, best);
    for (let n = together.get(name); n; n = together.get(n)) put(n, best);
  }
  const partsOf = new Map(jobs.map((j) => [j.job, j.parts]));
  const out = rows.map((r) => {
    const job = placed.get(r.name);
    const ps = partsOf.get(job);
    return { part: ps.includes(r.part) ? r.part : ps[0], name: r.name, job };
  });
  // A part of a job that ended with no block takes the shortest block of its job, so
  // the job's command (it runs each of its parts) still finds the part.
  for (const j of jobs) {
    for (const p of j.parts) {
      if (out.some((x) => x.part === p)) continue;
      const mine = out.filter((x) => x.job === j.job && out.filter((y) => y.part === x.part).length > 1);
      mine.sort((a, b) => secs(a.name) - secs(b.name));
      if (mine.length) mine[0].part = p;
    }
  }
  const movable = jobs.filter((j) => !pinned.has(j.job));
  const even = movable.reduce((a, j) => a + load.get(j.job), 0) / (movable.length || 1);
  return { rows: out, load, even };
}

function arg(args, flag, dflt) { const i = args.indexOf(flag); return i >= 0 ? args[i + 1] : dflt; }

function main(argv) {
  const [cmd, ...args] = argv;
  if (cmd === 'read') {
    const best = readTimes(args.map((f) => fs.readFileSync(f, 'utf8')));
    for (const [n, s] of [...best].sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0]))) console.log(`${s} ${n}`);
    return 0;
  }
  if (cmd !== 'share') { console.error('usage: share-out.mjs read LOG... | share [--write]'); return 2; }
  const seconds = new Map();
  for (const l of fs.readFileSync(arg(args, '--seconds', path.join(here, 'block-seconds.txt')), 'utf8').replace(/\r/g, '').split('\n')) {
    const m = /^(\d+) (.+)$/.exec(l);
    if (m) seconds.set(m[2], Number(m[1]));
  }
  const partsFile = arg(args, '--parts', path.join(here, 'parts.txt'));
  const classes = arg(args, '--classes', path.join(here, '..', '..', 'scripts', 'ci', 'classes.txt'));
  const togetherFile = arg(args, '--together', path.join(here, 'together.txt'));
  const { header, rows } = readParts(fs.readFileSync(partsFile, 'utf8'));
  const jobs = readJobs(fs.readFileSync(classes, 'utf8'));
  const together = fs.existsSync(togetherFile) ? readTogether(fs.readFileSync(togetherFile, 'utf8')) : new Map();
  const pinned = new Set(arg(args, '--pin', 'shell-7').split(','));
  const r = share({ rows, seconds, jobs, pinned, together });
  const lost = [...new Set(rows.map((x) => x.part))].filter((p) => !r.rows.some((x) => x.part === p));
  if (lost.length) { console.error(`the share-out leaves the part ${lost.join(', ')} with no block; pin its job or change the job in the classes file`); return 1; }
  const order = [...r.load].sort((a, b) => b[1] - a[1]);
  for (const [job, s] of order) console.log(`job ${job}: ${r.rows.filter((x) => x.job === job).length} blocks, ${s} s`);
  console.log(`even share of the movable jobs: ${Math.round(r.even)} s`);
  console.log(`!length ${order.map(([j, s]) => `${j}=${s}`).join(' ')}`);
  if (args.includes('--write')) {
    fs.writeFileSync(partsFile, header.join('\n') + '\n' + r.rows.map((x) => `${x.part} ${x.name}`).join('\n') + '\n');
    console.log(`wrote ${partsFile}`);
  }
  return 0;
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) process.exit(main(process.argv.slice(2)));
