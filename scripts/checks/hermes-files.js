'use strict';
// Which files a Hermes agent may change, as a list of what is allowed and not of what is refused: the files the issue
// names, and the tests of those files (named after them), and never a file a test runner, build or package tool loads
// by itself, whatever its folder and even when the issue names it, new or old. A helper's code is not run here, but what
// it may touch is kept as small as what it was asked for.

const path = require('path');

const CODE = /\.(ts|tsx|js|jsx|mjs|cjs|css)$/;
const TEST = /\.(test|spec)\.[cm]?[jt]sx?$/;
// Names a runner, bundler, compiler or package tool reads without being told to (a config, a setup, a global hook).
const LOADED = /(^|\/)((vite|vitest|jest|playwright|cypress|webpack|rollup|esbuild|babel|next|nuxt|svelte|astro|tailwind|postcss|eslint|prettier|tsup|turbo|wrangler|metro|karma|mocha|ava|nx)([.-][a-z0-9-]*)?\.(config|setup|workspace)\.[cm]?[jt]s|[^/]*\.config\.[cm]?[jt]sx?|[^/]*\.setup\.[cm]?[jt]sx?|(setup|setup-?tests?|test-?setup|global-?setup|global-?teardown|jest-?setup|vitest-?setup|test-?utils?)\.[cm]?[jt]sx?|[^/]*\.workspace\.[cm]?[jt]s|tsconfig[^/]*|jsconfig[^/]*|\.[^/]+|package\.json|[^/]*-lock\.[a-z]+|pnpm-[^/]*|\.npmrc|\.yarnrc[^/]*)$/i;

/** The files an issue's words name: paths with a code ending, and a `Touches:` line's. */
function named(text) {
  const found = new Set();
  for (const m of String(text || '').matchAll(/[A-Za-z0-9_@.\-/]+\.(?:ts|tsx|js|jsx|mjs|cjs|css)\b/g)) found.add(m[0].replace(/^\.\//, ''));
  return [...found];
}

const pkgOf = (p) => { const parts = p.split('/'); const at = parts.findIndex((x) => ['src', 'test', 'tests', '__tests__'].includes(x)); return (at >= 0 ? parts.slice(0, at) : parts.slice(0, -1)).join('/'); };
const stem = (p) => path.posix.basename(p).replace(/(\.(test|spec))?\.[^.]+$/, '');

/** Why this path is not one a Hermes agent may change for an issue naming `names`, or null. */
function notAllowed(p, names) {
  if (/(^|\/)node_modules(\/|$)/.test(p)) return `${p} is inside installed packages`;
  if (LOADED.test(p) || !CODE.test(p)) return `${p} is a file a build, test or package tool loads by itself, or not ordinary code`;
  if (names.includes(p)) return null;
  if (TEST.test(p) && names.some((n) => !TEST.test(n) && stem(n) === stem(p) && pkgOf(n) === pkgOf(p))) return null;
  return `${p} is not a file the issue names, nor a test of one`;
}

/** The first reason one of `paths` is out, or null when all are allowed. An issue that names no file allows none. */
function tooFar(paths, issueText) {
  const names = named(issueText);
  if (!names.length) return 'the issue names no file, so there is nothing it may change';
  for (const p of paths) { const why = notAllowed(p, names); if (why) return why; }
  return null;
}

module.exports = { named, notAllowed, tooFar, LOADED };

// One source for the rule: the Hermes plugin's fence asks this file, on standard input, about the paths a write or patch would touch.
//   echo '{"names":["a/src/x.ts"],"paths":["a/src/x.ts"]}' | node hermes-files.js --judge   ->   {"refused":null}
if (require.main === module && process.argv[2] === '--judge') {
  let text = '';
  process.stdin.on('data', (c) => { text += c; });
  process.stdin.on('end', () => {
    let refused = 'the question could not be read';
    try {
      const q = JSON.parse(text);
      refused = null;
      if (!Array.isArray(q.names) || !Array.isArray(q.paths) || !q.paths.length) refused = 'the question could not be read';
      else for (const p of q.paths) { const why = notAllowed(String(p), q.names.map(String)); if (why) { refused = why; break; } }
    } catch { /* stays refused */ }
    process.stdout.write(JSON.stringify({ refused }) + '\n');
  });
}
