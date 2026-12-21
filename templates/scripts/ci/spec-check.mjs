// The spec check as one Node program: the same verdicts and words as
// spec-check-shell.sh (the shell it replaces, kept beside it), without the
// dozen small processes the shell starts to read a list of paths.
// Usage: git diff --name-only BASE HEAD | SPEC_TEXT="..." node scripts/ci/spec-check.mjs
//    or: SPEC_TEXT="..." node scripts/ci/spec-check.mjs BASE HEAD
// Run through spec-check.sh, which keeps the rule switch and the fallback.
import { spawnSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const lines = (s) => String(s).replace(/\r/g, '').split('\n');
const lower = (s) => s.replace(/[A-Z]/g, (c) => c.toLowerCase());

// The source roots, one folder per line, comments and blank lines left out; "src/" when none.
export function specRoots(text) {
  const out = [];
  for (const l of lines(text)) {
    const r = l.replace(/#.*/, '').trim();
    if (r !== '') out.push(r.replace(/\/*$/, '/'));
  }
  return out.length ? out : ['src/'];
}

// The roots as the failure names them: every space taken out, one slash at the end.
export function rootsSaid(text) {
  const out = [];
  for (const l of String(text).split('\n')) {
    const r = l.replace(/#.*/, '');
    if (/^\s*$/.test(r)) continue;
    out.push(r.replace(/\s/g, '').replace(/\/*$/, '/'));
  }
  return (out.length ? out : ['src/']).join(', ');
}

// "missing", "many N", or "" (fine, or no source touched): lib.sh's spec_check_reason.
export function specCheckReason(paths, text, roots) {
  let src = false;
  const folders = new Set();
  for (const raw of lines(paths)) {
    const p = raw.replace(/\\/g, '/');
    if (roots.some((r) => p.startsWith(r))) src = true;
    const m = /^specs\/([^/]+)\//.exec(p);
    if (m) folders.add(m[1]);
  }
  if (!src) return '';
  const named = lines(text).some((l) => /(^|[^a-z])spec:[ \t]*[a-z0-9_./-]/.test(lower(l)) || /specs\/[A-Za-z0-9_.-]+\//.test(l));
  const n = folders.size;
  if (n === 0) return named ? '' : 'missing';
  return n > 1 ? `many ${n}` : '';
}

function main(argv) {
  const here = dirname(fileURLToPath(import.meta.url));
  let paths;
  if (argv.length >= 2) {
    const r = spawnSync('git', ['diff', '--name-only', argv[0], argv[1]], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'inherit'], maxBuffer: 1 << 28 });
    if (r.status !== 0) {
      process.stderr.write(`Could not read the diff between ${argv[0]} and ${argv[1]}; the checkout may be shallow (use fetch-depth: 0). This is not a missing spec.\n`);
      return 1;
    }
    paths = r.stdout.replace(/\n+$/, '');
  } else {
    try { paths = readFileSync(0, 'utf8').replace(/\n+$/, ''); } catch { paths = ''; }
  }
  let rootsText = '';
  try { rootsText = readFileSync(join(here, 'spec-roots.txt'), 'utf8'); } catch { rootsText = ''; }
  const reason = specCheckReason(paths, process.env.SPEC_TEXT ?? '', specRoots(rootsText));
  if (reason === 'missing') {
    if (process.env.SPEC_TEXT === undefined) {
      process.stderr.write('The pull request\'s title and body were not passed to this check (SPEC_TEXT is unset), so a spec named in the body cannot count. Pass them as SPEC_TEXT, as the template workflow does.\n');
    }
    process.stderr.write(`This change touches source (${rootsSaid(rootsText)}, from scripts/ci/spec-roots.txt) but belongs to no spec. Name it in the pull request body, "Spec: specs/<feature>", or, when the design changed, change specs/<feature>/spec.md in the same PR. Do not add a line to a spec just to pass; the constitution does not count.\n`);
    return 1;
  }
  if (reason.startsWith('many')) {
    process.stdout.write('This change touches more than one spec folder; that usually means the task was too big for one PR. Not failing, but consider splitting it.\n');
  } else {
    process.stdout.write('Spec check passed.\n');
  }
  return 0;
}

if (process.argv[1] && /spec-check\.mjs$/.test(process.argv[1].replace(/\\/g, '/'))) process.exitCode = main(process.argv.slice(2));
