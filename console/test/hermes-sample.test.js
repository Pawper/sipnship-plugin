'use strict';
require('./own-temp');
// A project that uses only Hermes: Hermes' own moments send the session sample, so its session is on Work with no
// Claude Code session anywhere. The adapter, the sending script and the sender are the real ones; the service is a
// stand-in on this computer. Fixtures are Maya's rooftop-garden app.
const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const http = require('http');
const os = require('os');
const path = require('path');
const { execFileSync, spawn } = require('child_process');
const digest = require('../sample-digest');

let DatabaseSync;
try { ({ DatabaseSync } = require('node:sqlite')); } catch { /* no database reader on this Node */ }
const python = ['python3', 'python', 'py'].find((p) => { try { execFileSync(p, ['-c', 'pass'], { stdio: 'ignore' }); return true; } catch { return false; } });
const skip = !DatabaseSync ? 'this Node has no built in database reader' : !python ? 'no Python on this computer (Hermes brings its own)' : false;

const adapter = path.join(__dirname, '..', '..', 'hermes').replace(/\\/g, '/');
const temp = (name) => fs.mkdtempSync(path.join(os.tmpdir(), name)).replace(/\\/g, '/');

/** Loads the adapter as Hermes does and calls the named hooks, as a session would. */
const DRIVER = `
import importlib.util, sys
sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("sipnship_hermes", sys.argv[1] + "/__init__.py", submodule_search_locations=[sys.argv[1]])
adapter = importlib.util.module_from_spec(spec)
sys.modules["sipnship_hermes"] = adapter
spec.loader.exec_module(adapter)
hooks = {}
class Context:
    def register_hook(self, name, fn, **_):
        hooks.setdefault(name, []).append(fn)
adapter.sibling("sample").register(Context(), adapter._sh, adapter._folder, adapter._project, adapter.rounds_profile)
for name in sys.argv[2:]:
    for fn in hooks[name]:
        fn(session_id="h-watering", tool_name="terminal")
`;

/** A Hermes record holding one session at work in the folder. */
function record(dir, cwd, reply, at = Date.now()) {
  const file = path.join(dir, 'state.db');
  const db = new DatabaseSync(file);
  db.exec(`CREATE TABLE IF NOT EXISTS sessions (id TEXT PRIMARY KEY, model TEXT, started_at REAL, ended_at REAL, cwd TEXT, git_branch TEXT, title TEXT, last_activity_at REAL);
    CREATE TABLE IF NOT EXISTS messages (id INTEGER PRIMARY KEY AUTOINCREMENT, session_id TEXT, role TEXT, content TEXT, timestamp REAL, active INTEGER NOT NULL DEFAULT 1);`);
  db.prepare('INSERT OR REPLACE INTO sessions (id, model, started_at, cwd, git_branch, title, last_activity_at) VALUES (?,?,?,?,?,?,?)')
    .run('h-watering', 'local/llama', at / 1000 - 60, cwd, 'issue-214-watering', 'Add the watering reminder', at / 1000);
  db.prepare("INSERT INTO messages (session_id, role, content, timestamp) VALUES ('h-watering','assistant',?,?)").run(reply, at / 1000);
  db.close();
  return file;
}

function project() {
  const dir = temp('sns-maya-');
  execFileSync('git', ['init', '-q', dir]);
  execFileSync('git', ['-C', dir, 'remote', 'add', 'origin', 'https://github.com/maya/rooftop-garden.git']);
  // The folder as git names it, which is how the sample knows the project's folders.
  return execFileSync('git', ['-C', dir, 'rev-parse', '--show-toplevel'], { encoding: 'utf8' }).trim();
}

for (const hook of ['on_session_start', 'post_tool_call', 'post_llm_call']) {
  test(`Hermes' ${hook} sends its session with no other agent on the project`, { skip, timeout: 60000 }, async () => {
    const dir = project();
    const hermesHome = temp('sns-hermes-');
    record(hermesHome, dir, 'Watering reminder is in.');
    const home = temp('sns-home-');
    fs.writeFileSync(path.join(home, 'tokens.json'), JSON.stringify({ repos: { 1: { fullName: 'maya/rooftop-garden', token: `sns_repo_${'a'.repeat(43)}`, machine: 'maya-laptop' } } }));
    let heard;
    const got = new Promise((resolve) => { heard = resolve; });
    const server = http.createServer((req, res) => {
      let body = '';
      req.on('data', (c) => { body += c; });
      req.on('end', () => { res.statusCode = 204; res.end(); if (req.url === '/v1/repos/1/brief') heard(JSON.parse(body)); });
    });
    await new Promise((resolve) => server.unref().listen(0, '127.0.0.1', resolve));
    const env = { ...process.env, SIPNSHIP_HOME: home, HERMES_HOME: hermesHome, SIPNSHIP_URL: `http://127.0.0.1:${server.address().port}`, CLAUDE_CONFIG_DIR: temp('sns-no-claude-') };
    delete env.ACTIONS_ID_TOKEN_REQUEST_URL;
    delete env.SIPNSHIP_FENCE_COPY;
    let trouble = '';
    const child = spawn(python, ['-c', DRIVER, adapter, hook], { cwd: dir, env, stdio: ['ignore', 'ignore', 'pipe'] });
    child.stderr.on('data', (c) => { trouble += c; });
    let late;
    try {
      const body = await Promise.race([got, new Promise((_, reject) => { late = setTimeout(() => reject(new Error(`nothing was sent ${trouble}`)), 45000); })]);
      assert.strictEqual(body.sessions.length, 1);
      assert.strictEqual(body.sessions[0].runtime, 'Hermes');
      assert.strictEqual(body.sessions[0].session, 'h-watering');
      assert.deepStrictEqual(body.sessions[0].issues, [214]);
    } finally {
      clearTimeout(late);
      server.close();
    }
  });
}

test('a Hermes session that says something new reads as changed, so it is sent again', { skip: DatabaseSync ? false : skip }, () => {
  const dir = temp('sns-hermes-');
  const at = Date.parse('2026-12-10T12:00:00Z');
  const of = (hermesDb) => digest.digest({ worktrees: ['/work/rooftop-garden'], logsDir: dir, endedFile: path.join(dir, 'none'), hermesDb, now: at });
  const none = of(path.join(dir, 'state.db'));
  const file = record(dir, '/work/rooftop-garden', 'Watering reminder is in.', at);
  const first = of(file);
  assert.notStrictEqual(first, none);
  assert.strictEqual(of(file), first);
  record(dir, '/work/rooftop-garden', 'Tests pass.', at + 1000);
  assert.notStrictEqual(of(file), first);
});
