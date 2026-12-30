'use strict';
// What makes an open session a coordinator (specs/025-drive-wake, "What makes
// an open session a coordinator"): the acts a session ran, read from its own
// log. Only what it ran counts (a command, a tool it called, a file it wrote);
// what it said or read never does. The sample carries the latest act's one
// word and its time, never the command, the comment or the message.

const fs = require('fs');
const path = require('path');
const claudeCode = require('./claude-code');

/** A comment whose first line starts this way marks work as taken, or gives it back. */
const TAKEN = /^(Taken by |No longer taken)/;
const SHARED = /^(main|master)$/;
const LEAD = /^(if|then|elif|else|do|while|until|!|\{|env|nohup|time|command)$/;

/**
 * The simple commands a shell line runs, as words: quotes are read, a heredoc's
 * text is kept beside its command (never run as commands of its own), and a
 * redirect's file is noted.
 */
function commandsIn(text) {
  const src = String(text || '').replace(/\r\n/g, '\n');
  const out = [];
  let cmd = { words: [], here: [] };
  let word = null;
  let redirect = '';
  const pending = [];
  const put = (c) => { word = (word === null ? '' : word) + c; };
  const endWord = () => {
    if (word === null) return;
    if (redirect === '>') cmd.to = word;
    else if (redirect !== '<') cmd.words.push(word);
    redirect = '';
    word = null;
  };
  const endCommand = () => {
    endWord();
    redirect = '';
    if (cmd.words.length || cmd.here.length) out.push(cmd);
    cmd = { words: [], here: [] };
  };
  for (let i = 0; i < src.length; i++) {
    const c = src[i];
    if (c === "'") {
      const end = src.indexOf("'", i + 1);
      put(src.slice(i + 1, end < 0 ? src.length : end));
      i = end < 0 ? src.length : end;
    } else if (c === '"') {
      put('');
      for (i++; i < src.length && src[i] !== '"'; i++) {
        if (src[i] === '\\' && '"\\$`'.includes(src[i + 1])) i++;
        put(src[i]);
      }
    } else if (c === '\\' && /[\n "';|&$`]/.test(src[i + 1] || '')) {
      i++;
      if (src[i] !== '\n') put(src[i]);
    } else if (c === '<' && src[i + 1] === '<' && src[i + 2] !== '<') {
      const m = src.slice(i).match(/^<<-?[ \t]*(["']?)([A-Za-z_]\w*)\1/);
      if (!m) { put(c); continue; }
      endWord();
      pending.push({ tag: m[2], cmd });
      i += m[0].length - 1;
    } else if (c === '>' || c === '<') {
      if (word !== null && /^\d$/.test(word)) word = null;
      endWord();
      if (src[i + 1] === '>') i++;
      if (src[i + 1] === '&') { i++; while (/[\d-]/.test(src[i + 1] || '')) i++; } else redirect = c;
    } else if (c === '\n') {
      endCommand();
      while (pending.length) {
        const { tag, cmd: owner } = pending.shift();
        const lines = [];
        while (i + 1 < src.length) {
          const end = src.indexOf('\n', i + 1);
          const line = src.slice(i + 1, end < 0 ? src.length : end);
          i = end < 0 ? src.length : end;
          if (line.trim() === tag) break;
          lines.push(line);
        }
        owner.here.push(lines.join('\n'));
        if (!out.includes(owner)) out.push(owner);
      }
    } else if (';|&()'.includes(c)) endCommand();
    else if (c === ' ' || c === '\t') endWord();
    else put(c);
  }
  endCommand();
  return out;
}

const baseName = (p) => String(p || '').split(/[\\/]/).pop();

/** The program a command runs, a shell's script taken for the shell, with the words after it. */
function programOf(words) {
  let i = 0;
  while (i < words.length && (LEAD.test(words[i]) || /^[A-Za-z_]\w*=/.test(words[i]))) i++;
  if (words[i] === 'timeout') for (i++; i < words.length && /^(-|\d)/.test(words[i]);) i++;
  if (/^(sh|bash)$/.test(baseName(words[i]))) {
    for (i++; i < words.length && words[i].startsWith('-'); i++) {
      if (words[i] === '-n') return { name: '', file: '', args: [] };
      if (words[i] === '-c') return { inner: words[i + 1] || '', name: '', file: '', args: [] };
    }
  }
  const file = words[i] || '';
  return { name: baseName(file), file, args: words.slice(i + 1) };
}

const firstLine = (s) => {
  const lines = String(s || '').replace(/^@(?=\r?\n)/, '').split(/\r?\n/).map((l) => l.trim()).filter(Boolean);
  // A body built from a heredoc inside the command: its text starts on the next line.
  return (/^\$\(cat\s+<</.test(lines[0] || '') ? lines[1] : lines[0]) || '';
};

/** The value after any of these flags, "--flag value" or "--flag=value". */
function flag(args, names) {
  const out = [];
  args.forEach((a, i) => {
    if (names.includes(a) && args[i + 1] !== undefined) out.push(args[i + 1]);
    else for (const n of names) if (n.startsWith('--') && a.startsWith(`${n}=`)) out.push(a.slice(n.length + 1));
  });
  return out;
}

/** The first line of a file a command names: as the session wrote it, else as it is on disk now. */
function fileLine(file, ctx) {
  if (file === '-') return firstLine(ctx.here[0]);
  const at = path.resolve(ctx.cwd || '.', file);
  if (ctx.written.has(at)) return ctx.written.get(at);
  try { return firstLine(fs.readFileSync(at, 'utf8').slice(0, 400)); } catch { return ''; }
}

/** The comment bodies a command posts, each by its first line. */
function bodiesOf(args, api, ctx) {
  if (api) {
    return flag(args, ['-f', '--raw-field', '-F', '--field']).filter((v) => v.startsWith('body='))
      .map((v) => (v.startsWith('body=@') ? fileLine(v.slice(6), ctx) : firstLine(v.slice(5))));
  }
  return flag(args, ['--body', '-b']).map(firstLine).concat(flag(args, ['--body-file', '-F']).map((f) => fileLine(f, ctx)));
}

const HOLD = /queue(:|%3a)hold/i;

/** What one command did: acts to note, an issue filed or edited, or an issue claimed. */
function actsOfCommand(command, ctx, note, depth = 0) {
  for (const c of commandsIn(command)) {
    const { name, file, args, inner } = programOf(c.words);
    const here = { ...ctx, here: c.here };
    if (c.to && c.here.length) ctx.written.set(path.resolve(ctx.cwd || '.', c.to), firstLine(c.here[0]));
    if (inner && depth < 2) { actsOfCommand(inner, ctx, note, depth + 1); continue; }
    const drive = /(^|[\\/])drive[\\/]/.test(file);
    const comment = (lines) => { if (lines.some((l) => TAKEN.test(l))) note.act('taken'); };
    if (drive && /^(plan|publish-round|settle-round)\.sh$/.test(name)) note.act('planned');
    else if (drive && name === 'claim.sh' && /^(claim|begin)$/.test(args[1] || '')) note.claimed();
    else if (name === 'merge-queue.sh' && args.some((a) => /^(--drain|--serial|--batch|\d+)$/.test(a))) note.act('released');
    else if (name === 'comment.sh' && /^\d+$/.test(args[0] || '') && args[1]) comment([fileLine(args[1], here)]);
    else if (name === 'issue-open.sh') note.issue('new');
    else if (name === 'gh') ghActs(args, here, note, comment);
  }
}

function ghActs(args, ctx, note, comment) {
  const [kind, verb] = args;
  if (kind === 'issue' || kind === 'pr') {
    if (verb === 'edit' && flag(args, ['--remove-label']).some((v) => HOLD.test(v))) { note.act('released'); return; }
    if (kind !== 'issue') return;
    if (verb === 'create') note.issue('new');
    else if (verb === 'edit') for (const a of args.slice(2)) { if (/^\d+$/.test(a)) note.issue(a); }
    else if (verb === 'comment') comment(bodiesOf(args, false, ctx));
    return;
  }
  if (kind !== 'api') return;
  const url = args.find((a) => /(^|\/)repos\//.test(a)) || '';
  const method = (flag(args, ['-X', '--method'])[0] || (flag(args, ['-f', '-F', '--field', '--raw-field', '--input']).length ? 'POST' : 'GET')).toUpperCase();
  const m = url.match(/\/issues(?:\/(\d+)(\/.*)?)?$/);
  if (!m || method === 'GET') return;
  const [, number, rest = ''] = m;
  if (method === 'DELETE' && /^\/labels\//.test(rest) && HOLD.test(rest)) note.act('released');
  else if (!number) { if (method === 'POST') note.issue('new'); }
  else if (rest === '/comments') comment(bodiesOf(args, true, ctx));
  else if (!rest || /^\/labels/.test(rest)) note.issue(number);
}

/** A tally of one log's acts, fed one entry at a time, in order. */
function tally() {
  const latest = new Map();
  const issues = new Set();
  const agentIssues = new Set();
  const written = new Map();
  let agents = 0;
  let filed = 0;
  let claimed = false;
  let at = NaN;
  const note = {
    act(kind, when = at) { if (!Number.isNaN(when) && !(latest.get(kind) >= when)) latest.set(kind, when); },
    issue(n) {
      issues.add(n === 'new' ? `new ${++filed}` : n);
      if (issues.size >= 2) this.act('issues');
    },
    claimed() { claimed = true; },
  };
  return {
    /** Feed one log entry; issuesIn reads which issues an agent's task names. */
    add(e, issuesIn) {
      const m = e && e.message;
      if (!m || e.type !== 'assistant' || e.isSidechain || !Array.isArray(m.content)) return;
      at = Date.parse(e.timestamp);
      for (const p of m.content) {
        if (!p || p.type !== 'tool_use' || !p.input) continue;
        const input = p.input;
        if (claudeCode.SESSION_TOOLS.test(p.name)) note.act('directed');
        else if (claudeCode.AGENT_TOOLS.test(p.name)) {
          const named = issuesIn([input.description, input.prompt].filter((v) => typeof v === 'string').join('\n'));
          if (!named.length) continue;
          agents++;
          for (const n of named) agentIssues.add(n);
          // Starting one agent is not coordinating: it takes agents, on two different issues.
          if (agents >= 2 && agentIssues.size >= 2) note.act('directed');
        } else if (p.name === claudeCode.WRITE_TOOL && typeof input.file_path === 'string') {
          written.set(path.resolve(e.cwd || '.', input.file_path), firstLine(input.content));
        } else if (typeof input.command === 'string') actsOfCommand(input.command, { cwd: e.cwd, written, here: [] }, note);
      }
    },
    result: () => ({ latest, claimed }),
  };
}

/**
 * Marks a session that managed the work as an open coordinator, with its latest
 * act. Never an agent another session started; a session working an issue of its
 * own only when it planned a round or directed another session. A timed run or
 * the Mote keeps the mark it has.
 */
function mark(s, seen, { agent, own }) {
  if (agent || s.startedWith === 'round' || s.drive || !seen) return;
  const { latest, claimed } = seen.result();
  if (!latest.size) return;
  const working = claimed || own || /issue[-_/]?\d/i.test(`${s.branch || ''} ${(s.worktree && s.worktree.name) || ''}`);
  if (working && !latest.has('planned') && !latest.has('directed')) return;
  // Working an issue of its own, keeping issues up to date is not an act of a coordinator.
  const acts = [...latest].filter(([kind]) => !(working && kind === 'issues')).sort((a, b) => b[1] - a[1]);
  s.drive = 'open';
  s.act = acts[0][0];
  s.actAt = new Date(acts[0][1]).toISOString();
}

/** A session on a branch of its own whose pull request names an issue is working it. */
const ownsIssue = (s, namedInBody) => !SHARED.test(String(s.branch || '').trim()) && namedInBody.length > 0;

module.exports = { commandsIn, tally, mark, ownsIssue };
