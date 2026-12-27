'use strict';
require('./own-temp');
// The session sample's hook sends at every session start, and when a turn
// ends at most once a minute; each repository keeps its own mark. An agent
// starting or stopping is in session-sample-events.test.js.
const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { execFileSync } = require('child_process');

const hook = path.join(__dirname, '..', '..', 'hooks', 'scripts', 'session-sample.sh');

/** A project whose remote is acme/shop; the service is unreachable, so a send ends at once. */
function project() {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'sns-hook-proj-'));
  execFileSync('git', ['init', '-q', dir]);
  execFileSync('git', ['-C', dir, 'remote', 'add', 'origin', 'git@github.com:acme/shop.git']);
  return dir;
}

/**
 * The environment with no GitHub Actions identity in it: this suite may itself run inside a workflow job, whose own live
 * sign-in would make a machine with "no connection" send as the run (#3592). A case that wants it sets it itself.
 */
function bareEnv() {
  const env = { ...process.env };
  delete env.ACTIONS_ID_TOKEN_REQUEST_URL;
  delete env.ACTIONS_ID_TOKEN_REQUEST_TOKEN;
  // Nor the desktop app's own session variables, which the suite inherits when run inside the app (#6399).
  delete env.CLAUDE_CODE_HOST_SESSION_ID;
  delete env.CLAUDE_CODE_HOST_SCHEDULED_RUN;
  return env;
}

/** Runs the hook for an event; returns the repository's mark it left. */
function run(home, event, dir = project()) {
  const input = JSON.stringify({ session_id: 'x', hook_event_name: event, cwd: dir });
  execFileSync('sh', [hook], { input, env: { ...bareEnv(), SIPNSHIP_HOME: home, SIPNSHIP_URL: 'http://127.0.0.1:9', CLAUDE_PROJECT_DIR: dir }, stdio: ['pipe', 'pipe', 'ignore'] });
  try { return fs.readFileSync(path.join(home, 'brief-send', 'sample-at-acme-shop'), 'utf8').trim(); } catch { return ''; }
}

function connectedHome(mark) {
  const home = fs.mkdtempSync(path.join(os.tmpdir(), 'sns-hook-home-'));
  fs.writeFileSync(path.join(home, 'tokens.json'), '{}');
  if (mark !== undefined) {
    fs.mkdirSync(path.join(home, 'brief-send'));
    fs.writeFileSync(path.join(home, 'brief-send', 'sample-at-acme-shop'), `${mark}\n`);
  }
  return home;
}

test('a turn ending sends when the last send was over a minute ago, and within the minute only behind the spacing', () => {
  const home = connectedHome(1000);
  const first = run(home, 'Stop');
  assert.notStrictEqual(first, '1000', 'a send over a minute after the last goes ahead');
  // Within the minute it reads the logs six seconds after the last and sends only a changed line (session-sample-events.test.js).
  assert.ok(Number(run(home, 'Stop')) >= Number(first) + 6, 'a second within the minute is set behind the first');
  const set = Math.floor(Date.now() / 1000) + 30;
  fs.writeFileSync(path.join(home, 'brief-send', 'sample-at-acme-shop'), `${set}\n`);
  assert.strictEqual(Number(run(home, 'Stop')), set, 'and one while a send is set is covered by it');
});

test('a session starting always sends', () => {
  const now = Math.floor(Date.now() / 1000);
  const home = connectedHome(now - 120);
  assert.ok(Number(run(home, 'SessionStart')) >= now);
});

test('a machine with no connection sends nothing and keeps no mark', () => {
  const home = fs.mkdtempSync(path.join(os.tmpdir(), 'sns-hook-none-'));
  assert.strictEqual(run(home, 'Stop'), '');
});

test('a step of a workflow run with no machine token still sends, as the run (#2437)', () => {
  const home = fs.mkdtempSync(path.join(os.tmpdir(), 'sns-hook-run-'));
  const dir = project();
  const input = JSON.stringify({ session_id: 'x', hook_event_name: 'SessionStart', cwd: dir });
  const env = { ...bareEnv(), SIPNSHIP_HOME: home, SIPNSHIP_URL: 'http://127.0.0.1:9', CLAUDE_PROJECT_DIR: dir, ACTIONS_ID_TOKEN_REQUEST_URL: 'http://127.0.0.1:9/idtoken', ACTIONS_ID_TOKEN_REQUEST_TOKEN: 'x', GITHUB_REPOSITORY_ID: '1', GITHUB_REPOSITORY: 'acme/shop' };
  execFileSync('sh', [hook], { input, env, stdio: ['pipe', 'pipe', 'ignore'] });
  assert.ok(fs.existsSync(path.join(home, 'brief-send', 'sample-at-acme-shop')), 'the hook ran its send for the run');
});

/** Runs the hook's start event with extra environment, in a connected home; returns host-sessions.tsv's rows. */
function runHost(extraEnv, sessionId = 'sess-1') {
  const home = connectedHome(undefined);
  const dir = project();
  const input = JSON.stringify({ session_id: sessionId, hook_event_name: 'SessionStart', cwd: dir });
  const env = { ...bareEnv(), SIPNSHIP_HOME: home, SIPNSHIP_URL: 'http://127.0.0.1:9', CLAUDE_PROJECT_DIR: dir, ...extraEnv };
  execFileSync('sh', [hook], { input, env, stdio: ['pipe', 'pipe', 'ignore'] });
  try { return fs.readFileSync(path.join(home, 'brief-send', 'host-sessions.tsv'), 'utf8').trim(); } catch { return ''; }
}

test('a session\'s start hook notes the desktop app\'s own session id beside the runtime\'s', () => {
  const row = runHost({ CLAUDE_CODE_HOST_SESSION_ID: 'local_9a1c' }, 'sess-maya-1');
  assert.strictEqual(row, 'sess-maya-1\tlocal_9a1c\t0');
});

test('a scheduled run is noted too, so the sample can mark it the timed drive\'s look', () => {
  const row = runHost({ CLAUDE_CODE_HOST_SESSION_ID: 'local_9a1c', CLAUDE_CODE_HOST_SCHEDULED_RUN: '1' }, 'sess-maya-2');
  assert.strictEqual(row, 'sess-maya-2\tlocal_9a1c\t1');
});

test('a plain terminal session, with neither variable set, notes nothing', () => {
  assert.strictEqual(runHost({}), '');
});
