// suite-script.mjs: the script for one part, or one block, of the suite read as one script from stdin. Called by
// part_script and block_script in tests/parts-lib.sh (whose comments say what each keeps); tests/parts-touching.mjs
// reads a part's script through the same function, so the two can never choose differently (#6260).
//   node suite-script.mjs part PARTS_FILE PART < suite
//   node suite-script.mjs block n:NAME < suite
import { readFileSync } from 'node:fs';
import { pathToFileURL } from 'node:url';

export const linesOf = (text) => text.split('\n').map((line) => line.replace(/\r$/, ''));

export const sectionName = (line) =>
  line.startsWith("section '") ? line.slice("section '".length).replace(/'$/, '').replaceAll(`'"'"'`, "'") : null;
// A line made only of sources under scripts, hooks or templates: kept whatever block it stands in, so that a block
// run without the one before it still has what that one loaded.
const libraryLine = /^(\. "\$root\/(scripts|hooks|templates)\/[^"]*"(; )?)+$/;

// A line of the parts file is "PART NAME".
export const partsOf = (file) =>
  linesOf(readFileSync(file, 'utf8'))
    .filter((line) => !/^[ \t]*(#|$)/.test(line))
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
export const partScript = (suite, partOf, part, env) => {
  const only = 'SUITE_BLOCKS' in env;
  const wanted = new Set((env.SUITE_BLOCKS ?? '').split('\n'));
  const dealt = only ? (env.SUITE_DEALT_PART ?? '') : '';
  return keepBlocks(suite, (name) =>
    dealt
      ? partOf.has(name) && part === dealt && wanted.has(name)
      : partOf.get(name) === part && (!only || wanted.has(name)),
  );
};

export const blockScript = (suite, want) => keepBlocks(suite, (name) => name === want);

export const stdinLines = () => {
  const lines = linesOf(readFileSync(0, 'utf8'));
  if (lines.at(-1) === '') lines.pop();
  return lines;
};

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const [what, ...args] = process.argv.slice(2);
  let kept;
  if (what === 'part') {
    const [partsFile, part] = args;
    kept = partScript(stdinLines(), new Map(partsOf(partsFile).map((d) => [d.name, d.part])), part, process.env);
  } else if (what === 'block') {
    kept = blockScript(stdinLines(), args[0].slice('n:'.length));
  } else {
    process.stderr.write('suite-script.mjs: part PARTS_FILE PART, or block n:NAME\n');
    process.exit(2);
  }
  process.stdout.write(kept.map((line) => `${line}\n`).join(''));
}
