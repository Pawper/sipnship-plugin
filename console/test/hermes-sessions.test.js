'use strict';
require('./own-temp');
// A Hermes agent's work is in the sample beside Claude Code's, naming Hermes, read from
// Hermes' own record with nothing started. Fixtures are Maya's rooftop-garden app.
const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const os = require('os');
const path = require('path');
const sessions = require('../sessions');
const hermes = require('../hermes-sessions');
const { freshLog } = require('./fresh-log');

let DatabaseSync;
try { ({ DatabaseSync } = require('node:sqlite')); } catch { /* no database reader on this Node */ }
const skip = DatabaseSync ? false : 'this Node has no built in database reader';

const NOW = Date.parse('2026-12-10T12:00:00Z');
const sec = (iso) => Date.parse(iso) / 1000;

function record() {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'sns-hermes-'));
  const file = path.join(dir, 'state.db');
  const db = new DatabaseSync(file);
  db.exec(`CREATE TABLE sessions (id TEXT PRIMARY KEY, model TEXT, started_at REAL, ended_at REAL, cwd TEXT, git_branch TEXT, title TEXT,
    input_tokens INTEGER DEFAULT 0, output_tokens INTEGER DEFAULT 0, cache_read_tokens INTEGER DEFAULT 0, cache_write_tokens INTEGER DEFAULT 0,
    estimated_cost_usd REAL, last_activity_at REAL);
    CREATE TABLE messages (id INTEGER PRIMARY KEY AUTOINCREMENT, session_id TEXT, role TEXT, content TEXT, timestamp REAL, active INTEGER NOT NULL DEFAULT 1);`);
  const add = db.prepare('INSERT INTO sessions (id, model, started_at, cwd, git_branch, title, input_tokens, output_tokens, estimated_cost_usd, last_activity_at) VALUES (?,?,?,?,?,?,?,?,?,?)');
  add.run('h-watering', 'deepseek/deepseek-v4-pro', sec('2026-12-10T11:10:00Z'), '/work/rooftop-garden-issue-214', 'issue-214-watering', 'Add the watering reminder', 1200, 300, 0.02, sec('2026-12-10T11:50:00Z'));
  add.run('h-bare', 'local/llama', sec('2026-12-10T11:30:00Z'), '/work/rooftop-garden', null, null, 0, 0, null, sec('2026-12-10T11:40:00Z'));
  add.run('h-old', 'deepseek/deepseek-v4-pro', sec('2026-12-10T05:00:00Z'), '/work/rooftop-garden', null, null, 5, 5, null, sec('2026-12-10T06:00:00Z'));
  add.run('h-elsewhere', 'deepseek/deepseek-v4-pro', sec('2026-12-10T11:30:00Z'), '/work/other-app', null, null, 5, 5, null, sec('2026-12-10T11:40:00Z'));
  db.prepare("INSERT INTO messages (session_id, role, content, timestamp) VALUES ('h-watering','assistant','Watering reminder is in; tests pass.', ?)").run(sec('2026-12-10T11:50:00Z'));
  db.close();
  return file;
}

test('a Hermes session names Hermes, its model and branch, and the issue its branch names', { skip }, () => {
  const out = hermes.readHermesSessions({ worktrees: ['/work/rooftop-garden', '/work/rooftop-garden-issue-214'], dbFile: record(), now: NOW });
  const s = out.find((x) => x.session === 'h-watering');
  assert.strictEqual(s.runtime, 'Hermes');
  assert.strictEqual(s.model, 'deepseek/deepseek-v4-pro');
  assert.deepStrictEqual(s.issues, [214]);
  assert.strictEqual(s.title, 'Add the watering reminder');
  assert.strictEqual(s.lastLine, 'Watering reminder is in; tests pass.');
  assert.deepStrictEqual([s.tokens, s.tokensIn, s.tokensOut], [1500, 1200, 300]);
});

test('a Hermes session names its provider and passes its estimate on as an estimate, never as spend', { skip }, () => {
  const file = path.join(fs.mkdtempSync(path.join(os.tmpdir(), 'sns-hermes-')), 'state.db');
  const db = new DatabaseSync(file);
  db.exec('CREATE TABLE sessions (id TEXT PRIMARY KEY, model TEXT, billing_provider TEXT, started_at REAL, ended_at REAL, cwd TEXT, git_branch TEXT, title TEXT, input_tokens INTEGER, output_tokens INTEGER, estimated_cost_usd REAL, last_activity_at REAL); CREATE TABLE messages (id INTEGER PRIMARY KEY, session_id TEXT, role TEXT, content TEXT, timestamp REAL, active INTEGER DEFAULT 1);');
  db.prepare('INSERT INTO sessions (id, model, billing_provider, started_at, cwd, estimated_cost_usd, last_activity_at) VALUES (?,?,?,?,?,?,?)').run('h-1', 'deepseek/deepseek-v4-pro', 'openrouter', sec('2026-12-10T11:10:00Z'), '/work/rooftop-garden', 0.02, sec('2026-12-10T11:50:00Z'));
  db.close();
  const [s] = hermes.readHermesSessions({ worktrees: ['/work/rooftop-garden'], dbFile: file, now: NOW });
  assert.strictEqual(s.provider, 'openrouter');
  assert.strictEqual(s.estimatedCost, 0.02);
  assert.ok(!('spend' in s));
});

