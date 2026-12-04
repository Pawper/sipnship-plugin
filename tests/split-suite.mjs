#!/usr/bin/env node
// Splits the suite's one file into one file a block, and carries a change
// made to the one file over to the split files. Node, no dependencies.
//
//   node tests/split-suite.mjs [--root DIR]
//       Reads DIR/tests/run.sh (DIR is the plugin folder, the default) and
//       writes each block, from its section line up to the next block, to
//       DIR/tests/blocks/<name>.sh, and run.sh again as the prelude, one line
//       . "$root/tests/blocks/<name>.sh" a block in the same order, and the
//       summary. Comment lines right above a section line go with that block.
//       The files, read back in order, are the old file byte for byte (it is
//       checked before anything is written). It refuses a run.sh already split.
//
//   node tests/split-suite.mjs --carry [REF] [--onto UPSTREAM]
//       For a branch made before the split that changed the one file: puts
//       its changes into the split files. REF (HEAD by default) holds the
//       branch's one file, UPSTREAM (MERGE_HEAD while a merge is under way,
//       else origin/main) the split; their merge base is what the branch
//       started from. Each block the branch changed is merged into its file
//       (git merge-file, three ways), a block the branch added gets a file and
//       its line in run.sh after the block before it, and a change to the
//       prelude or the summary is merged into run.sh. Exits 1 when a merge
//       left conflict markers, naming the files.
//
// A block's name is its section line, so a file keeps its name when the block
// is renamed: the runner's list and each file's section line are the map.
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { execFileSync, spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

export const BLOCK_LINE = /^\. "\$root\/tests\/blocks\/([^"/]+\.sh)"$/;
const SECTION = /^section '(.*)'$/;
const END = /^# --- end of blocks/;
const COMMENT = /^#(?!!)/;

export function toLines(text) {
  const l = text.split('\n');
  if (l[l.length - 1] === '') l.pop();
  return l;
}
const joinLines = (l) => (l.length ? l.join('\n') + '\n' : '');

export function blockName(line) {
  const m = SECTION.exec(line);
  return m ? m[1].split(`'"'"'`).join("'") : null;
}

export function isSplit(text) {
  return toLines(text).some((l) => BLOCK_LINE.test(l));
}

// parse TEXT: the one file as { prelude, blocks: [{ name, lines }], summary }.
export function parse(text) {
  if (isSplit(text)) throw new Error('run.sh is already split: it sources its blocks from tests/blocks/.');
  const L = toLines(text);
  const end = L.findIndex((l) => END.test(l));
  if (end < 0) throw new Error('run.sh has no line "# --- end of blocks"; nothing is split.');
  const sec = [];
  for (let i = 0; i < end; i++) if (SECTION.test(L[i])) sec.push(i);
  if (!sec.length) throw new Error("run.sh has no line section 'NAME'; nothing is split.");
  const starts = sec.map((s, k) => {
    const floor = k ? sec[k - 1] + 1 : 0;
    let st = s;
    while (st > floor && COMMENT.test(L[st - 1])) st--;
    return st;
  });
  const blocks = sec.map((s, k) => ({
    name: blockName(L[s]),
    lines: L.slice(starts[k], k + 1 < sec.length ? starts[k + 1] : end),
  }));
  return { prelude: L.slice(0, starts[0]), blocks, summary: L.slice(end) };
}

