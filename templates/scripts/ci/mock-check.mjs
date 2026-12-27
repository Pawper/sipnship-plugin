// The mock check as one Node program: the same verdicts and words as
// mock-check-shell.sh (the shell it replaces, kept beside it), without the
// hundred small processes the shell starts to read a handful of lines.
// Usage: SPEC_TEXT="..." node scripts/ci/mock-check.mjs BASE HEAD
//    or: node scripts/ci/mock-check.mjs --stale
// Run through mock-check.sh, which keeps the rule switch and the fallback.
import { spawnSync } from 'node:child_process';
import { existsSync, readFileSync } from 'node:fs';

const WS = ' \\t\\n\\r\\f\\v';
const lines = (s) => String(s).replace(/\r/g, '').split('\n');
const fields = (s) => s.split(/[ \t\n]+/).filter(Boolean);
const posix = (s) => s.replace(/\[:space:\]/g, '\\s').replace(/\[:alnum:\]/g, 'A-Za-z0-9').replace(/\[:alpha:\]/g, 'A-Za-z').replace(/\[:digit:\]/g, '0-9').replace(/\[:upper:\]/g, 'A-Z').replace(/\[:lower:\]/g, 'a-z');
const lit = (c) => c.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');

// A shell case pattern: * reaches across folders, ? is one character, [..] a set.
export function globToRegExp(g) {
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
  return new RegExp('^' + r + '$');
}

