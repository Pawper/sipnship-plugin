// The system check: a change that adds a service, a key by name, a binding or a new place work runs says how the
// system changes. Its spec declares the list under "System changes", or says "System: unchanged, <reason>"; the pull
// request body may carry that one line instead. Read by the same reader the service uses (system-changes-read.mjs).
// Usage: SPEC_TEXT="..." node scripts/ci/system-check.mjs BASE HEAD
// Run through system-check.sh, which keeps the rule switch.
import { spawnSync } from 'node:child_process';
import { existsSync, readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { readSystemChanges } from './system-changes-read.mjs';

const lines = (s) => String(s).replace(/\r/g, '').split('\n');
const base = (p) => p.slice(p.lastIndexOf('/') + 1);

const WRANGLER = /^wrangler\.(toml|jsonc?)$/;
const BINDING_TABLE = /^\s*\[\[?\s*(d1_databases|kv_namespaces|r2_buckets|queues\.(producers|consumers)|durable_objects\.bindings|services|vectorize|analytics_engine_datasets|hyperdrive|ai|browser|send_email|dispatch_namespaces)\s*\]\]?\s*$/;
const BINDING_KEY = /^\s*("binding"\s*:|binding\s*=)/;
const KEY_FILES = /^(\.dev\.vars\.example|\.env\.example|\.env\.sample|\.env\.template)$/;
const KEY_LINE = /^\s*(?:export\s+)?([A-Z][A-Z0-9_]{2,})\s*=/;
const WORKFLOW = /^\.github\/workflows\/[^/]+\.ya?ml$/;

// What a change adds that changes the system, from its added lines and its added files: [{ what, where }].
export function systemAdds(diff, addedFiles) {
  const out = [];
  for (const f of addedFiles) if (WORKFLOW.test(f)) out.push({ what: 'a new place work runs', where: f });
  let file = '';
  for (const l of lines(diff)) {
    if (l.startsWith('+++ ')) { file = l.replace(/^\+\+\+ b\//, '').replace(/^\+\+\+ /, ''); continue; }
    if (!l.startsWith('+')) continue;
    const t = l.slice(1);
    if (WRANGLER.test(base(file)) && (BINDING_TABLE.test(t) || BINDING_KEY.test(t))) out.push({ what: 'a binding', where: file });
    else if (KEY_FILES.test(base(file))) {
      const k = KEY_LINE.exec(t);
      if (k) out.push({ what: `the key ${k[1]}`, where: file });
    }
  }
  const seen = new Set();
  return out.filter((a) => !seen.has(a.what + a.where) && seen.add(a.what + a.where));
}

// The spec folders a change belongs to: the ones its body names and the ones it changes.
export function specFolders(text, changed) {
  const out = new Set();
  for (const l of lines(text)) { const m = /specs\/([A-Za-z0-9_.-]+)/.exec(l); if (m) out.add(m[1]); }
  for (const p of changed) { const m = /^specs\/([^/]+)\//.exec(p); if (m) out.add(m[1]); }
  out.delete('<feature>');
  return [...out];
}

// "ok", or the words for what is missing.
export function systemVerdict(reads) {
  const got = reads.filter(Boolean);
  if (!got.length) return { ok: false, say: 'no spec of this change has a "System changes" list or a "System: unchanged, <reason>" line' };
  const unread = got.flatMap((r) => r.unread);
  if (unread.length) return { ok: false, say: `a System line cannot be read: ${unread.map((u) => `"${u.line}" (${u.say})`).join('; ')}` };
  return { ok: true };
}

const git = (args) => {
  const r = spawnSync('git', args, { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'], maxBuffer: 1 << 28 });
  return r.status === 0 ? r.stdout.replace(/\n+$/, '') : null;
};

// Whether a commit is on main (or the branch CI names as the base), which tells CI's merge into main from a
// branch that merged some other commit in. True where no such branch can be read.
const onMain = (commit) => {
  const base = process.env.GITHUB_BASE_REF;
  const refs = ['origin/HEAD', 'origin/main', 'origin/master', 'main', 'master', ...(base ? ['origin/' + base] : [])]
    .filter((r) => git(['rev-parse', '-q', '--verify', r + '^{commit}']) !== null);
  return !refs.length || refs.some((r) => git(['merge-base', '--is-ancestor', commit, r]) !== null);
};

export function main(argv) {
  if (!argv[0] || !argv[1]) { console.error('system-check.sh: usage: system-check.sh BASE HEAD'); return 1; }
  let from = argv[0];
  const head = argv[1];
  const mb = git(['merge-base', from, head]) || '';
  if (git(['rev-parse', '-q', '--verify', `${head}^2`]) !== null) {
    if (mb && lines(git(['rev-parse', `${head}^@`]) || '').includes(mb)) from = mb;
    else {
      const first = git(['rev-parse', `${head}^1`]);
      from = !mb || onMain(first) ? first : mb;
    }
  } else if (mb) from = mb;
  const changed = git(['diff', '--name-only', from, head]);
  if (changed === null) { console.error(`Could not read the diff between ${from} and ${head}; the checkout may be shallow (use fetch-depth: 0). This is not a missing System list.`); return 1; }
  const added = lines(git(['diff', '--name-only', '--diff-filter=A', from, head]) || '').filter(Boolean);
  const adds = systemAdds(git(['diff', '-U0', from, head]) || '', added);
  if (!adds.length) { console.log('System check passed: nothing added that changes the system.'); return 0; }
  const text = process.env.SPEC_TEXT || process.env.PR_TEXT || '';
  const reads = [readSystemChanges(text)];
  const root = join(dirname(fileURLToPath(import.meta.url)), '..', '..');
  for (const f of specFolders(text, lines(changed))) {
    const p = join(root, 'specs', f, 'spec.md');
    if (existsSync(p)) reads.push(readSystemChanges(readFileSync(p, 'utf8')));
  }
  const v = systemVerdict(reads);
  if (v.ok) { console.log('System check passed: the change says how the system changes.'); return 0; }
  const names = adds.map((a) => `${a.what} (${a.where})`).join(', ');
  console.error(`This change adds ${names}, and ${v.say}. Declare it in the spec under a "System changes" heading, one line each: "Adds Name (Kind): why it is there. Talks to: Name." Or, when the system does not change, add one line to the spec or the pull request body, written exactly so: System: unchanged, <reason>`);
  return 1;
}

if (process.argv[1] && /system-check\.mjs$/.test(process.argv[1].replace(/\\/g, '/'))) process.exitCode = main(process.argv.slice(2));
