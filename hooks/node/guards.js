'use strict';
// Two refusals before a Bash call: a program or archive downloaded onto the builder's computer without their yes, and
// an agent reading the builder's keys (specs/049-secrets-once). One reader for both hooks: run.js calls it, and
// hooks/scripts/block-loose-ends.sh runs this file with the command on standard input.
const { words, splitCommands } = require('./text');

const unquote = (s) => s.replace(/["']/g, '');
const base = (s) => s.replace(/.*[\/\\]/, '').replace(/\.exe$/i, '');
const segments = (command) => splitCommands(command).map((raw) => {
  const [t, n] = words(unquote(raw).trim());
  return t.slice(1, n + 1);
}).filter((s) => s.length);

const FETCHERS = /^(curl|wget|iwr|irm|invoke-webrequest|invoke-restmethod|start-bitstransfer)$/i;
const SHELLS = /^(powershell|pwsh)$/i;
const PROGRAM = /\.(exe|msi|msix|appx|appimage|dmg|pkg|deb|rpm|jar|apk|zip|7z|rar|tar|tgz|tbz2|txz|tar\.(gz|xz|bz2|zst))$/i;
const RELEASE_FILE = /\/releases\/(latest\/)?download\//i;
const NOT_A_PROGRAM = /\.(txt|json|ya?ml|md|sha\d+(sum)?|sig|asc)$/i;
const LOCAL = /^(https?:\/\/)?(localhost|127\.0\.0\.1|\[::1\]|[^/]+\.(localhost|test))(:\d+)?(\/|$)/i;
const SAYS_OUT = /^(-[a-zA-Z]*o|--output|--output-document|-outfile|-destination|-O)$/i;

// What a fetch command would bring down: the address or file name that shows it is a program or an archive, or ''.
function fetched(args) {
  // Asking only for the headers, or throwing the body away, keeps nothing.
  if (args.some((a) => /^(-[a-zA-Z]*I[a-zA-Z]*|--head|--spider)$/.test(a) || /^(\/dev\/null|nul)$/i.test(a))) return '';
  const urls = args.filter((a) => /^(https?:\/\/)?[a-z0-9-]+(\.[a-z0-9-]+)*\.[a-z]{2,}(:\d+)?\//i.test(a) || /^https?:\/\//i.test(a));
  if (urls.length && urls.every((u) => LOCAL.test(u))) return '';
  for (const u of urls) {
    if (LOCAL.test(u)) continue;
    const at = u.replace(/[?#].*$/, '');
    if (PROGRAM.test(at) || (RELEASE_FILE.test(at) && !NOT_A_PROGRAM.test(at))) return at.replace(/.*\//, '');
  }
  for (let i = 0; i < args.length - 1; i++) {
    if (SAYS_OUT.test(args[i]) && PROGRAM.test(args[i + 1])) return base(args[i + 1]) + (/\.exe$/i.test(args[i + 1]) ? '.exe' : '');
  }
  return '';
}

function downloadReason(command) {
  if (command.includes('DOWNLOAD_OK=1')) return '';
  for (const s of segments(command)) {
    const first = base(s[0]);
    if (first === 'gh' && s[1] === 'release' && s[2] === 'download') return 'gh release download';
    let at = FETCHERS.test(first) ? 0 : -1;
    if (SHELLS.test(first)) at = s.findIndex((a) => FETCHERS.test(a));
    if (at < 0) continue;
    const got = fetched(s.slice(at + 1));
    if (got) return base(s[at]) + ' ' + got;
  }
  return '';
}

const PRINTERS = /^(cat|tac|less|more|head|tail|bat|nl|type|gc|get-content|strings|xxd|od|base64)$/i;
// These take a pattern or a script first, so their first plain word is not a file.
const SEARCHERS = /^(grep|egrep|fgrep|rg|findstr|select-string|sls|sed|awk)$/i;
const KEYS_FILE = /^\.env(\.[A-Za-z0-9_-]+)*$/i;
const EXAMPLE = /\.(example|sample|template|dist|defaults)$/i;

function readsKeys(s) {
  const first = base(s[0]);
  const searching = SEARCHERS.test(first);
  if (!searching && !PRINTERS.test(first)) return '';
  const args = s.slice(1);
  // A search that answers only yes, no or a count shows no value, and an edit in place prints nothing.
  if (/^(grep|egrep|fgrep|rg)$/i.test(first) && args.some((a) => /^-[a-zA-Z]*[qcl][a-zA-Z]*$|^--(quiet|count|files-with-matches)$/.test(a))) return '';
  if (first === 'sed' && args.some((a) => /^-[a-zA-Z]*i|^--in-place/.test(a))) return '';
  let pattern = searching && !args.some((a) => /^(-e|--regexp(=.*)?|-pattern)$/i.test(a));
  for (let i = 0; i < args.length; i++) {
    const a = args[i];
    // What is written to is not read.
    if (/^\d?>>?$/.test(a)) { i++; continue; }
    if (/^\d?>/.test(a) || a.startsWith('-')) continue;
    if (pattern) { pattern = false; continue; }
    const name = a.replace(/^</, '').replace(/.*[\/\\]/, '');
    if (KEYS_FILE.test(name) && !EXAMPLE.test(name)) return first + ' ' + name;
  }
  return '';
}

function keysReason(command) {
  for (const s of segments(command)) {
    const hit = readsKeys(s);
    if (hit) return hit;
    if (s.some((a) => FETCHERS.test(base(a))) && s.some((a) => /(127\.0\.0\.1|localhost):\d+\/[0-9a-f]{32}\b/i.test(a))) return 'a request to the keys page';
  }
  return '';
}

/** The words that refuse the command, or '' to let it through. */
function refusal(command) {
  const keys = keysReason(command);
  if (keys) {
    return 'Blocked `' + keys + '` because an agent is not shown the builder\'s keys, and does not press the button that saves them. Read the names from `.env.example`; where a value is missing, ask the builder to add it on the keys page (`sipnship keys`).';
  }
  const got = downloadReason(command);
  if (got) {
    return 'Blocked `' + got + '` because it downloads a program or archive onto this computer, and the builder has not said yes. Stop and say which program, from where and why; do not get it another way. Only after the builder has said yes to this download, run it again with DOWNLOAD_OK=1 in front, and name it in your report.';
  }
  return '';
}

module.exports = { refusal, downloadReason, keysReason };

if (require.main === module) {
  const words_ = refusal(require('fs').readFileSync(0, 'utf8'));
  if (words_) { process.stderr.write(words_ + '\n'); process.exitCode = 2; }
}
