#!/usr/bin/env node
'use strict';
// Clears, from the Temp folder, what SipNShip's own tools left there before they learned to remove it.
// It removes only entries whose names those tools make, only ones nothing has written to for two days,
// and never through a link. A pass is small: it stops at a number of entries or a few seconds, whichever
// comes first, and the next pass goes on. The session brief starts one in the background.
//
//   node clear-temp.js                       one bounded pass over this account's Temp folder
//   node clear-temp.js --folder DIR --all    everything due in DIR (the administrator step)
//   --dry-run  count only, remove nothing

const fs = require('fs');
const os = require('os');
const path = require('path');

const DAY = 86400 * 1000;
const UNTOUCHED = 2 * DAY;
const PASS = { max: 1000, ms: 10000, every: 600 * 1000 };
const TREE_LIMIT = 20000; // a folder too large to check all of is left alone

// What mktemp and mkdtemp add: six letters and digits. A real one nearly always holds a capital or a digit,
// which a word such as "rounds" or "plugin" does not, so a folder a tool keeps under a like name is never matched.
const MADE = '(?=[A-Za-z0-9]{0,5}[A-Z0-9])[A-Za-z0-9]{6}';
const FOLDERS = new RegExp('^(?:(?:bn|wc|pc|job-run|join-all|exemption|watchdog|wd-card|ja-home|local-models|mcp-board'
  + '|gate-(?:bin|log|name|proj|reuse)|console-(?:home|other|port|sipnship))-'
  + '|(?:sns|sipnship-(?:run|proof|ask|names|names-state|round|note|home|working))-(?:[a-z]+-)*'
  + '|sipnship-'
  + '|(?:checks-local|rules)\\.)' + MADE + '$');
const FILES = new RegExp('^(?:report-green|hot)\\.' + MADE + '$');
// The name our scripts give any temporary file or folder.
const OWN = new RegExp('^sipnship\\.' + MADE + '(?:\\.err)?$');
// mktemp's own default name is not only ours, though earlier versions of our scripts used it (they name their
// own "sipnship." now). One is taken only when nothing of anyone's can be lost with it (empty), or when it holds
// what those scripts saved there: the input a hook was handed, or the drive's rows of open pull requests.
const PLAIN = /^tmp\.[A-Za-z0-9]{10}(?:\.err)?$/;
const PLAN_ROW = /^pr\t\d+\t[^\t\n]*\t(?:green|red|pending)\t/;

function ours(file) {
  const buf = Buffer.alloc(4096);
  const fd = fs.openSync(file, 'r');
  try {
    const head = buf.toString('utf8', 0, fs.readSync(fd, buf, 0, buf.length, 0));
    return (head.startsWith('{') && head.includes('"hook_event_name"')) || PLAN_ROW.test(head);
  } finally { fs.closeSync(fd); }
}

// Everything under dir, deepest first, or null when anything there is new, is a link, or there is too much of it.
function oldTree(dir, cutoff) {
  const found = [];
  const open = [dir];
  while (open.length) {
    const at = open.pop();
    for (const name of fs.readdirSync(at)) {
      const file = path.join(at, name);
      const s = fs.lstatSync(file);
      if (s.isSymbolicLink() || s.mtimeMs > cutoff || found.length >= TREE_LIMIT) return null;
      found.push({ file, dir: s.isDirectory() });
      if (s.isDirectory()) open.push(file);
    }
  }
  return found.reverse();
}

// The entries to remove for one name in the folder, or null to leave it alone.
function due(folder, name, now) {
  const kind = OWN.test(name) ? 'own' : FOLDERS.test(name) ? 'folder' : FILES.test(name) ? 'file' : PLAIN.test(name) ? 'plain' : '';
  if (!kind) return null;
  const file = path.join(folder, name);
  const cutoff = now - UNTOUCHED;
  const s = fs.lstatSync(file);
  if (s.isSymbolicLink() || s.mtimeMs > cutoff) return null;
  if (s.isDirectory()) {
    if (kind === 'file') return null;
    const under = oldTree(file, cutoff);
    if (!under || (kind === 'plain' && under.length)) return null;
    return [...under, { file, dir: true }];
  }
  if (!s.isFile() || kind === 'folder') return null;
  if (kind === 'plain' && s.size && !ours(file)) return null;
  return [{ file, dir: false }];
}

