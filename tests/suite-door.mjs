// suite-door.mjs: which blocks run in the machine's Linux and which the usual way (specs/046, step 3, #6838). The
// Linux itself is asked and fed by shell (tests/linux-door.sh: door_place and door_try); the choice is made here.
// The usual way is the judge: a block that passes in Linux is passed; a block that fails there, or cannot run there,
// is run again the usual way, and that run is the block's result.
//   node suite-door.mjs ROOT block|part FAIL_FAST(yes|no) NAME...
//     for tests; the usual way is "sh tests/run.sh --block NAME" in ROOT.
import { spawnSync } from 'node:child_process';
import { mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { blockScript } from './suite-script.mjs';
import { suiteText } from './suite-text.mjs';

const library = join(dirname(fileURLToPath(import.meta.url)), 'linux-door.sh');

// Whether the machine has a Linux the door can use. door_place says its own line, and what it decided is kept in the
// environment for every run this one starts.
export const doorPlace = (env = process.env) => {
  const asked =
    '. "$1"; door_place; printf \'\\n@@%s\\n%s\\n%s\\n%s\' "$?" "${SIPNSHIP_DOOR_DISTRO+set}" "${SIPNSHIP_DOOR_DISTRO:-}" "${SIPNSHIP_DOOR_NODE:-}"';
  const ran = spawnSync('sh', ['-c', asked, 'sh', library], { stdio: ['inherit', 'pipe', 'inherit'], encoding: 'utf8' });
  const out = ran.stdout || '';
  const at = out.lastIndexOf('\n@@');
  if (at < 0) return false;
  process.stdout.write(out.slice(0, at));
  const [status, set, distro, node] = out.slice(at + 3).split('\n');
  if (set === 'set') env.SIPNSHIP_DOOR_DISTRO = distro;
  if (node) env.SIPNSHIP_DOOR_NODE = node;
  return status === '0';
};

const read = (file) => {
  try {
    return readFileSync(file, 'utf8');
  } catch {
    return null;
  }
};

const word = /\b(node|npx)\b/;

// Whether the block's own text, or a file it sources from ROOT/tests, names node (a plain word search: a block that
// only mentions node in a comment loses nothing but time). The prelude every block carries is not the block's own.
const namesNode = (root, suite, name) => {
  const script = blockScript(suite, name);
  const from = script.findIndex((line) => line.startsWith('section '));
  const own = from < 0 ? [] : script.slice(from);
  if (own.some((line) => word.test(line) || /\.(mjs|cjs)\b/.test(line))) return true;
  return own.some((line) => {
    const file = /^\s*\. "\$root\/tests\/([^"]*)"/.exec(line)?.[1];
    return Boolean(file) && word.test(read(join(root, 'tests', file)) || '');
  });
};

const summary = /^(\d+) passed, (\d+) failed/;
const passes = (log) => log !== null && log.split('\n').some((line) => summary.test(line));
const fails = (log) => (log || '').split('\n').filter((line) => line.startsWith('FAIL '));

// Why a block's run in Linux does not count, in a few words.
const doorWhy = (log) => {
  if (log === null) return 'it did not run there';
  const noNode = /node: .*not found/.test(log);
  if (!passes(log)) return noNode ? 'that Linux has no Node' : 'it could not finish there';
  return noNode ? 'that Linux has no Node' : `${fails(log).length} checks differ there`;
};

// A path in the form the shell and its tar read: a drive's colon would name another machine.
const shellPath = (path) =>
  process.platform === 'win32'
    ? path.replace(/\\/g, '/').replace(/^([A-Za-z]):/, (_, d) => `/${d.toLowerCase()}`)
    : path;

