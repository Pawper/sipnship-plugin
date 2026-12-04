// Runs the pure parts of the hotspots check in Node and in the shell library it replaced,
// on the same text, and prints "same" or the first part that differs.
// Usage: node tests/hotspots-node-compare.mjs PLUGIN_ROOT
import { execFileSync } from 'node:child_process';
import * as h from '../templates/scripts/ci/hotspots-check.mjs';

const lib = process.argv[2].replace(/\\/g, '/') + '/templates/scripts/ci/hotspots-lib.sh';
// Arguments travel in the environment: a multi-line argument does not survive a Windows command line.
const sh = (fn, ...a) => execFileSync('sh', ['-c', `. "$LIB"; ${fn} "$A1" "$A2" "$A3" "$A4"`], { encoding: 'utf8', env: { ...process.env, LIB: lib, A1: a[0] ?? '', A2: a[1] ?? '', A3: a[2] ?? '', A4: a[3] ?? '' } }).replace(/\n+$/, '');

const spec = '# sizes\nexempt */test/* *.test.* src/gen/*\nlimit 40 src/hot/*.ts\nlimit 100 *.ts *.js\nlimit 30 *.sh\nshrink src/big.ts\nshrink src/small.ts\nwarn-at 75\n';
const paths = ['src/big.ts', 'src/small.ts', 'src/hot/a.ts', 'src/test/a.ts', 'src/a.test.ts', 'src/gen/x.ts', 'run.sh', 'README.md', 'a\\b.js'];
const sizes = [[0, 150], [200, 150], [60, 60], [5, 90], [10, 76], [10, 10], [50, 40], [0, 0]];

const cases = [];
for (const p of paths) {
  cases.push([`limit ${p}`, h.hotspotLimit(p, spec), sh('hotspot_limit', p, spec)]);
  for (const [a, b] of sizes) cases.push([`verdict ${p} ${a}->${b}`, h.hotspotVerdict(p, spec, a, b), sh('hotspot_verdict', p, spec, String(a), String(b))]);
}
cases.push(['warn_at', String(h.hotspotWarnAt(spec)), sh('hotspot_warn_at', spec)]);
cases.push(['warn_at default', String(h.hotspotWarnAt('limit 4 *.ts')), sh('hotspot_warn_at', 'limit 4 *.ts')]);
for (const n of ['348', '348 362', '348 362 370']) cases.push([`join ${n}`, h.hotspotJoin(n), sh('hotspot_join', n)]);
const changed = 'src/a.ts\nsrc/b.ts\nsrc/c.ts';
const others = '348\tsrc/a.ts\n362\tsrc/a.ts\n362\tsrc/a.ts\n348\tsrc/b.ts\n370\tsrc\\c.ts\n371\tsrc/c.ts';
cases.push(['overlap rows', h.hotspotOverlapRows(changed, others, 2).join('\n'), sh('hotspot_overlap_rows', changed, others, '2')]);
cases.push(['overlap say', h.hotspotOverlapSay('src/a.ts', '348 362'), sh('hotspot_overlap_say', 'src/a.ts', '348 362')]);

const bad = cases.find(([, a, b]) => a !== b);
console.log(bad ? `differ: ${bad[0]}\n  node:  ${JSON.stringify(bad[1])}\n  shell: ${JSON.stringify(bad[2])}` : `same`);
