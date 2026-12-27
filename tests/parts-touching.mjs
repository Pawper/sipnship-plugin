// parts-touching.mjs PARTS_FILE ROOT FILE... < suite: the parts with a block that names any of the files, one a line,
// in the parts file's order. Called by parts_touching in tests/parts-lib.sh, whose comment says what is chosen.
// What a part's script holds is what part_script there gives, by the same function (suite-script.mjs, #6037, #6260).
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { linesOf, partScript, partsOf, sectionName, stdinLines } from './suite-script.mjs';

const [partsFile, root, ...files] = process.argv.slice(2);

const data = partsOf(partsFile);
const parts = [...new Set(data.map((d) => d.part))];
// part_of takes a name's first line, part_script its last; a suite names each block once.
const partOf = new Map(data.map((d) => [d.name, d.part]));

const suite = stdinLines();
const scriptOf = (part) => partScript(suite, partOf, part, process.env).join('\n');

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
