'use strict';
// Hermes sessions for the session sample (specs/037-any-agent, "Agents on this
// project"): read from Hermes' own session record, in the same shape the Claude
// Code sample uses, naming the runtime. The record is opened read only; nothing
// is started and nothing is sent to Hermes. What the record does not carry is
// left out, never guessed: a session with no token counts has none here, and the
// cost Hermes only estimates is not reported as spend.

const fs = require('fs');
const os = require('os');
const path = require('path');
const { lastLine, fullLine, issuesInBranch } = require('./sessions');

const RUNTIME = 'Hermes';
const RECENT_MS = 2 * 60 * 60 * 1000;

/** Hermes' own folder: HERMES_HOME when set, else where it installs on this system. */
function hermesHome(env = process.env) {
  if (env.HERMES_HOME) return env.HERMES_HOME;
  if (process.platform === 'win32') return path.join(env.LOCALAPPDATA || path.join(os.homedir(), 'AppData', 'Local'), 'hermes');
  return path.join(os.homedir(), '.hermes');
}

const norm = (p) => String(p || '').replace(/\\/g, '/').replace(/\/+$/, '').toLowerCase();
/** The worktree a working folder is, or is inside; undefined when it is none of them. */
function treeOf(cwd, trees) {
  const c = norm(cwd);
  if (!c) return undefined;
  return trees.filter((t) => norm(t) && (c === norm(t) || c.startsWith(norm(t) + '/'))).sort((a, b) => b.length - a.length)[0];
}
const iso = (sec) => (Number.isFinite(sec) && sec > 0 ? new Date(sec * 1000).toISOString() : undefined);
const count = (n) => (Number.isFinite(Number(n)) && Number(n) > 0 ? Math.round(Number(n)) : 0);

/** One row of Hermes' sessions table (and its last reply) as a session of the sample. */
function toSession(row, lastReply, tree) {
  const started = iso(row.started_at);
  if (!started) return undefined;
  const s = { session: String(row.id), runtime: RUNTIME, started };
  if (row.title) s.title = String(row.title).slice(0, 120);
  if (row.model) s.model = String(row.model);
  if (row.billing_provider) s.provider = String(row.billing_provider).slice(0, 60);
  // Hermes only estimates a cost; it is passed on as an estimate, never as spend.
  const est = Number(row.estimated_cost_usd);
  if (Number.isFinite(est) && est > 0) s.estimatedCost = est;
  if (row.git_branch) {
    s.branch = String(row.git_branch);
    const issues = issuesInBranch(s.branch);
    if (issues.length) s.issues = issues;
  }
  const folder = String(row.cwd || tree);
  s.worktree = { name: path.basename(folder.replace(/\\/g, '/')), path: folder };
  s.lastActiveAt = iso(row.last_activity_at) || iso(row.ended_at) || started;
  if (row.ended_at) s.endedAt = iso(row.ended_at);
  const tIn = count(row.input_tokens) + count(row.cache_write_tokens);
  const tCached = count(row.cache_read_tokens);
  const tOut = count(row.output_tokens);
  if (tIn + tCached + tOut > 0) Object.assign(s, { tokens: tIn + tCached + tOut, tokensIn: tIn, tokensCached: tCached, tokensOut: tOut });
  const line = lastLine(lastReply);
  if (line) s.lastLine = line;
  const full = fullLine(lastReply);
  if (full) s.fullLine = full;
  return s;
}

/**
 * The Hermes sessions of this repository's worktrees active in the last two hours, newest
 * first. Nothing when Hermes is not installed, its record cannot be read, or this Node has no
 * built in database reader: no Hermes session is then shown, and Claude Code's still are.
 */
function readHermesSessions({ worktrees = [], dbFile, now = Date.now(), limit = 20 } = {}) {
  const file = dbFile || path.join(hermesHome(), 'state.db');
  if (!worktrees.length || !fs.existsSync(file)) return [];
  let db;
  try {
    const { DatabaseSync } = require('node:sqlite');
    db = new DatabaseSync(file, { readOnly: true });
    const since = (now - RECENT_MS) / 1000;
    const rows = db.prepare('SELECT * FROM sessions WHERE COALESCE(last_activity_at, ended_at, started_at) >= ? ORDER BY COALESCE(last_activity_at, ended_at, started_at) DESC LIMIT 200').all(since);
    const reply = db.prepare("SELECT content FROM messages WHERE session_id = ? AND role = 'assistant' AND active = 1 AND content IS NOT NULL AND content != '' ORDER BY timestamp DESC LIMIT 1");
    const out = [];
    for (const row of rows) {
      const tree = treeOf(row.cwd, worktrees);
      if (!tree) continue;
      let text = '';
      try { const r = reply.get(row.id); text = r && typeof r.content === 'string' ? r.content : ''; } catch { /* no reply read */ }
      const s = toSession(row, text, tree);
      if (s) out.push(s);
      if (out.length >= limit) break;
    }
    return out;
  } catch {
    return [];
  } finally {
    try { if (db) db.close(); } catch { /* closed */ }
  }
}

/** The same sessions for the sample's sort: each with its last activity as _at, which the sample drops before sending. */
const withTime = (opts) => readHermesSessions(opts).map((h) => ({ ...h, _at: Date.parse(h.lastActiveAt) }));

module.exports = { withTime, readHermesSessions, toSession, treeOf, hermesHome, RUNTIME };
