// suite-text.mjs: the suite read back as the one script it was before it was split one file a block. Called by
// suite_list_expand, suite_text, suite_text_at and suite_blocks in tests/parts-lib.sh, which say what each is for;
// they were awk programs, each started with a shell and one more process for every file it read (#6430).
//   node suite-text.mjs list RUN_SH       (the blocks.list line replaced by the list's own lines)
//   node suite-text.mjs text RUN_SH       (and each block file's line by that file)
//   node suite-text.mjs at n:REV TOP      (the same as it was at a commit of the repository at TOP)
//   node suite-text.mjs blocks < suite    (the name of every block, a line each)
// A file that is missing or empty is named on stderr and ends the run with 1, the rest still printed.
import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { dirname } from 'node:path';
import { pathToFileURL } from 'node:url';
import { sectionName } from './suite-script.mjs';

// The lines of a text, as a line reader gives them: a closing newline ends the last line, it does not start another.
const rows = (text) => {
  const lines = text.split('\n');
  if (lines.at(-1) === '') lines.pop();
  return lines;
};

const listLine = '. "$root/tests/blocks.list"';
const blockLine = /^\. "\$root\/tests\/(blocks\/[^"/]+\.sh)"$/;

const readHere = (file) => {
  try {
    return rows(readFileSync(file, 'utf8'));
  } catch {
    return [];
  }
};

// The lines with each one that replace(line) answers for swapped for the answer; null leaves a line as it is, and an
// empty answer drops the line.
const swap = (lines, replace) => lines.flatMap((line) => replace(line) ?? [line]);

// run.sh as it is, except the blocks.list line, replaced by the list's own lines.
export const listExpand = (runSh, read = readHere) => {
  const dir = dirname(runSh);
  const errors = [];
  const lines = swap(read(runSh), (line) => {
    if (line !== listLine) return null;
    const got = read(`${dir}/blocks.list`);
    if (!got.length) errors.push(`the suite lists no block file: ${dir}/blocks.list`);
    return got;
  });
  return { lines, errors };
};

// The whole suite as one script, each block line replaced by its file.
export const suiteText = (runSh, read = readHere) => {
  const dir = dirname(runSh);
  const first = listExpand(runSh, read);
  const errors = [...first.errors];
  const lines = swap(first.lines, (line) => {
    const m = blockLine.exec(line);
    if (!m) return null;
    const got = read(`${dir}/${m[1]}`);
    if (!got.length) errors.push(`the suite lists a block file that is missing or empty: ${dir}/${m[1]}`);
    return got;
  });
  return { lines, errors };
};

const gitShow = (top, rev, path) => {
  try {
    const text = execFileSync('git', ['-C', top, 'show', `${rev}:plugin/tests/${path}`], {
      encoding: 'utf8',
      stdio: ['ignore', 'pipe', 'ignore'],
      maxBuffer: 1 << 28,
    });
    return rows(text);
  } catch {
    return [];
  }
};

// The suite as it was at commit rev of the repository at top (the plugin folder is plugin/ there). A file git does
// not have is nothing, as it was.
export const suiteTextAt = (rev, top) => {
  const listed = swap(gitShow(top, rev, 'run.sh'), (line) => (line === listLine ? gitShow(top, rev, 'blocks.list') : null));
  return swap(listed, (line) => {
    const m = blockLine.exec(line);
    return m ? gitShow(top, rev, m[1]) : null;
  });
};

export const blockNames = (lines) => lines.map(sectionName).filter((name) => name !== null);

const emit = (lines) => process.stdout.write(lines.map((line) => `${line}\n`).join(''));

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const [what, a, b] = process.argv.slice(2);
  if (what === 'list' || what === 'text') {
    const got = (what === 'list' ? listExpand : suiteText)(a);
    emit(got.lines);
    for (const error of got.errors) process.stderr.write(`${error}\n`);
    process.exitCode = got.errors.length ? 1 : 0;
  } else if (what === 'at') {
    emit(suiteTextAt(a.replace(/^n:/, ''), b));
  } else if (what === 'blocks') {
    emit(blockNames(rows(readFileSync(0, 'utf8'))));
  } else {
    process.stderr.write('suite-text.mjs: list RUN_SH, text RUN_SH, at n:REV TOP, or blocks\n');
    process.exitCode = 2;
  }
}
