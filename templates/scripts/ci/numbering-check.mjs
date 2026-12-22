// The numbering check as one Node program: the same verdicts and words as
// numbering-check-shell.sh and numbering-lib.sh (the shell it replaces, kept
// beside it), starting git only for what it has to read from the repository.
// Usage: node scripts/ci/numbering-check.mjs [BASE [HEAD]]
// Run through numbering-check.sh, which keeps the rule switch and the fallback.
import { spawnSync } from 'node:child_process';
import { existsSync, readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const lines = (s) => String(s).replace(/\r/g, '').split('\n');

// A case pattern of the shell as a regular expression: * crosses folders, as it does there.
export function globRe(glob) {
  let re = '';
  for (let i = 0; i < glob.length; i++) {
    const c = glob[i];
    const end = c === '[' ? glob.indexOf(']', i + 2) : -1;
    if (c === '*') re += '.*';
    else if (c === '?') re += '.';
    else if (end > 0) {
      re += `[${glob.slice(i + 1, end).replace(/\\/g, '\\\\').replace(/^!/, '^')}]`;
      i = end;
    } else re += c.replace(/[.+^${}()|[\]\\]/, '\\$&');
  }
  return new RegExp(`^${re}$`, 's');
}

// The name a number is read from: the file's own or, when it starts with no digit, its folder's.
function numberedBase(path) {
  const parts = path.split('/');
  const own = parts[parts.length - 1];
  return /^[0-9]/.test(own) ? own : (parts[parts.length - 2] ?? own);
}

// Each number two or more files matching the glob share, as [padded number, names].
export function duplicateNumbers(paths, glob) {
  const re = globRe(glob);
  const by = new Map();
  for (const raw of lines(paths)) {
    const p = raw.replace(/\\/g, '/').replace(/^[ \t]+|[ \t]+$/g, '');
    if (!p || !re.test(p)) continue;
    const base = numberedBase(p);
    const num = /^[0-9]+/.exec(base)?.[0];
    if (num === undefined) continue;
    const k = Number(num);
    by.set(k, [...(by.get(k) ?? []), base]);
  }
  return [...by].filter(([, names]) => names.length > 1)
    .map(([k, names]) => [String(k).padStart(4, '0'), names.join(' ')])
    .sort((a, b) => (a[0] < b[0] ? -1 : 1));
}

// The IDs a text defines more than once ("D55"), smallest first.
export function duplicateIds(text, prefix) {
  const seen = new Map();
  for (const line of lines(text)) {
    const l = line.replace(/^[ \t|#>*+-]*/, '').replace(/^\*\*/, '');
    if (!l.startsWith(prefix)) continue;
    const m = /^([0-9]+)(?![0-9A-Za-z_])/.exec(l.slice(prefix.length));
    if (m) seen.set(Number(m[1]), (seen.get(Number(m[1])) ?? 0) + 1);
  }
  return [...seen].filter(([, n]) => n > 1).map(([k]) => k).sort((a, b) => a - b).map((k) => prefix + k);
}

// The added lines that start a task with a running number and name no issue.
export function runningTaskLines(added) {
  return added.map((l) => l.replace(/\r/g, '')).filter((l) => {
    if (/#[0-9]+/.test(l)) return false;
    const s = l.replace(/^[ \t]*(#+[ \t]*|[-*+][ \t]+(\[[ xX]\][ \t]+)?)?/, '');
    return /^([Tt]ask[ \t]*|[Tt])?[0-9]+[a-z]?[.:)]([ \t]|$)/.test(s);
  });
}

function git(args, quiet) {
  const r = spawnSync('git', args, { encoding: 'utf8', stdio: ['ignore', 'pipe', quiet ? 'ignore' : 'inherit'], maxBuffer: 1 << 28 });
  return r.stdout ?? '';
}

const read = (path) => { try { return readFileSync(path, 'utf8'); } catch { return ''; } };
const say = (words) => process.stderr.write(`${words}\n`);

function main(argv) {
  const here = dirname(fileURLToPath(import.meta.url));
  const base = argv[0] || 'origin/main';
  const head = argv[1] || 'HEAD';
  let failed = false;

  if (existsSync('.claude/numbering.txt')) {
    const files = git(['ls-tree', '-r', '--name-only', head]);
    let baseFiles;
    for (const line of lines(read('.claude/numbering.txt'))) {
      if (line === '' || line.startsWith('#')) continue;
      const kind = line.split(' ')[0];
      const [first, glob = '', prefix = ''] = line.split(/[ \t]+/).filter(Boolean);
      if (first !== kind || !glob) continue;
      if (prefix) {
        const dups = duplicateIds(git(['show', `${head}:${glob}`], true), prefix);
        const old = duplicateIds(git(['show', `${base}:${glob}`], true), prefix);
        const added = dups.filter((d) => !old.includes(d));
        if (old.length) say(`Cleanup, not this change's fault: ${glob} already defines ${old.join(' ')} twice on ${base}. Remove the stale row once, in its own pull request.`);
        if (added.length) {
          say(`${glob} defines ${added.join(' ')} twice; two pull requests took the same ${kind} number. Renumber the newer one with: sh scripts/next-number.sh ${kind}`);
          failed = true;
        }
        continue;
      }
      let dups = duplicateNumbers(files, glob);
      baseFiles ??= git(['ls-tree', '-r', '--name-only', base], true);
      const old = duplicateNumbers(baseFiles, glob).map(([n]) => n);
      if (old.length) {
        say(`Cleanup, not this change's fault: two ${kind} files already share ${old.join(' ')} on ${base}. Renumber one in its own pull request.`);
        dups = dups.filter(([n]) => !old.includes(n));
      }
      for (const [num, names] of dups) {
        say(`Two ${kind} files share the number ${num}: ${names}. Renumber the newer one with: sh scripts/next-number.sh ${kind}`);
        failed = true;
      }
    }
  }

  const taskFiles = lines(read(join(here, 'task-files.txt'))).filter((l) => !l.startsWith('#')).join(' ').split(/[ \t]+/).filter(Boolean);
  for (const f of taskFiles) {
    const added = git(['diff', base, head, '--', f], true).split('\n').filter((l) => /^\+[^+]/.test(l)).map((l) => l.slice(1));
    const bad = runningTaskLines(added);
    if (bad.length) {
      say(`${f} gains a task with a running number, which the next pull request will take too: ${bad.slice(0, 2).map((l) => `${l} `).join('')}. Name it by its issue number instead, for example "#123 Add the exporter".`);
      failed = true;
    }
  }

  if (!failed) process.stdout.write('Numbering check passed.\n');
  return failed ? 1 : 0;
}

if (process.argv[1] && /numbering-check\.mjs$/.test(process.argv[1].replace(/\\/g, '/'))) process.exitCode = main(process.argv.slice(2));