export function slug(name) {
  let s = name.toLowerCase().replace(/'/g, '').replace(/[^a-z0-9]+/g, '-').replace(/^-+|-+$/g, '');
  if (s.length > 60) {
    const cut = s.slice(0, 61).lastIndexOf('-');
    s = cut > 20 ? s.slice(0, cut) : s.slice(0, 60);
  }
  return s.replace(/-+$/, '') || 'block';
}

export function fileFor(name, used) {
  const base = slug(name);
  let f = `${base}.sh`;
  for (let n = 2; used.has(f); n++) f = `${base}-${n}.sh`;
  used.add(f);
  return f;
}

const sourceLine = (file) => `. "$root/tests/blocks/${file}"`;

// split TEXT: { runner, files: [[file, text]] }, proved to read back as TEXT.
export function split(text) {
  const p = parse(text);
  const used = new Set();
  const files = p.blocks.map((b) => [fileFor(b.name, used), joinLines(b.lines)]);
  const runner = joinLines([...p.prelude, ...files.map(([f]) => sourceLine(f)), ...p.summary]);
  const back = joinLines(p.prelude) + files.map(([, t]) => t).join('') + joinLines(p.summary);
  if (back !== text) throw new Error('the split does not read back as run.sh; nothing was written.');
  return { runner, files };
}

function writeSplit(root) {
  const runSh = path.join(root, 'tests', 'run.sh');
  const { runner, files } = split(fs.readFileSync(runSh, 'utf8'));
  const dir = path.join(root, 'tests', 'blocks');
  fs.mkdirSync(dir, { recursive: true });
  for (const [f, t] of files) fs.writeFileSync(path.join(dir, f), t);
  fs.writeFileSync(runSh, runner);
  console.log(`Split tests/run.sh into ${files.length} blocks under tests/blocks/; run.sh now runs them in order.`);
}

// --- carry: a branch's change to the one file, put into the split files.
const git = (top, ...a) => execFileSync('git', ['-C', top, ...a], { encoding: 'utf8', maxBuffer: 1 << 28 });
const tryGit = (top, ...a) => { try { return git(top, ...a).trim(); } catch { return ''; } };

function merge3(current, base, theirs) {
  const d = fs.mkdtempSync(path.join(os.tmpdir(), 'carry-'));
  const [c, b, t] = ['main', 'base', 'yours'].map((n, i) => {
    const f = path.join(d, n);
    fs.writeFileSync(f, [current, base, theirs][i]);
    return f;
  });
  const r = spawnSync('git', ['merge-file', '-p', '-L', 'main', '-L', 'base', '-L', 'your branch', c, b, t], { encoding: 'utf8' });
  fs.rmSync(d, { recursive: true, force: true });
  if (r.status < 0 || r.status === null || r.error) throw new Error(`git merge-file failed: ${r.stderr || r.error}`);
  return { text: r.stdout, conflicts: r.status };
}

function carry(root, ref, onto) {
  const top = git(root, 'rev-parse', '--show-toplevel').trim();
  const rel = path.relative(top, path.join(root, 'tests', 'run.sh')).split(path.sep).join('/');
  const relDir = rel.replace(/run\.sh$/, '');
  const merging = tryGit(top, 'rev-parse', '-q', '--verify', 'MERGE_HEAD');
  const up = onto || (merging ? 'MERGE_HEAD' : 'origin/main');
  const base = tryGit(top, 'merge-base', ref, up);
  if (!base) throw new Error(`${ref} and ${up} have no common commit.`);
  const theirsText = git(top, 'show', `${ref}:${rel}`);
  const baseText = git(top, 'show', `${base}:${rel}`);
  if (isSplit(theirsText)) { console.log(`${ref} already has the split suite; nothing to carry.`); return 0; }
  if (isSplit(baseText)) throw new Error(`the branch started from a split suite (${base.slice(0, 8)}); nothing to carry.`);
  const runSh = path.join(root, 'tests', 'run.sh');
  let runnerText = fs.existsSync(runSh) ? fs.readFileSync(runSh, 'utf8') : '';
  if (!isSplit(runnerText) || /^(<{7}|>{7}) /m.test(runnerText)) runnerText = git(top, 'show', `${up}:${rel}`);
  if (!isSplit(runnerText)) throw new Error(`${up} does not have the split suite; merge it first.`);

  const B = parse(baseText), T = parse(theirsText);
  let R = toLines(runnerText);
  const dir = path.join(root, 'tests', 'blocks');
  const fileOf = new Map(), used = new Set();
  for (const l of R) {
    const m = BLOCK_LINE.exec(l);
    if (!m) continue;
    used.add(m[1]);
    const f = path.join(dir, m[1]);
    const txt = fs.existsSync(f) ? fs.readFileSync(f, 'utf8') : git(top, 'show', `${up}:${relDir}blocks/${m[1]}`);
    const sec = toLines(txt).find((x) => SECTION.test(x));
    if (sec) fileOf.set(blockName(sec), { file: m[1], text: txt });
  }
  const baseBy = new Map(B.blocks.map((b) => [b.name, joinLines(b.lines)]));
  const theirsBy = new Set(T.blocks.map((b) => b.name));
  const report = [], conflicted = [];
  const put = (file, text, conflicts) => {
    fs.writeFileSync(path.join(dir, file), text);
    if (conflicts) conflicted.push(`${relDir}blocks/${file}`);
  };
  T.blocks.forEach((b, k) => {
    const mine = joinLines(b.lines);
    const was = baseBy.get(b.name);
    if (was === mine) return;
    const have = fileOf.get(b.name);
    if (have) {
      const m = merge3(have.text, was ?? '', mine);
      put(have.file, m.text, m.conflicts);
      report.push(`${was === undefined ? 'added (main has it too), merged' : 'changed, merged'}: ${relDir}blocks/${have.file}`);
      return;
    }
    if (was !== undefined) {
      report.push(`NOT CARRIED: main has no block "${b.name}" any more (renamed or removed there); move your change by hand`);
      return;
    }
    const file = fileFor(b.name, used);
    put(file, mine, 0);
    let at = -1;
    for (let j = k - 1; j >= 0 && at < 0; j--) {
      const prev = fileOf.get(T.blocks[j].name);
      if (prev) at = R.indexOf(sourceLine(prev.file)) + 1;
    }
    if (at <= 0) at = R.findIndex((l) => BLOCK_LINE.test(l));
    R.splice(at, 0, sourceLine(file));
    fileOf.set(b.name, { file, text: mine });
    report.push(`added: ${relDir}blocks/${file}`);
  });
  for (const b of B.blocks) {
    if (!theirsBy.has(b.name)) report.push(`NOT CARRIED: your branch has no block "${b.name}" (renamed or removed); main's file is kept as it is, so move that by hand`);
  }
  const first = R.findIndex((l) => BLOCK_LINE.test(l));
  const end = R.findIndex((l) => END.test(l));
  let prelude = joinLines(R.slice(0, first)), summary = joinLines(R.slice(end));
  const middle = R.slice(first, end);
  let runnerConflicts = 0;
  if (joinLines(B.prelude) !== joinLines(T.prelude)) {
    const m = merge3(prelude, joinLines(B.prelude), joinLines(T.prelude));
    prelude = m.text; runnerConflicts += m.conflicts; report.push('changed, merged: the prelude of run.sh');
  }
  if (joinLines(B.summary) !== joinLines(T.summary)) {
    const m = merge3(summary, joinLines(B.summary), joinLines(T.summary));
    summary = m.text; runnerConflicts += m.conflicts; report.push('changed, merged: the summary of run.sh');
  }
  fs.writeFileSync(runSh, prelude + joinLines(middle) + summary);
  if (runnerConflicts) conflicted.push(rel);
  console.log(report.length ? report.join('\n') : 'Your branch changed no block; run.sh is main\'s.');
  if (conflicted.length) {
    console.log(`\nConflicts to settle by hand (markers left in place):\n${conflicted.join('\n')}`);
    return 1;
  }
  console.log(`\nDone. Check with: sh ${relDir}run.sh --block NAME, then git add ${relDir} and commit.`);
  return 0;
}

function main(argv) {
  let root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
  let mode = 'split', ref = 'HEAD', onto = '';
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--root') root = path.resolve(argv[++i]);
    else if (a === '--onto') onto = argv[++i];
    else if (a === '--carry') { mode = 'carry'; if (argv[i + 1] && !argv[i + 1].startsWith('--')) ref = argv[++i]; }
    else { console.error(`unknown option: ${a}`); return 2; }
  }
  try {
    if (mode === 'carry') return carry(root, ref, onto);
    writeSplit(root);
    return 0;
  } catch (e) {
    console.error(`split-suite: ${e.message}`);
    return 2;
  }
}

// Run when called as a script; imported, it only lends its parser.
const self = fileURLToPath(import.meta.url).toLowerCase();
if (process.argv[1] && path.resolve(process.argv[1]).toLowerCase() === self) process.exitCode = main(process.argv.slice(2));
