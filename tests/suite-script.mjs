// suite-script.mjs: the script for one part, or one block, of the suite read as one script from stdin. Called by
// part_script and block_script in tests/parts-lib.sh (whose comments say what each keeps); tests/parts-touching.mjs
// reads a part's script through the same function, so the two can never choose differently (#6260).
//   node suite-script.mjs part PARTS_FILE PART < suite
//   node suite-script.mjs block n:NAME < suite
// It is also the one reader of the parts file, for parts_data, part_names, part_blocks and part_of there (#6430):
//   node suite-script.mjs data|names PARTS_FILE, of-part PARTS_FILE PART, part-of PARTS_FILE n:NAME
import { readFileSync } from 'node:fs';
import { pathToFileURL } from 'node:url';

export const linesOf = (text) => text.split('\n').map((line) => line.replace(/\r$/, ''));

export const sectionName = (line) =>
  line.startsWith("section '") ? line.slice("section '".length).replace(/'$/, '').replaceAll(`'"'"'`, "'") : null;
// A line made only of sources under scripts, hooks or templates: kept whatever block it stands in, so that a block
// run without the one before it still has what that one loaded.
const libraryLine = /^(\. "\$root\/(scripts|hooks|templates)\/[^"]*"(; )?)+$/;

// The parts file's lines, comments and blank lines dropped.
export const partsLines = (file) => linesOf(readFileSync(file, 'utf8')).filter((line) => !/^[ \t]*(#|$)/.test(line));

// A line of the parts file is "PART NAME".
export const partsOf = (file) =>
  partsLines(file)
    .map((line) => ({ part: line.split(' ', 1)[0], name: line.replace(/^[^ ]+ /, '') }));

// The lines before the first block, the chosen blocks, and the summary.
const keepBlocks = (suite, chosen) => {
  let keep = true;
  return suite.filter((line) => {
    if (line.startsWith('# --- end of blocks')) keep = true;
    const name = sectionName(line);
    if (name !== null) keep = chosen(name);
    return keep || libraryLine.test(line);
  });
};

// The script of one part. With SUITE_BLOCKS set (the names a change runs, one a line) only those of its blocks; with
// SUITE_DEALT_PART set too, that one part runs every chosen block dealt to its job, from whatever part, and the
// others run none.
export const partChooses = (partOf, part, env) => {
  const only = 'SUITE_BLOCKS' in env;
  const wanted = new Set((env.SUITE_BLOCKS ?? '').split('\n'));
  const dealt = only ? (env.SUITE_DEALT_PART ?? '') : '';
  return (name) =>
    dealt
      ? partOf.has(name) && part === dealt && wanted.has(name)
      : partOf.get(name) === part && (!only || wanted.has(name));
};

export const partScript = (suite, partOf, part, env) => keepBlocks(suite, partChooses(partOf, part, env));

export const blockScript = (suite, want) => keepBlocks(suite, (name) => name === want);

// The script of one block's shell in a part: the prelude, what the blocks before it load, the block, the summary. A
// library is loaded once, at its last place, so what is defined stays the same; one only a later block names is left
// out, as it would be loaded after the block had ended. With no name (the shell that closes a part), no block and no
// block's library. Loading every library line of every block cost a block's shell most of a second on Windows (#6838).
export const sharedBlockScript = (suite, want) => {
  const prelude = [];
  const earlier = [];
  const mine = [];
  const summary = [];
  let at = prelude;
  let passed = false;
  for (const line of suite) {
    const name = sectionName(line);
    if (line.startsWith('# --- end of blocks')) at = summary;
    else if (name !== null) {
      at = name === want ? mine : null;
      passed ||= name === want;
    }
    if (at) at.push(line);
    else if (want !== null && !passed && libraryLine.test(line)) earlier.push(...line.split(/(?<="); /).filter(Boolean));
  }
  const once = [...new Set(earlier.reverse())].reverse();
  return [...prelude, ...once, ...mine, ...summary];
};

// The parts, each once, in the file's order.
export const partNames = (data) => [...new Set(data.map((d) => d.part))];
// The names of one part's blocks, and the part of one block (the first line that names it).
export const blocksOfPart = (data, part) => data.filter((d) => d.part === part).map((d) => d.name);
export const partOfBlock = (data, name) => data.find((d) => d.name === name)?.part;

export const stdinLines = () => {
  const lines = linesOf(readFileSync(0, 'utf8'));
  if (lines.at(-1) === '') lines.pop();
  return lines;
};

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const [what, ...args] = process.argv.slice(2);
  let kept;
  const readers = {
    data: (file) => partsLines(file),
    names: (file) => partNames(partsOf(file)),
    'of-part': (file, part) => blocksOfPart(partsOf(file), part),
    'part-of': (file, name) => [partOfBlock(partsOf(file), name.slice('n:'.length)) ?? []].flat(),
  };
  if (Object.hasOwn(readers, what)) {
    try {
      kept = readers[what](...args);
    } catch (error) {
      process.stderr.write(`suite-script.mjs: ${args[0]} cannot be read (${error.code ?? error.message})\n`);
      process.exit(1);
    }
  } else if (what === 'part') {
    const [partsFile, part] = args;
    kept = partScript(stdinLines(), new Map(partsOf(partsFile).map((d) => [d.name, d.part])), part, process.env);
  } else if (what === 'block') {
    kept = blockScript(stdinLines(), args[0].slice('n:'.length));
  } else {
    process.stderr.write('suite-script.mjs: part PARTS_FILE PART, block n:NAME, data|names PARTS_FILE, of-part|part-of PARTS_FILE ...\n');
    process.exit(2);
  }
  process.stdout.write(kept.map((line) => `${line}\n`).join(''));
}
