// The hotspots check as one Node program: the same verdicts and words as
// hotspots-check-shell.sh (the shell it replaces, kept beside it), reading
// every file's size from one git process instead of three for each file.
// Usage: node scripts/ci/hotspots-check.mjs BASE HEAD [PR_NUMBER]
// Run through hotspots-check.sh, which keeps the rule switch and the fallback.
import { spawnSync } from 'node:child_process';
import { existsSync, readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const lines = (s) => String(s).replace(/\r/g, '').split('\n');
const norm = (p) => p.replace(/\\/g, '/');

// A shell case pattern: * reaches across folders, ? is one character, [..] a set.
export function globToRegExp(g) {
  const lit = (c) => c.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
  let r = '';
  for (let i = 0; i < g.length; i++) {
    const c = g[i];
    if (c === '*') r += '[^]*';
    else if (c === '?') r += '[^]';
    else if (c === '[') {
      const j = g.indexOf(']', i + 2);
      if (j < 0) { r += '\\['; continue; }
      let set = g.slice(i + 1, j);
      if (set[0] === '!') set = '^' + set.slice(1);
      r += '[' + set.replace(/\\/g, '\\\\') + ']';
      i = j;
    } else if (c === '\\' && i + 1 < g.length) r += lit(g[++i]);
    else r += lit(c);
  }
  try { return new RegExp('^' + r + '$'); } catch { return null; }
}

// Whether a path matches a pattern; a pattern that is not well formed matches nothing.
const globHits = (g, p) => { const re = globToRegExp(g); return !!re && re.test(p); };

// The spec without comments, carriage returns or blank lines, each split as the shell's
// "read kind a rest": the first word, the second, and everything after.
export function hotspotRules(spec) {
  const out = [];
  let n = 0;
  for (const l of lines(spec)) {
    n++;
    const t = l.replace(/#.*/, '').trim();
    if (!t) continue;
    const m = /^(\S+)(?:\s+(\S+))?(?:\s+([^]*))?$/.exec(t);
    out.push({ line: n, kind: m[1], a: m[2] ?? '', rest: m[3] ?? '', words: t.split(/\s+/) });
  }
  return out;
}

export function hotspotLimit(path, spec) {
  const p = norm(path);
  for (const r of hotspotRules(spec)) {
    if (r.kind === 'exempt') {
      if ([r.a, ...r.rest.split(/\s+/)].filter(Boolean).some((g) => globHits(g, p))) return '';
    } else if (r.kind === 'limit') {
      if (r.rest.split(/\s+/).filter(Boolean).some((g) => globHits(g, p))) return r.a;
    }
  }
  return '';
}

// Each pattern in the limits file that is not well formed, said by its line.
export function hotspotBadPatterns(spec) {
  const out = [];
  for (const r of hotspotRules(spec)) {
    const globs = r.kind === 'exempt' ? [r.a, ...r.rest.split(/\s+/)] : r.kind === 'limit' ? r.rest.split(/\s+/) : [];
    for (const g of globs.filter(Boolean)) if (!globToRegExp(g)) out.push(`Line ${r.line} of scripts/ci/hotspots.txt has a pattern that is not well formed (${g}), so it is skipped; the rest of the file still applies.`);
  }
  return out;
}

export function hotspotListed(path, spec) {
  const p = norm(path);
  return hotspotRules(spec).some((r) => r.words[0] === 'shrink' && r.words[1] === p);
}

export function hotspotWarnAt(spec) {
  for (const r of hotspotRules(spec)) if (r.words[0] === 'warn-at' && /^[0-9]+$/.test(r.words[1] ?? '')) return Number(r.words[1]);
  return 80;
}

// Nothing, or "fail\twhy" / "warn\twhy" (base is 0 for a new file).
export function hotspotVerdict(path, spec, base, now) {
  const limitText = hotspotLimit(path, spec);
  if (!limitText) return '';
  const limit = Number(limitText);
  const listed = hotspotListed(path, spec);
  const at = hotspotWarnAt(spec);
  base = base || 0; now = now || 0;
  if (now > limit) {
    if (now > base) {
      if (base === 0) return `fail\t${path} is new and has ${now} lines, over the limit of ${limit}. Split before you add: cut it by the unit of change (a screen, a section, a queue step) into files of their own.`;
      return `fail\t${path} has ${now} lines, over the limit of ${limit}, and this change adds to it (it had ${base}). Split before you add: move one unit of change into a file of its own first, then make the change on the smaller files.`;
    }
    if (!listed) return `warn\t${path} has ${now} lines, over the limit of ${limit}, and is not on the shrink-only list. Add it to scripts/ci/hotspots.txt with its split issue.`;
    return '';
  }
  if (listed) return `warn\t${path} is down to ${now} lines, under its limit of ${limit}. Take it off the shrink-only list.`;
  if (now * 100 >= limit * at) return `warn\t${path} has ${now} of its ${limit} lines. Split it before the next change to it: the next agent that needs it moves a unit out first, then makes the change.`;
  return '';
}

export function hotspotJoin(nums) {
  const n = nums.split(/\s+/).filter(Boolean).map((x) => '#' + x);
  if (n.length <= 1) return n.join('');
  return n.slice(0, -1).join(', ') + ' and ' + n[n.length - 1];
}

// "PATH\tNUMBERS" for each changed path that at least min other pull requests also edit.
export function hotspotOverlapRows(changed, others, min = 2) {
  const prs = new Map();
  for (const l of norm(String(others).replace(/\r/g, '')).split('\n')) {
    const [n, p] = l.split('\t');
    if (!n || !p) continue;
    if (!prs.has(p)) prs.set(p, []);
    if (!prs.get(p).includes(n)) prs.get(p).push(n);
  }
  const out = [];
  for (const p of lines(norm(changed))) if (p && prs.has(p) && prs.get(p).length >= min) out.push(p + '\t' + prs.get(p).join(' '));
  return out;
}

export const hotspotOverlapSay = (p, nums) => `Overlaps ${hotspotJoin(nums)} in ${p.split('/').pop()}`;

function run(cmd, args) {
  const r = spawnSync(cmd, args, { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'], maxBuffer: 1 << 28 });
  return r.error || r.status !== 0 ? null : r.stdout;
}

// The number of lines awk would count in a text: a last line with no newline counts.
const countLines = (s) => (s.match(/\n/g) || []).length + (s.length && !s.endsWith('\n') ? 1 : 0);

// The line count of each "REV:PATH" asked for, 0 for one that does not exist, from one git process.
function lineCounts(keys) {
  const out = new Map();
  if (!keys.length) return out;
  const r = spawnSync('git', ['cat-file', '--batch'], { input: keys.join('\n') + '\n', stdio: ['pipe', 'pipe', 'ignore'], maxBuffer: 1 << 30 });
  const buf = r.stdout || Buffer.alloc(0);
  let pos = 0;
  for (const key of keys) {
    const nl = buf.indexOf(10, pos);
    if (nl < 0) { out.set(key, 0); continue; }
    const head = buf.toString('utf8', pos, nl);
    pos = nl + 1;
    const m = /^\S+ (\S+) (\d+)$/.exec(head);
    if (!m) { out.set(key, 0); continue; }
    const size = Number(m[2]);
    out.set(key, m[1] === 'blob' ? countLines(buf.toString('utf8', pos, pos + size)) : 0);
    pos += size + 1;
  }
  return out;
}

export function main(argv) {
  const here = dirname(fileURLToPath(import.meta.url));
  const specFile = join(here, 'hotspots.txt');
  if (!existsSync(specFile)) { console.log('Hotspots check passed (no hotspots.txt).'); return 0; }
  const spec = readFileSync(specFile, 'utf8');
  const [base, head, pr] = argv;

  const diff = run('git', ['diff', '-z', '--name-only', '--diff-filter=AMR', base, head]);
  const changed = (diff ?? '').split('\0').filter(Boolean);
  const measured = changed.filter((p) => hotspotLimit(p, spec));
  const counts = lineCounts(measured.flatMap((p) => [`${head}:${p}`, `${base}:${p}`]));
  const results = measured.map((p) => hotspotVerdict(p, spec, counts.get(`${base}:${p}`), counts.get(`${head}:${p}`))).filter(Boolean);

  for (const say of hotspotBadPatterns(spec)) console.log('::warning::' + say);
  if (changed.some((p) => /[^\x00-\x7f]/.test(p))) console.log('Note: file names with characters outside plain ASCII are measured here; the older shell check skipped them.');

  // A list of other changes that cannot be read is no overlaps.
  let others = '';
  if (process.env.HOTSPOTS_OTHERS) { try { others = readFileSync(process.env.HOTSPOTS_OTHERS, 'utf8'); } catch { others = ''; } }
  if (!others.trim() && pr) {
    const nums = (run('gh', ['api', 'repos/{owner}/{repo}/pulls?state=open&per_page=40', '--jq', '.[].number']) ?? '').split(/\s+/).filter(Boolean);
    others = nums.filter((n) => n !== pr).map((n) => run('gh', ['api', `repos/{owner}/{repo}/pulls/${n}/files?per_page=100`, '--jq', `.[].filename | "${n}\t" + .`]) ?? '').join('');
  }
  const overlaps = hotspotOverlapRows(changed.join('\n'), others, 2).map((row) => {
    const [p, nums] = row.split('\t');
    return 'warn\t' + hotspotOverlapSay(p, nums);
  });

  const all = [...results, ...overlaps];
  for (const l of all) if (l.startsWith('warn\t')) console.log('::warning::' + l.slice(5));

  // One comment, kept current, when there is anything to say.
  if (pr && process.env.GH_TOKEN && process.env.GITHUB_ACTIONS === 'true') {
    const marker = '<!-- hotspots -->';
    const text = all.map((l) => '- ' + l.slice(l.indexOf('\t') + 1)).join('\n');
    const found = run('gh', ['api', `repos/{owner}/{repo}/issues/${pr}/comments?per_page=100`, '--jq', `.[] | select(.body | startswith("${marker}")) | .id`]);
    const old = (found ?? '').split('\n')[0].trim();
    let body = '';
    if (text) body = `${marker}\nSize and overlap notes for this change:\n${text}`;
    else if (old) body = `${marker}\nNothing to flag now.`;
    if (body) {
      if (old) run('gh', ['api', '-X', 'PATCH', `repos/{owner}/{repo}/issues/comments/${old}`, '-f', `body=${body}`]);
      else run('gh', ['api', `repos/{owner}/{repo}/issues/${pr}/comments`, '-f', `body=${body}`]);
    }
  }

  const fails = all.filter((l) => l.startsWith('fail\t')).map((l) => l.slice(5));
  if (fails.length) { console.error(fails.join('\n')); return 1; }
  console.log('Hotspots check passed.');
  return 0;
}

if (process.argv[1] && /hotspots-check\.mjs$/.test(process.argv[1].replace(/\\/g, '/'))) process.exitCode = main(process.argv.slice(2));
