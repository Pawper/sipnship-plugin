// The design check as one Node program: the same verdicts and words as
// design-check-shell.sh and the helpers in scripts/design/design-lib.sh (the
// shell it replaces, kept beside it, where the rules are written out), without
// the hundreds of small processes the shell starts for the literal and screen
// pair steps.
// Usage: node scripts/ci/design-check.mjs [BASE [HEAD]]
// The reading of added lines is in design-check-lines.mjs and the screen pairs
// in design-check-pairs.mjs.
// Run through design-check.sh, which keeps the rule switch and the fallback.
// One difference: an allow line that is not a readable pattern fails the check
// and is named, where the shell let every line through.
import { spawnSync } from 'node:child_process';
import { existsSync, readFileSync, statSync, writeSync } from 'node:fs';
import { copyLiterals, lines, literals, multiples, section, tooltips, varGaps } from './design-check-lines.mjs';
import { basename, groups, mismatch, pairs, roleRefs, touches, unpaired } from './design-check-pairs.mjs';

const env = process.env;
const out = (s) => writeSync(1, `${s}\n`);
const err = (s) => writeSync(2, `${s}\n`);
const read = (path) => { try { return readFileSync(path, 'utf8'); } catch { return ''; } };
const isFile = (path) => { try { return statSync(path).isFile(); } catch { return false; } };
const words = (text) => String(text ?? '').split(/\s+/).filter(Boolean);
/** A config list: its lines without comments and blank ones. */
const listed = (text) => lines(text).filter((l) => !/^\s*#/.test(l) && !/^\s*$/.test(l));
const indented = (list) => list.map((l) => `  ${l}`).join('\n');

// ------------------------------------------------------------------- the budget
const budget = Number(env.DESIGN_CHECK_SECONDS || 90);
const deadline = Date.now() + budget * 1000;
let current = 'starting';
function gaveUp() {
  err(`design-check.sh gave up after ${budget}s during: ${current} (DESIGN_CHECK_SECONDS raises the budget)`);
  process.exit(1);
}
const left = () => { const ms = deadline - Date.now(); if (ms <= 0) gaveUp(); return ms; };
const step = (name) => { current = name; out(`design-check: ${name}`); left(); };

function run(command, args, stdio = ['ignore', 'pipe', 'ignore']) {
  const r = spawnSync(command, args, { encoding: 'utf8', stdio, maxBuffer: 1 << 28, timeout: left() });
  if (r.error?.code === 'ETIMEDOUT') gaveUp();
  return r;
}
/** What git printed, its trailing newlines cut as the shell cuts them. */
const git = (...args) => String(run('git', args).stdout ?? '').replace(/\n+$/, '');

/** The text of the array "name": [ ... ], its own brackets balanced. */
function jsonList(text, name) {
  const t = text.replace(/[\r\n]/g, '');
  const i = t.indexOf(`"${name}"`);
  if (i < 0) return '';
  const j = t.indexOf('[', i);
  if (j < 0) return '';
  for (let k = j, depth = 0; k < t.length; k++) {
    if (t[k] === '[') depth++;
    if (t[k] === ']' && --depth === 0) return t.slice(j + 1, k);
  }
  return '';
}
const named = (text, list, key) =>
  [...jsonList(text, list).matchAll(new RegExp(`"${key}"[ \\t]*:[ \\t]*"([^"]*)"`, 'g'))].map((m) => m[1]).filter((s) => s.trim());

const escapeReason = (text) => {
  for (const l of lines(text)) {
    const m = /^\s*[Dd]esign:\s*(.*\S)\s*$/.exec(l);
    if (m) return m[1];
  }
  return '';
};

// Whether a commit is on main (or the branch CI names as the base), which tells CI's merge into main from a
// branch that merged some other commit in. True where no such branch can be read.
function onMain(commit) {
  const base = env.GITHUB_BASE_REF;
  const refs = ['origin/HEAD', 'origin/main', 'origin/master', 'main', 'master', ...(base ? [`origin/${base}`] : [])]
    .filter((r) => run('git', ['rev-parse', '-q', '--verify', `${r}^{commit}`]).status === 0);
  return !refs.length || refs.some((r) => run('git', ['merge-base', '--is-ancestor', commit, r]).status === 0);
}

// ------------------------------------------------------------------ the check
function main() {
  if (!isFile('design/tokens.json')) { out('No design/tokens.json; nothing to check.'); return 0; }
  const tokens = read('design/tokens.json');
  let outputs = {};
  try { outputs = JSON.parse(tokens).outputs || {}; } catch { /* the generator's check names a file it cannot read */ }
  const body = env.SPEC_TEXT || env.PR_TEXT || '';
  const why = escapeReason(body);
  const parityLine = lines(body).some((l) => /^\s*parity:/i.test(l));
  let fail = 0;
  const node = (script) => {
    if (run(process.execPath, [script, '--check'], 'inherit').status !== 0) fail = 1;
  };
  // A finding the pull request may allow with its Design: line.
  const judge = (hits, allowedWords, refusedWords, fix) => {
    if (!hits.length) return;
    if (why) {
      out(`${allowedWords}, allowed by the pull request: Design: ${why}`);
      out(indented(hits));
    } else {
      err(refusedWords);
      err(indented(hits));
      err(fix);
      fail = 1;
    }
  };

  // 0. copy files current against the mocks, only where design/copy/ exists
  const copy = existsSync('design/copy') && statSync('design/copy').isDirectory();
  if (copy) {
    step('copy files current against the mocks (node scripts/design/copy-extract.mjs --check)');
    if (!isFile('scripts/design/copy-extract.mjs')) err('No scripts/design/copy-extract.mjs here, so design/copy/ was not checked against the mocks.');
    else node('scripts/design/copy-extract.mjs');
  }

  // 1. generated files current
  step('generated files current (node scripts/design/generate.mjs --check)');
  if (!isFile('scripts/design/generate.mjs')) err('No scripts/design/generate.mjs here, so the generated design files were not checked.');
  else node('scripts/design/generate.mjs');

  // A pull request is judged on its own lines only (the shell says why at length).
  const argv = process.argv.slice(2);
  let base = argv[0] || 'origin/main';
  const head = argv[1] || '';
  const ok = (...args) => run('git', args).status === 0;
  if (head && ok('rev-parse', '-q', '--verify', `${head}^2`)) {
    const mb = git('merge-base', base, head);
    if (mb && git('rev-parse', `${head}^@`).split('\n').includes(mb)) base = mb;
    else {
      const first = git('rev-parse', `${head}^1`);
      base = !mb || onMain(first) ? first : mb;
    }
  } else if (head) {
    const r = run('git', ['merge-base', base, head]);
    if (r.status === 0) base = r.stdout.trim();
  }
  const range = head ? [base, head] : [base];

  // 2. literals in UI files
  step(`literals added to UI files (git diff ${range.join(' ')} over scripts/ci/design-ui.txt)`);
  let globs = listed(read('scripts/ci/design-ui.txt'));
  if (!globs.length) globs = ['src/**/*.tsx', 'src/**/*.ts', 'src/**/*.css', 'android/**/*.kt', 'ios/**/*.swift'];
  const path = (o) => (typeof o === 'string' ? o : o?.path);
  const generated = [outputs.ts, outputs.css, outputs.kotlin?.path, path(outputs.swift), outputs.copyTs, outputs.copyKotlin?.path, path(outputs.copySwift)]
    .filter(Boolean);
  const excluded = words(generated.map((g) => `:(exclude)${g}`).join('\n'));
  // ":(glob)" makes **/ match any depth, the top folder too.
  const specs = words(globs.map((g) => `:(glob)${g}`).join('\n'));
  const diffOf = (...skip) => git('diff', '-U0', ...range, '--', ...specs, ...skip, ...excluded);
  const uiDiff = diffOf(':(exclude)design/**', ':(exclude)**/node_modules/**', ':(exclude)**/build/**');
  const allow = listed(read('scripts/ci/design-allow.txt')).join('|');
  judge(literals(uiDiff, named(tokens, 'families', 'name'), allow),
    'Literal values added to UI files',
    'A screen uses a token or a type role by name, never a literal colour, size or font. These lines add one:',
    'Move the value into design/tokens.json and regenerate, use the role\'s class or object, or say why it must stay with a line "Design: <reason>" in the pull request body.');

  // 2a. token names the generated design file does not define
  const css = String(outputs.css || '');
  if (css && isFile(css)) {
    step(`token names added to UI files that ${css} does not define`);
    // Names a UI file sets itself are defined too.
    const files = git('ls-files', '-z', '--', ...specs).split('\0').filter((f) => f && !f.includes('/node_modules/'));
    const defined = [css, ...files].map(read).join('\n');
    const gaps = varGaps(uiDiff, defined);
    if (gaps.length) {
      err(`These lines read a token name that ${css} does not define, so the value resolves to nothing:`);
      err(indented(gaps));
      err('Use the name as the generated file spells it (it keeps the name design/tokens.json gives the token), or add the token to design/tokens.json and regenerate.');
      fail = 1;
    }
  }

  // 2c. the rule "sizes by name"
  step('sizes by name: multiples of a general token added to stylesheets');
  judge(multiples(uiDiff),
    'Sizes made as a multiple of a general token',
    'Rule sizes-by-name: a stylesheet names a size by its token, never as a multiple of a general token (a calc on var(--space-...)), so a second screen that draws the same part shares it. These lines add one:',
    'Add the size to design/tokens.json as parts.<part>.<property> with a one-line "$description" (or a spacing name when it is general, such as spacing.tight), run node scripts/design/generate.mjs and use its var(--...); or say why it must stay with a line "Design: <reason>" in the pull request body.');

  // 2d. the browser's own tooltip, only where scripts/ci/tooltip-allow.txt exists
  if (isFile('scripts/ci/tooltip-allow.txt')) {
    step('browser tooltips added to web UI files (scripts/ci/tooltip-allow.txt)');
    const more = listed(read('scripts/ci/tooltip-allow.txt')).join('|');
    const tips = tooltips(diffOf(':(exclude,glob)design/**', ':(exclude,glob)**/node_modules/**', ':(exclude,glob)**/build/**'),
      `^[[:space:]]*(//|/\\\\*|\\\\*|#)${more ? `|${more}` : ''}`);
    if (tips.length) {
      err("Every hint in the app is its styled tip, never the browser's own tooltip, which looks different on every screen and never shows on a phone. These lines add one:");
      err(indented(tips));
      err("Use the app's styled tip (the part named in the first comment of scripts/ci/tooltip-allow.txt), drop the hint where the control's own words already say it, or, for a line that is not a control's hint (a page's <title>), add a regex to scripts/ci/tooltip-allow.txt.");
      fail = 1;
    }
  }

  // 2b. words added to UI files as literals, only where design/copy/ exists
  if (copy) {
    step('words added to UI files as literals (scripts/ci/copy-allow.txt)');
    const config = read('scripts/ci/copy-allow.txt');
    judge(copyLiterals(uiDiff, section(config, 'user-facing calls'), section(config, 'allowed literals').join('|')),
      'Words added to UI files as literals',
      'A screen says its words through the copy module (copy.<screen>.<id>), generated from the mocks, never as a literal. These lines add one:',
      'Put the words in the mock, run node scripts/design/copy-extract.mjs and node scripts/design/generate.mjs, and use the generated id; add a literal that is not words to the allowed literals in scripts/ci/copy-allow.txt; or say why it must stay with a line "Design: <reason>" in the pull request body.');
  }

  if (isFile('scripts/ci/parity.txt')) {
    const parity = read('scripts/ci/parity.txt');
    const allowedPair = () => {
      if (why || parityLine) err("  (allowed by the pull request's Design: or Parity: line)");
      else fail = 1;
    };
    const names = (...more) => lines(git('diff', '--name-only', ...more, ...range, '--', '.', ':(exclude)**/node_modules/**', ':(exclude)**/build/**')).filter(Boolean);

    // 3. role parity per screen pair the change touches
    step('role parity per screen pair the change touches (scripts/ci/parity.txt)');
    const keys = named(tokens, 'roles', 'key');
    const changed = names();
    const trees = new Map();
    const tree = (rev) => {
      if (!trees.has(rev)) trees.set(rev, lines(git('ls-tree', '-r', '--name-only', rev)).filter(Boolean));
      return trees.get(rev);
    };
    // A side is a file, or a folder (ending in "/"): every file under it.
    const rolesAt = (sides, rev) => {
      const all = new Set();
      for (const side of sides) {
        const files = side.endsWith('/')
          ? tree(rev || 'HEAD').filter((f) => f.startsWith(side) && !/(^|\/)(node_modules|build)\//.test(f))
          : [side];
        for (const f of files) {
          left();
          for (const k of roleRefs(rev ? git('show', `${rev}:${f}`) : read(f), keys)) all.add(k);
        }
      }
      return all;
    };
    const baseRev = git('merge-base', base, head || 'HEAD');
    const mism = [];
    for (const [f, partners] of groups(pairs(parity))) {
      if (![f, ...partners].some((x) => touches(x, changed))) continue;
      const side = partners.length > 1 ? `the ${partners.length} files paired with it` : basename(partners[0]);
      // Only what this change adds: a gap that predates the change passes.
      const at = (rev) => mismatch(basename(f), side, rolesAt([f], rev), rolesAt(partners, rev));
      const after = at(head);
      const before = new Set(baseRev && after.length ? at(baseRev) : []);
      mism.push(...after.filter((l) => !before.has(l)));
    }
    if (mism.length) {
      err('This change makes a screen pair reference different type roles on its two platforms:');
      err(indented(mism));
      err('Give both sides the same roles (the role is the unit; its size lives in design/tokens.json), or name the open issue that brings the other side along in a "Parity: #N" line.');
      allowedPair();
    }

    // 4. a file under a screen folder that no pair lists
    step('files under a paired screen folder that no pair lists');
    const unp = unpaired(names('--diff-filter=AM'), parity);
    if (unp.length) {
      err('These files sit in a folder that scripts/ci/parity.txt pairs across platforms, but are in no pair themselves:');
      err(indented(unp));
      err('Add each to a pair (NAME PATH_A PATH_B), or declare it one-sided with a line "unpaired PATH" in parity.txt.');
      allowedPair();
    }
  }

  if (!fail) out('Design check passed.');
  return fail;
}

process.exitCode = main();