// Run the blocks, in Linux first. kind is "block" (one block; its output and exit code are the block's own) or "part"
// (one summary for all). usual(name) runs one block the usual way: { status, out }. 98, having run nothing, when the
// Linux could not be used at all, so the caller runs it all the usual way.
export const runBlocks = (root, kind, names, failFast, usual, env = process.env) => {
  const dir = mkdtempSync(join(env.TMPDIR || tmpdir(), 'door-'));
  const file = (index, ext) => join(dir, `${index + 1}.${ext}`);
  // A block that names node is not tried in a Linux without it: a pass there would step its own checks aside, and a
  // pass is never a weaker pass.
  const suite = env.SIPNSHIP_DOOR_NODE === 'yes' ? null : suiteText(join(root, 'tests', 'run.sh')).lines;
  const noNode = names.map((name) => suite !== null && namesNode(root, suite, name));
  const tried = names.flatMap((name, index) => (noNode[index] ? [] : [`${index + 1} ${name}\n`]));
  writeFileSync(join(dir, 'names'), tried.join(''));
  if (tried.length) {
    const args = ['-c', '. "$1"; shift; door_try "$@"', 'sh', library, root, shellPath(dir), String(tried.length)];
    if (spawnSync('sh', args, { stdio: 'inherit' }).status !== 0) {
      process.stdout.write('tests: the Linux here could not run these blocks; the usual way runs them\n');
      return 98;
    }
  }
  const began = Date.now();
  const sum = { ran: 0, usual: 0, pass: 0, fail: 0, rc: 0, whys: new Map() };
  for (const [index, name] of names.entries()) {
    sum.ran += 1;
    const log = read(file(index, 'log'));
    let out;
    let status = 0;
    if (read(file(index, 'rc'))?.trim() === '0' && passes(log)) {
      out = `tests: "${name}" ran in Linux (${env.SIPNSHIP_DOOR_DISTRO})\n${log}`;
    } else {
      sum.usual += 1;
      const why = noNode[index] ? 'that Linux has no Node' : doorWhy(log);
      sum.whys.set(why, (sum.whys.get(why) || 0) + 1);
      out = `tests: "${name}" runs the usual way (${why})\n`;
      // A difference is shown, never hidden: the first checks that failed there, set apart from the block's own result.
      for (const line of fails(log).slice(0, 5)) out += `${line.replace(/^FAIL {2}/, 'tests:   differs in Linux: ')}\n`;
      const ran = usual(name);
      out += ran.out;
      status = ran.status;
    }
    if (kind === 'block') {
      process.stdout.write(out);
      return status;
    }
    // A part: each block's own summary becomes part of one.
    const kept = out.replace(/\n$/, '').split('\n');
    const own = summary.exec(kept.filter((line) => summary.test(line)).pop() || '');
    sum.pass += Number(own?.[1] || 0);
    sum.fail += Number(own?.[2] || 0);
    for (const line of kept) {
      if (!/^total {2}\d+s over /.test(line) && !summary.test(line)) process.stdout.write(`${line}\n`);
    }
    if (status !== 0) {
      sum.rc = 1;
      if (failFast === 'yes') break;
    }
  }
  const whys = [...sum.whys].map(([why, count]) => (count > 1 ? `${why} (x${count})` : why)).join('; ');
  process.stdout.write(`\ntests: ${sum.usual} of ${names.length} blocks ran the usual way${whys ? ` (${whys})` : ''}\n`);
  process.stdout.write(`\ntotal  ${Math.floor((Date.now() - began) / 1000)}s over ${sum.ran} blocks\n`);
  const early = sum.rc && failFast === 'yes' ? ' (stopped early)' : '';
  process.stdout.write(`\n${sum.pass} passed, ${sum.fail} failed${early}\n`);
  return sum.rc;
};

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const [root, kind, failFast, ...names] = process.argv.slice(2);
  const usual = (name) => {
    const options = { cwd: root, stdio: ['inherit', 'pipe', 'inherit'], encoding: 'utf8' };
    const ran = spawnSync('sh', ['tests/run.sh', '--block', name], options);
    return { status: ran.status ?? 1, out: ran.stdout || '' };
  };
  let rc = doorPlace() ? runBlocks(root, kind, names, failFast, usual) : 98;
  if (rc === 98) {
    const ran = usual(names[0]);
    process.stdout.write(ran.out);
    rc = ran.status;
  }
  process.exitCode = rc;
}
