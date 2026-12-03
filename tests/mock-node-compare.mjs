// Runs the pure parts of the mock check in Node and in the shell library it replaced,
// on the same text, and prints "same" or the first part that differs.
// Usage: node tests/mock-node-compare.mjs PLUGIN_ROOT
import { execFileSync } from 'node:child_process';
import * as m from '../templates/scripts/ci/mock-check.mjs';

const lib = process.argv[2].replace(/\\/g, '/') + '/templates/scripts/ci/mock-lib.sh';
// Arguments travel in the environment: a multi-line argument does not survive a Windows command line.
const sh = (fn, ...a) => execFileSync('sh', ['-c', `. "$LIB"; ${fn} "$A1" "$A2"`], { encoding: 'utf8', env: { ...process.env, LIB: lib, A1: a[0] ?? '', A2: a[1] ?? '' } }).replace(/\n+$/, '');

const t = '# stale-after: 3\nhome src/app/page.tsx a.html b.html @/home\nset src/s/*.tsx c.html\nunmocked src/s/x.tsx\ngenerator g.py\n';
const ch = 'src/app/page.tsx\nsrc/s/y.tsx\nsrc/s/x.tsx\nsrc/other/z.md\nsrc/s/q.png';
const diff = '+++ b/design/m.html\n@@ -1,0 +5,3 @@\n+<a title="x">\n+ // title="y"\n+<b>.title = 1</b>\n+++ b/n.md\n@@ -1 +1 @@\n+title="z"';
const esc = 'x\n  mock: unchanged,  because it  \nMock: unchanged, no';
const counts = 'a\t21\nb\t30\nc\t20\nd\t21';

const cases = [
  ['mock_lines', m.mockLines(t).map((l) => [l.name, l.ui, l.mocks].join('\t')).join('\n'), sh('mock_lines', t)],
  ['mock_stale_after', m.mockStaleAfter(t), sh('mock_stale_after', t)],
  ['mock_missing', m.mockMissing(ch, t).join('\n'), sh('mock_missing', ch, t)],
  ['mock_missing, a changed generator', m.mockMissing('src/app/page.tsx\ng.py', t).join('\n'), sh('mock_missing', 'src/app/page.tsx\ng.py', t)],
  ['mock_unmapped', m.mockUnmapped(ch, t).join('\n'), sh('mock_unmapped', ch, t)],
  ['mock_escape', m.mockEscape(esc), sh('mock_escape', esc)],
  ['stale_mocks', m.staleMocks(counts.split('\n'), 20).join('\n'), sh('stale_mocks', counts, '20')],
  ['mock_tooltips', m.mockTooltips(diff, '').join('\n'), sh('mock_tooltips', diff, '')],
];
const bad = cases.find(([, a, b]) => a !== b);
console.log(bad ? `differ: ${bad[0]}\n  node:  ${JSON.stringify(bad[1])}\n  shell: ${JSON.stringify(bad[2])}` : 'same');
