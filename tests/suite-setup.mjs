// suite-setup.mjs: two pieces of the run-wide setup tests/run.sh did with find, a loop and two long cats, in one Node
// program (#6752, specs/046 step 2). Paths are given plain so that Git Bash turns them into paths Node can open.
//   node suite-setup.mjs clear-old DIR
//       remove each folder directly under DIR called run-* that was last changed more than a day ago (find -mtime +0)
//   node suite-setup.mjs clean-root DIR
//       remove DIR when it is one run's own root (.scratch/tests-tmp/run-*, a real folder, nothing deeper); else nothing
//   node suite-setup.mjs merge ROOT QUEUE_OUT BATCH_OUT
//       write the queue's libraries and main script, in sourcing order, to QUEUE_OUT, and the batch library and every
//       queue/rules-*.sh to BATCH_OUT
import { existsSync, lstatSync, readdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { pathToFileURL } from 'node:url';

// The queue's files under templates/scripts/ci/, in the order a function is defined before its call.
export const QUEUE_ORDER = [
  'state', 'rate-lib', 'answer', 'requests', 'rush', 'runs', 'quiet-main', 'choose', 'held', 'batch-held', 'rerun',
  'rescue', 'serial', 'checkout', 'batch', 'tc-cache', 'deploy', 'attention', 'wait', 'passed', 'lone',
].map((name) => `queue/${name}.sh`).concat('merge-queue.sh');

// Remove the old run folders under dir; returns the names removed. A link is never followed or removed.
export const clearOld = (dir, now = Date.now()) => {
  if (!existsSync(dir)) return [];
  const removed = [];
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    if (!entry.isDirectory() || !/^run-/.test(entry.name)) continue;
    const path = join(dir, entry.name);
    const st = lstatSync(path);
    if (st.isSymbolicLink() || now - st.mtimeMs < 86400000) continue;
    rmSync(path, { recursive: true, force: true });
    removed.push(entry.name);
  }
  return removed;
};

// Remove a run's own root, and only that: a path ending .scratch/tests-tmp/run-NAME, a real folder, not a link.
export const cleanRoot = (dir) => {
  if (!dir || !/(^|\/)\.scratch\/tests-tmp\/run-[^/]+$/.test(dir.replace(/\\/g, '/'))) return false;
  if (!existsSync(dir) || lstatSync(dir).isSymbolicLink() || !lstatSync(dir).isDirectory()) return false;
  rmSync(dir, { recursive: true, force: true });
  return true;
};

// The two merged texts: the queue in sourcing order, and the batch library with the rules files (sorted by name).
export const mergeQueue = (root) => {
  const ci = join(root, 'templates', 'scripts', 'ci');
  const read = (file) => readFileSync(join(ci, file), 'utf8');
  const rules = readdirSync(join(ci, 'queue')).filter((f) => /^rules-.*\.sh$/.test(f)).sort();
  return {
    queue: QUEUE_ORDER.map(read).join(''),
    batch: [read('batch-lib.sh'), ...rules.map((f) => read(`queue/${f}`))].join(''),
  };
};

if (import.meta.url === pathToFileURL(process.argv[1]).href) {
  const [mode, a, b, c] = process.argv.slice(2);
  if (mode === 'clear-old' && a) clearOld(a);
  else if (mode === 'clean-root' && a) cleanRoot(a);
  else if (mode === 'merge' && a && b && c) {
    const out = mergeQueue(a);
    writeFileSync(b, out.queue);
    writeFileSync(c, out.batch);
  } else {
    process.stderr.write('suite-setup.mjs: clear-old DIR | clean-root DIR | merge ROOT QUEUE_OUT BATCH_OUT\n');
    process.exit(2);
  }
}