test('what Hermes does not record is left out: no tokens, no branch, and an estimated cost is never spend', { skip }, () => {
  const out = hermes.readHermesSessions({ worktrees: ['/work/rooftop-garden'], dbFile: record(), now: NOW });
  const bare = out.find((x) => x.session === 'h-bare');
  for (const k of ['tokens', 'tokensIn', 'tokensOut', 'branch', 'issues', 'title', 'spend', 'effort']) assert.ok(!(k in bare), k);
  const w = hermes.readHermesSessions({ worktrees: ['/work/rooftop-garden-issue-214'], dbFile: record(), now: NOW })[0];
  assert.ok(!('spend' in w));
});

test('only this repository\'s worktrees and only the last two hours', { skip }, () => {
  const out = hermes.readHermesSessions({ worktrees: ['/work/rooftop-garden'], dbFile: record(), now: NOW });
  assert.deepStrictEqual(out.map((x) => x.session).sort(), ['h-bare']);
});

test('no record, or an unreadable one: no sessions and no error', () => {
  assert.deepStrictEqual(hermes.readHermesSessions({ worktrees: ['/w'], dbFile: path.join(os.tmpdir(), 'sns-none', 'state.db') }), []);
  const junk = path.join(fs.mkdtempSync(path.join(os.tmpdir(), 'sns-hermes-')), 'state.db');
  fs.writeFileSync(junk, 'not a database');
  assert.deepStrictEqual(hermes.readHermesSessions({ worktrees: ['/w'], dbFile: junk, now: NOW }), []);
});

test('a project running both lists both, each naming its own agent', { skip }, () => {
  const home = fs.mkdtempSync(path.join(os.tmpdir(), 'sns-both-'));
  const sub = path.join(home, sessions.logFolder('/work/rooftop-garden'));
  fs.mkdirSync(sub, { recursive: true });
  freshLog(path.join(__dirname, '..', '..', 'tests', 'fixtures', 'sessions', 'effort-session.jsonl'), path.join(sub, 'c1.jsonl'));
  const file = path.join(home, 'state.db');
  const db = new DatabaseSync(file);
  db.exec('CREATE TABLE sessions (id TEXT PRIMARY KEY, model TEXT, started_at REAL, ended_at REAL, cwd TEXT, git_branch TEXT, title TEXT, input_tokens INTEGER, output_tokens INTEGER, cache_read_tokens INTEGER, cache_write_tokens INTEGER, last_activity_at REAL); CREATE TABLE messages (id INTEGER PRIMARY KEY, session_id TEXT, role TEXT, content TEXT, timestamp REAL, active INTEGER DEFAULT 1);');
  const t = Date.now() / 1000;
  db.prepare("INSERT INTO sessions (id, model, started_at, cwd, last_activity_at) VALUES ('h1', 'deepseek/deepseek-v4-pro', ?, '/work/rooftop-garden', ?)").run(t - 600, t - 60);
  db.close();
  const out = sessions.readSessions({ root: home, logsDir: home, worktrees: ['/work/rooftop-garden'], endedFile: path.join(home, 'none.tsv'), hermesDb: file });
  assert.deepStrictEqual(out.map((s) => s.runtime).sort(), ['Claude Code', 'Hermes']);
});

test('a session from a round, in its own record and its own work copy, shows beside the builder\'s', { skip }, () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'sns-rounds-'));
  const file = path.join(dir, 'state.db');
  const db = new DatabaseSync(file);
  db.exec(`CREATE TABLE sessions (id TEXT PRIMARY KEY, model TEXT, started_at REAL, ended_at REAL, cwd TEXT, git_branch TEXT, title TEXT, last_activity_at REAL);
    CREATE TABLE messages (id INTEGER PRIMARY KEY AUTOINCREMENT, session_id TEXT, role TEXT, content TEXT, timestamp REAL, active INTEGER NOT NULL DEFAULT 1);`);
  const add = db.prepare('INSERT INTO sessions (id, model, started_at, cwd, last_activity_at) VALUES (?,?,?,?,?)');
  add.run('r-copy', 'glm-5.3', sec('2026-12-10T11:20:00Z'), '/work/worktrees/rooftop-garden/hermes-214-abc', sec('2026-12-10T11:55:00Z'));
  add.run('r-other', 'glm-5.3', sec('2026-12-10T11:20:00Z'), '/work/worktrees/other-app/hermes-9-abc', sec('2026-12-10T11:55:00Z'));
  db.close();
  const out = hermes.readHermesSessions({ worktrees: ['/work/rooftop-garden'], dbFile: record(), roundsDbFile: file, now: NOW });
  const r = out.find((x) => x.session === 'r-copy');
  assert.strictEqual(r.runtime, 'Hermes');
  assert.strictEqual(r.worktree.name, 'hermes-214-abc');
  assert.ok(!out.some((x) => x.session === 'r-other'));
  assert.ok(out.some((x) => x.session === 'h-bare'));
});
