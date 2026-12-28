// suite-watch.mjs: three reads the suite's block runner makes, in one Node program instead of awk and grep
// (#6430). Called by block_limit, missing_commands and console_crash_only in tests/parts-lib.sh, which say what
// each is for.
//   (a name or a path goes with "n:" or "p:" before it, so that Git Bash never rewrites one with a slash; the file
//   limit-file opens is the exception, given plain so that Git Bash turns it into a path Node can open)
//   node suite-watch.mjs limit NAME < block-limits.txt
//   node suite-watch.mjs limit-file NAME FILE   (the same, reading the file itself; a missing file gives 60)
//   node suite-watch.mjs missing SCRIPT ROOT < stderr
//   node suite-watch.mjs crash < tap-log
import { existsSync, readFileSync } from 'node:fs';
import { pathToFileURL } from 'node:url';

const linesOf = (text) => text.split('\n').map((line) => line.replace(/\r$/, ''));

// The seconds the block called name may take: a line of the limits is "SECONDS NAME"; a block not named gets 60.
export const blockLimit = (name, limits) => {
  for (const line of linesOf(limits)) {
    if (/^[ \t]*(#|$)/.test(line)) continue;
    const m = /^[ \t]*([0-9]+)[ \t]+(.*)$/.exec(line);
    if (m && m[2] === name) return m[1];
  }
  return '60';
};

// The name of each command the shell did not find, once each, from lines it wrote about script (the running suite)
// or a file under root. Both shells' wordings: "FILE: line 7: NAME: command not found" (bash) and
// "FILE: 7: NAME: not found" (dash).
export const missingCommands = (stderr, script, root) => {
  const seen = new Set();
  for (const raw of linesOf(stderr)) {
    const said = raw.replace(/: command not found$/, '').replace(/: not found$/, '');
    if (said === raw) continue;
    const m = /: (line )?[0-9]+: /.exec(said);
    if (!m) continue;
    const file = said.slice(0, m.index);
    const name = said.slice(m.index + m[0].length);
    if (file !== script && !file.startsWith(`${root}/`)) continue;
    if (!name.includes(': ')) seen.add(name);
  }
  return [...seen];
};

// Yes when a node test run's TAP log shows a test file that crashed and no assertion that failed.
export const crashOnly = (log) => !log.includes("code: 'ERR_ASSERTION'") && log.includes("code: 'ERR_TEST_FAILURE'");

// The lines of text on one line, a space between them, no space at the end.
export const joinLines = (text) => text.replace(/\r?\n$/, '').replace(/\r?\n/g, ' ').replace(/ $/, '');

// A row of text with each run of spaces and tabs as one space, none at either end.
export const squeezeSpaces = (text) => text.replace(/\r?\n$/, '').replace(/[ \t]+/g, ' ').replace(/^ /, '').replace(/ $/, '');

// How many processes started between two readings of the process number, not counting the reading itself; nothing for
// readings that are not whole numbers or do not rise.
export const blockStarts = (before, after) => {
  if (!/^[0-9]+$/.test(before) || !/^[0-9]+$/.test(after)) return '';
  return Number(after) > Number(before) ? String(Number(after) - Number(before) - 1) : '';
};

if (import.meta.url === pathToFileURL(process.argv[1]).href) {
  const [mode, a, b] = process.argv.slice(2).map((arg) => arg.replace(/^[np]:/, ''));
  if (mode === 'starts') {
    process.stdout.write(`${blockStarts(a ?? '', b ?? '')}\n`);
    process.exit(0);
  }
  if (mode === 'limit-file') {
    process.stdout.write(`${blockLimit(a, existsSync(b) ? readFileSync(b, 'utf8') : '')}\n`);
    process.exit(0);
  }
  const input = readFileSync(0, 'utf8');
  if (mode === 'limit') process.stdout.write(`${blockLimit(a, input)}\n`);
  else if (mode === 'crash') process.stdout.write(crashOnly(input) ? 'yes\n' : 'no\n');
  else if (mode === 'squeeze') process.stdout.write(`${squeezeSpaces(input)}\n`);
  else if (mode === 'join') process.stdout.write(`${joinLines(input)}\n`);
  else if (mode === 'missing') for (const name of missingCommands(input, a, b)) process.stdout.write(`${name}\n`);
  else {
    process.stderr.write('suite-watch.mjs: limit NAME | missing SCRIPT ROOT | crash\n');
    process.exit(2);
  }
}