export function mockLines(text) {
  const out = [];
  for (const l of lines(text)) {
    if (/^[ \t]*(#|$)/.test(l)) continue;
    const f = fields(l);
    if (f.length < 3 || f[0] === 'unmocked' || f[0] === 'generator') continue;
    let e = f.length;
    if (f[e - 1].startsWith('@')) e--;
    if (e < 3) continue;
    out.push({ name: f[0], ui: f[1], mocks: f.slice(2, e).join(' ') });
  }
  return out;
}

export function mockKeyword(word, text) {
  const out = [];
  for (const l of lines(text)) { const f = fields(l); if (f[0] === word && f.length >= 2) out.push(f[1]); }
  return out;
}

export function mockStaleAfter(text) {
  for (const l of lines(text)) { const m = /^#[ \t]*stale-after:[ \t]*([0-9]+)/.exec(l); if (m) return m[1]; }
  return '20';
}

// Any path (split on blanks, as the shell's loop splits it) is or matches any glob (blank-separated).
export function anyMatches(paths, globs) {
  const ps = fields(Array.isArray(paths) ? paths.join('\n') : paths);
  for (const g of fields(globs)) { const re = globToRegExp(g); if (ps.some((p) => re.test(p))) return true; }
  return false;
}

export function mockMissing(changed, text) {
  const ch = lines(changed);
  const gen = mockKeyword('generator', text).join(' ');
  if (gen && anyMatches(ch, gen)) return [];
  const un = mockKeyword('unmocked', text).join(' ');
  const kept = ch.filter((p) => p && !(un && anyMatches(p, un)));
  const out = [];
  for (const m of mockLines(text)) {
    if (!anyMatches(kept, m.ui)) continue;
    if (!anyMatches(ch, m.mocks)) out.push(m.name);
  }
  return out;
}

export function mockUnmapped(changed, text) {
  const ui = mockLines(text).map((m) => m.ui);
  const all = [...ui, ...mockKeyword('unmocked', text)].filter(Boolean).join(' ');
  const dirs = new Set();
  for (const u of ui) {
    if (!u) continue;
    dirs.add(u.replace(/[*?[].*$/, 'x').replace(/\/[^/]*$/, '') + '\t' + u.replace(/.*\./, ''));
  }
  const out = [];
  for (const p of lines(changed)) {
    if (new RegExp(`^[${WS}]*$`).test(p)) continue;
    if (anyMatches(p, all)) continue;
    const slash = p.lastIndexOf('/');
    if (slash < 0) continue;
    if (dirs.has(p.slice(0, slash) + '\t' + p.slice(p.lastIndexOf('.') + 1))) out.push(p);
  }
  return out;
}

export function mockEscape(text) {
  const re = new RegExp(`^[${WS}]*[Mm]ock:[ \\t]*unchanged,[ \\t]*(.*[^${WS}])[${WS}]*$`);
  for (const l of lines(text)) { const m = re.exec(l); if (m) return m[1]; }
  return '';
}

export function staleMocks(counts, n) {
  const rows = [];
  for (const l of counts) {
    const f = l.split('\t');
    if (f.length >= 2 && (parseFloat(f[1]) || 0) > (parseFloat(n) || 0)) rows.push({ k: parseFloat(f[1]), line: `${f[1]}\t${f[0]}: ${f[1]} commits` });
  }
  rows.sort((a, b) => b.k - a.k || (a.line < b.line ? -1 : a.line > b.line ? 1 : 0));
  return rows.map((r) => r.line.slice(r.line.indexOf('\t') + 1));
}

export function mockTooltips(diff, allowRe) {
  let allow = '^\\s*(//|/\\*|\\*|#|<!--)';
  if (allowRe) allow += '|' + posix(allowRe);
  const allowR = new RegExp(allow);
  const out = [];
  let f = '';
  let line = 0;
  for (const l of lines(diff)) {
    if (l.startsWith('+++ ')) { f = l.replace(/^\+\+\+ b\//, '').replace(/^\+\+\+ /, ''); continue; }
    if (l.startsWith('@@')) { line = parseInt(l.replace(/^@@ -[0-9,]+ \+/, '').replace(/[ ,].*/, ''), 10) || 0; continue; }
    if (l.startsWith('+')) {
      const t = l.slice(1);
      const cur = line;
      line++;
      if (/\.(md|json|png|jpe?g|svg|woff2?)$/.test(f) || allowR.test(t)) continue;
      if (/(^|[^-a-zA-Z0-9_.])title=(["']|[$][{])/.test(t) || /[.]title[ \t]*=([^=]|$)/.test(t) || /setAttribute[(][ \t]*["']title["']/.test(t)) out.push(`${f}:${cur}: ${t}`);
    }
  }
  return out;
}

const git = (args) => {
  const r = spawnSync('git', args, { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'], maxBuffer: 1 << 28 });
  return r.status === 0 ? r.stdout.replace(/\n+$/, '') : null;
};
const names = (s) => (s ? s.split('\n') : []);

// Whether a commit is on main (or the branch CI names as the base): what tells CI's merge into main, whose first
// parent is main, from a branch that merged some other commit in. True where no such branch can be read.
const onMain = (commit) => {
  const base = process.env.GITHUB_BASE_REF;
  const refs = ['origin/HEAD', 'origin/main', 'origin/master', 'main', 'master', ...(base ? ['origin/' + base] : [])]
    .filter((r) => git(['rev-parse', '-q', '--verify', r + '^{commit}']) !== null);
  return !refs.length || refs.some((r) => git(['merge-base', '--is-ancestor', commit, r]) !== null);
};

export function main(argv) {
  const cfg = 'scripts/ci/mocks.txt';
  if (!existsSync(cfg)) { console.log('No scripts/ci/mocks.txt; nothing to check.'); return 0; }
  const text = readFileSync(cfg, 'utf8').replace(/\n+$/, '');
  if (argv[0] === '--stale') {
    const counts = mockLines(text).map((m) => {
      const last = git(['log', '-1', '--format=%H', '--', ...fields(m.mocks)]);
      const c = last ? git(['rev-list', '--count', `${last}..HEAD`, '--', ...fields(m.ui)]) : git(['rev-list', '--count', 'HEAD', '--', ...fields(m.ui)]);
      return `${m.name}\t${c || 0}`;
    });
    const out = staleMocks(counts, mockStaleAfter(text));
    if (out.length) console.log(out.join('\n'));
    return 0;
  }
  if (!argv[0] || !argv[1]) { console.error('mock-check.sh: usage: mock-check.sh BASE HEAD'); return 1; }
  let base = argv[0];
  const head = argv[1];
  const mb = git(['merge-base', base, head]) || '';
  if (git(['rev-parse', '-q', '--verify', `${head}^2`]) !== null) {
    if (mb && names(git(['rev-parse', `${head}^@`])).includes(mb)) base = mb;
    else {
      const first = git(['rev-parse', `${head}^1`]);
      if (!mb || onMain(first)) base = first;
      else base = mb;
    }
  } else if (mb) base = mb;
  const changed = git(['diff', '--name-only', base, head]);
  if (changed === null) { console.error(`Could not read the diff between ${base} and ${head}; the checkout may be shallow (use fetch-depth: 0). This is not a stale mock.`); return 1; }
  const added = git(['diff', '--name-only', '--diff-filter=AM', base, head]) || '';
  let fail = 0;
  const missing = mockMissing(changed, text);
  if (missing.length) {
    const why = mockEscape(process.env.SPEC_TEXT || process.env.PR_TEXT || '');
    if (why) {
      console.log(`Screens changed without their mock, allowed by the pull request: Mock: unchanged, ${why}`);
      console.log(missing.map((m) => '  ' + m).join('\n'));
    } else {
      console.error(`These screens changed but their mocks did not: ${missing.join(', ')}. Change the mock, or regenerate it, in the same pull request; or, when the picture still holds, add a line to the body, written exactly so: Mock: unchanged, <reason>`);
      fail = 1;
    }
  }
  const unmapped = mockUnmapped(added, text);
  if (unmapped.length) {
    console.error(`These UI files sit beside mocked screens, but no line in scripts/ci/mocks.txt names them: ${unmapped.join(', ')}. Map each to its mock (NAME UI_PATH MOCK_PATH), or declare it with a line: unmocked PATH`);
    fail = 1;
  }
  if (existsSync('scripts/ci/mock-tooltip-allow.txt')) {
    const re = lines(readFileSync('scripts/ci/mock-tooltip-allow.txt', 'utf8')).filter((l) => !/^[ \t]*#/.test(l) && !/^[ \t]*$/.test(l)).join('|');
    const tips = mockTooltips(git(['diff', '-U0', base, head, '--', 'design/mocks']) || '', re);
    if (tips.length) {
      console.error("A mock draws the app's styled tip where the app draws one, never the browser's own tooltip. These lines add one:");
      console.error(tips.map((t) => '  ' + t).join('\n'));
      console.error("Draw the tip as the neighbouring boards do (a tip wrap around the face, a tip card beside it), say it in the face's own words, or allow a line with a regex in scripts/ci/mock-tooltip-allow.txt.");
      fail = 1;
    }
  }
  if (!fail) console.log('Mock check passed.');
  return fail;
}

if (process.argv[1] && /mock-check\.mjs$/.test(process.argv[1].replace(/\\/g, '/'))) process.exitCode = main(process.argv.slice(2));