function take({ file, dir }) {
  const go = () => (dir ? fs.rmdirSync(file) : fs.unlinkSync(file));
  try { go(); } catch (e) {
    if (e.code !== 'EPERM' && e.code !== 'EACCES') throw e;
    fs.chmodSync(file, 0o666); // git keeps some of its files read-only
    go();
  }
}

// One pass. Returns how many entries of the folder went.
function clearPass(folder, { max = PASS.max, ms = PASS.ms, now = Date.now(), dryRun = false } = {}) {
  const end = Date.now() + ms;
  let cleared = 0;
  let handle;
  try { handle = fs.opendirSync(folder); } catch { return 0; }
  try {
    let entry;
    while (cleared < max && Date.now() < end && (entry = handle.readSync())) {
      try {
        const list = due(folder, entry.name, now);
        if (!list) continue;
        if (!dryRun) list.forEach(take);
        cleared += 1;
      } catch { /* held open, gone already, or not ours to remove: left for another time */ }
    }
  } finally { handle.closeSync(); }
  return cleared;
}

// The count, kept where the machine's health is read from: the day's total, as one plain sentence.
function record(home, cleared, now = Date.now()) {
  if (!cleared) return;
  const dir = path.join(home, 'runner-watch');
  fs.mkdirSync(dir, { recursive: true });
  const log = path.join(dir, 'temp-cleared.tsv');
  let rows = [];
  try { rows = fs.readFileSync(log, 'utf8').split('\n').filter(Boolean).map((l) => l.split('\t').map(Number)); } catch { /* the first */ }
  const at = Math.floor(now / 1000);
  rows = [...rows.filter(([t]) => at - t < DAY / 1000), [at, cleared]];
  fs.writeFileSync(log, rows.map((r) => r.join('\t')).join('\n') + '\n');
  const total = rows.reduce((n, r) => n + r[1], 0);
  const what = total === 1 ? '1 old temporary file or folder' : `${total.toLocaleString('en-US')} old temporary files and folders`;
  fs.writeFileSync(path.join(dir, 'temp-said.txt'), `${at}\tCleared ${what} that SipNShip's tools had left, in the last day.\n`);
}

// Whether a pass is due: at most one each ten minutes, however many sessions start.
function claimPass(home, now = Date.now()) {
  const dir = path.join(home, 'runner-watch');
  const stamp = path.join(dir, 'temp-pass');
  try { if (now - fs.statSync(stamp).mtimeMs < PASS.every) return false; } catch { /* never run */ }
  fs.mkdirSync(dir, { recursive: true });
  fs.writeFileSync(stamp, '');
  return true;
}

function main(argv) {
  const arg = (flag) => { const i = argv.indexOf(flag); return i >= 0 ? argv[i + 1] : ''; };
  const home = process.env.SIPNSHIP_HOME || path.join(os.homedir(), '.sipnship');
  const folder = arg('--folder') || os.tmpdir();
  const all = argv.includes('--all');
  const dryRun = argv.includes('--dry-run');
  if (!all && !dryRun && !claimPass(home)) return;
  const cleared = clearPass(folder, { dryRun, ...(all ? { max: Infinity, ms: Infinity } : {}) });
  if (!dryRun) record(home, cleared);
  if (all) console.log(`${dryRun ? 'Would clear' : 'Cleared'} ${cleared.toLocaleString('en-US')} old temporary files and folders in ${folder}.`);
}

if (require.main === module) main(process.argv.slice(2));

module.exports = { clearPass, record, claimPass };
