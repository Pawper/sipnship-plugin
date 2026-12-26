// parts-touching.mjs PARTS_FILE ROOT FILE... < suite: the parts with a block that names any of the files, one a line,
// in the parts file's order. Called by parts_touching in tests/parts-lib.sh, whose comment says what is chosen.
// What a part's script holds is the same as part_script there (#6037).
import { readFileSync } from 'node:fs';
import { join } from 'node:path';

const [partsFile, root, ...files] = process.argv.slice(2);
const linesOf = (text) => text.split('\n').map((line) => line.replace(/\r$/, ''));

// A line of the parts file is "PART NAME".
const data = linesOf(readFileSync(partsFile, 'utf8'))
  .filter((line) => !/^[ \t]*(#|$)/.test(line))
  .map((line) => ({ part: line.split(' ', 1)[0], name: line.replace(/^[^ ]+ /, '') }));
const parts = [...new Set(data.map((d) => d.part))];
// part_of takes a name's first line, part_script its last; a suite names each block once.
const partOf = new Map(data.map((d) => [d.name, d.part]));

const sectionName = (line) =>
  line.startsWith("section '") ? line.slice("section '".length).replace(/'$/, '').replaceAll(`'"'"'`, "'") : null;
const libraryLine = /^(\. "\$root\/(scripts|hooks|templates)\/[^"]*"(; )?)+$/;

// The chosen blocks of a change's own run, as part_script reads them from the environment.
const only = 'SUITE_BLOCKS' in process.env;
const wanted = new Set((process.env.SUITE_BLOCKS ?? '').split('\n'));
const dealt = only ? (process.env.SUITE_DEALT_PART ?? '') : '';

const suite = linesOf(readFileSync(0, 'utf8'));
const scriptOf = (part) => {
  let keep = true;
  return suite
    .filter((line) => {
      if (line.startsWith('# --- end of blocks')) keep = true;
      const name = sectionName(line);
      if (name !== null) {
        keep = dealt
          ? partOf.has(name) && part === dealt && wanted.has(name)
          : partOf.get(name) === part && (!only || wanted.has(name));
      }
      return keep || libraryLine.test(line);
    })
    .join('\n');
};

const partOfBlockFile = (path) => {
  let text;
  try {
    text = readFileSync(join(root, path), 'utf8');
  } catch {
    return undefined;
  }
  const name = linesOf(text).map(sectionName).find((n) => n !== null);
  return partOf.get(name);
};

const paths = files.map((f) => f.replace(/^plugin\//, '').replace(/^\.\//, ''));
const ownParts = new Set(paths.filter((p) => /^tests\/blocks\/.*\.sh$/.test(p)).map(partOfBlockFile));
for (const part of parts) {
  const script = scriptOf(part);
  // The console's own files are run whole by the one console block.
  const touched =
    ownParts.has(part) || paths.some((p) => (part === 'console' && p.startsWith('console/')) || script.includes(p));
  if (touched) process.stdout.write(`${part}\n`);
}
