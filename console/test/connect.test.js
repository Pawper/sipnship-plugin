'use strict';
require('./own-temp');
const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const os = require('os');
const http = require('http');
const path = require('path');
const tokens = require('../tokens');
const { connect, disconnect } = require('../connect');

const T = 'sns_repo_' + 'Q'.repeat(43);
const T2 = 'sns_repo_' + 'R'.repeat(43);

// A fake SipNShip with the device flow and the connect route.
function fake({ pending = 1, connectStatus = 200, answer, installed } = {}) {
  let reads = 0;
  const seen = [];
  let polls = 0;
  const server = http.createServer((req, res) => {
    let body = '';
    req.on('data', (d) => (body += d)).on('end', () => {
      seen.push({ method: req.method, url: req.url, auth: req.headers.authorization, body });
      const reply = (status, obj) => { res.writeHead(status, { 'content-type': 'application/json' }); res.end(obj ? JSON.stringify(obj) : ''); };
      if (req.url === '/v1/repos/acme/shop/app-sees' && installed !== undefined) return reply(200, installed ? { installed: true } : { installed: false, say: 'Before anything else, install the SipNShip app on this repository, so it can see it: https://github.com/apps/sipnship/installations/new Then run the connect again and approve the code it shows.' });
      if (req.url === '/v1/device/code') return reply(200, { deviceCode: 'dc1', userCode: 'WXYZ-1234', verificationUri: 'https://github.com/login/device', interval: 1, expiresIn: 60, say: 'Open https://github.com/login/device and enter the code WXYZ-1234.' });
      if (req.url === '/v1/device/token') {
        polls++;
        return polls <= pending ? reply(400, { code: 'approval_pending', say: 'Waiting for you to approve the code.' }) : reply(200, { token: 'gho_person', login: 'maya', say: 'Connected as maya.' });
      }
      if (req.url === '/v1/repos/acme/shop/connect') {
        if (connectStatus !== 200) return reply(connectStatus, { code: 'not_connected', say: 'SipNShip has not heard from this repository yet.' });
        const m = JSON.parse(body).machine;
        return reply(200, { token: T, repoId: 42, fullName: 'acme/shop', machine: m, say: `Connected: ${m}. Each session's brief now reaches the dashboard.` });
      }
      if (req.url === '/v1/repos/acme/shop/setup/machine/pending') {
        if (answer === undefined) return reply(404, { code: 'not_found' });
        if (req.method === 'POST') return reply(204);
        reads++;
        return reply(200, { state: reads < 3 ? 'waiting' : answer });
      }
      if (req.url === '/v1/repos/42/disconnect') return reply(204);
      if (req.url === '/v1/repos/acme/shop/setup') return reply(200, { complete: false, done: 1, total: 3, briefLine: 'Setup: 1 of 3 done. Next, yours: Approve the machine on the dashboard.', items: [], advice: [] });
      reply(404, { code: 'not_found' });
    });
  });
  return new Promise((resolve) => server.unref().listen(0, '127.0.0.1', () => resolve({ server, seen, reads: () => reads, url: `http://127.0.0.1:${server.address().port}` })));
}

const sink = () => { const s = { text: '', write: (t) => { s.text += t; } }; return s; };
const envAt = (url) => ({ SIPNSHIP_HOME: fs.mkdtempSync(path.join(os.tmpdir(), 'sns-connect-')), SIPNSHIP_URL: url });

test('connect runs the device flow, then the connect route, and keeps the token outside the repository', async () => {
  const f = await fake({ pending: 1 });
  try {
    const env = envAt(f.url); const out = sink();
    const code = await connect({ repo: 'acme/shop', env, out, machine: 'desk', pollMs: 5, offer: async () => 'no' });
    assert.strictEqual(code, 0);
    assert.deepStrictEqual(f.seen.map((s) => s.url), ['/v1/repos/acme/shop/app-sees', '/v1/device/code', '/v1/device/token', '/v1/device/token', '/v1/repos/acme/shop/connect', '/v1/repos/acme/shop/setup/machine/pending', '/v1/repos/acme/shop/setup']);
    const c = f.seen[4];
    assert.strictEqual(c.auth, 'Bearer gho_person');
    assert.deepStrictEqual(JSON.parse(c.body), { machine: 'desk' });
    assert.match(out.text, /enter the code WXYZ-1234/);
    assert.match(out.text, /Connected: desk\./);
    assert.doesNotMatch(out.text, /sns_repo_/);
    // Connecting ends by reading the checklist itself, with the machine's own new token, and saying what is next.
    const setupRead = f.seen[6];
    assert.strictEqual(setupRead.auth, `Bearer ${T}`);
    assert.match(out.text, /Setup: 1 of 3 done\. Next, yours: Approve the machine on the dashboard\./);
    const kept = tokens.find('acme/shop', env);
    assert.strictEqual(kept.repoId, 42);
    assert.strictEqual(kept.token, T);
    assert.ok(tokens.file(env).startsWith(env.SIPNSHIP_HOME));
  } finally { f.server.closeAllConnections?.(); f.server.close(); }
});

test('connect registers its code at the dashboard and says when it is approved', async () => {
  const f = await fake({ pending: 0, answer: 'approved' });
  try {
    const env = envAt(f.url); const out = sink();
    assert.strictEqual(await connect({ repo: 'acme/shop', env, out, machine: 'desk', pollMs: 5, approveMs: 5, offer: async () => 'no' }), 0);
    const pend = f.seen.filter((s) => s.url.endsWith('/setup/machine/pending'));
    assert.deepStrictEqual(pend.map((s) => s.method), ['POST', 'GET', 'GET', 'GET']);
    assert.deepStrictEqual(JSON.parse(pend[0].body), { machine: 'desk', code: 'WXYZ-1234' });
    assert.strictEqual(pend[0].auth, 'Bearer gho_person');
    assert.match(out.text, /desk is approved on the dashboard\./);
  } finally { f.server.closeAllConnections?.(); f.server.close(); }
});

test('connect says, after connecting, what works now and what does not yet for the agent it finds', async () => {
  const { agentIn, agentLines } = require('../connect');
  assert.strictEqual(agentIn({}), undefined);
  assert.strictEqual(agentIn({ CLAUDECODE: '1' }), 'claude-code');
  assert.strictEqual(agentIn({ HERMES_HOME: '/h' }), 'hermes');
  assert.match(agentLines({}).join('\n'), /no adapter for this agent[^]*refuse a command before it runs/);
  assert.match(agentLines({ CLAUDECODE: '1' }).join('\n'), /Works with Claude Code now[^]*Not yet with Claude Code: The agent never holds your GitHub sign-in/);
  const f = await fake({ pending: 0 });
  try {
    const out = sink();
    await connect({ repo: 'acme/shop', env: envAt(f.url), out, machine: 'desk', pollMs: 5, offer: async () => 'no' });
    assert.match(out.text, /SipNShip has no adapter for this agent, so it gets: The dashboard/);
  } finally { f.server.closeAllConnections?.(); f.server.close(); }
});

test('a declined code is said plainly and the command ends', async () => {
  const f = await fake({ pending: 0, answer: 'declined' });
  try {
    const env = envAt(f.url); const out = sink();
    assert.strictEqual(await connect({ repo: 'acme/shop', env, out, machine: 'desk', pollMs: 5, approveMs: 5, offer: async () => 'no' }), 1);
    assert.match(out.text, /The dashboard said this is not desk\./);
  } finally { f.server.closeAllConnections?.(); f.server.close(); }
});

test('an answer that never comes is read a fixed number of times, never forever', async () => {
  const f = await fake({ pending: 0, answer: 'waiting' });
  try {
    const env = envAt(f.url); const out = sink();
    assert.strictEqual(await connect({ repo: 'acme/shop', env, out, machine: 'desk', pollMs: 5, approveMs: 1, offer: async () => 'no' }), 0);
    assert.strictEqual(f.reads(), 12);
    assert.match(out.text, /desk is waiting for you to approve it on the dashboard\./);
  } finally { f.server.closeAllConnections?.(); f.server.close(); }
});

test('a service without the route changes nothing about connecting', async () => {
  const f = await fake({ pending: 0 });
  try {
    const env = envAt(f.url); const out = sink();
    assert.strictEqual(await connect({ repo: 'acme/shop', env, out, machine: 'desk', pollMs: 5, approveMs: 5, offer: async () => 'no' }), 0);
    assert.strictEqual(f.seen.filter((s) => s.url.endsWith('/pending')).length, 1);
    assert.doesNotMatch(out.text, /approved on|waiting for you/);
  } finally { f.server.closeAllConnections?.(); f.server.close(); }
});

test('a refused connect keeps nothing and says so', async () => {
  const f = await fake({ pending: 0, connectStatus: 404 });
  try {
    const env = envAt(f.url); const out = sink();
    assert.strictEqual(await connect({ repo: 'acme/shop', env, out, pollMs: 5, offer: async () => 'no' }), 1);
    assert.match(out.text, /has not heard from this repository/);
    assert.deepStrictEqual(tokens.read(env).repos, {});
  } finally { f.server.closeAllConnections?.(); f.server.close(); }
});

test('--token installs a rotated token over the one kept, with no request', async () => {
  const f = await fake();
  try {
    const env = envAt(f.url); const out = sink();
    tokens.put({ repoId: 42, fullName: 'acme/shop', token: T, machine: 'desk' }, env);
    assert.strictEqual(await connect({ repo: 'acme/shop', token: T2, env, out, run: () => { throw new Error('no gh'); } }), 0);
    assert.strictEqual(tokens.find(42, env).token, T2);
    assert.strictEqual(tokens.find(42, env).machine, 'desk');
    assert.strictEqual(f.seen.length, 0);
  } finally { f.server.closeAllConnections?.(); f.server.close(); }
});

test('--token on a new machine finds the repository id through gh', async () => {
  const env = envAt('http://127.0.0.1:9'); const out = sink();
  const asked = [];
  assert.strictEqual(await connect({ repo: 'acme/shop', token: T2, env, out, run: (cmd, args) => { asked.push([cmd, ...args].join(' ')); return '42\n'; } }), 0);
  assert.deepStrictEqual(asked, ['gh api repos/acme/shop --jq .id']);
  assert.strictEqual(tokens.find('acme/shop', env).repoId, 42);
});

test('--token refuses something that is not a token', async () => {
  const env = envAt('http://127.0.0.1:9'); const out = sink();
  assert.strictEqual(await connect({ repo: 'acme/shop', token: 'ghp_nope', env, out }), 2);
  assert.deepStrictEqual(tokens.read(env).repos, {});
});

test('disconnect tells the service with the machine\'s token and forgets it here', async () => {
  const f = await fake();
  try {
    const env = envAt(f.url); const out = sink();
    tokens.put({ repoId: 42, fullName: 'acme/shop', token: T, machine: 'desk' }, env);
    assert.strictEqual(await disconnect({ repo: 'acme/shop', env, out }), 0);
    assert.deepStrictEqual(f.seen.map((s) => [s.url, s.auth]), [['/v1/repos/42/disconnect', `Bearer ${T}`]]);
    assert.strictEqual(tokens.find(42, env), undefined);
    assert.match(out.text, /^Disconnected acme\/shop\./);
  } finally { f.server.closeAllConnections?.(); f.server.close(); }
});

test('the CLI accepts the rotate command exactly as the dashboard shows it', () => {
  const { execFileSync } = require('child_process');
  const env = envAt('http://127.0.0.1:9');
  tokens.put({ repoId: 42, fullName: 'acme/shop', token: T, machine: 'desk' }, env);
  const repo = fs.mkdtempSync(path.join(os.tmpdir(), 'sns-repo-'));
  execFileSync('git', ['init', '-q'], { cwd: repo });
  execFileSync('git', ['remote', 'add', 'origin', 'https://github.com/acme/shop.git'], { cwd: repo });
  const out = execFileSync(process.execPath, [path.join(__dirname, '..', 'cli.js'), 'connect', '--repo', '--token', T2], { cwd: repo, env: { ...process.env, ...env }, encoding: 'utf8' });
  assert.match(out, /Installed the new token for acme\/shop/);
  assert.strictEqual(tokens.find(42, env).token, T2);
});

test('connect names installing the app first, and asks for no code, when the app cannot see the repository', async () => {
  const f = await fake({ installed: false });
  try {
    const env = envAt(f.url); const out = sink();
    assert.strictEqual(await connect({ repo: 'acme/shop', env, out, machine: 'desk', pollMs: 5, offer: async () => 'no' }), 1);
    assert.match(out.text, /install the SipNShip app on this repository/);
    assert.deepStrictEqual(f.seen.map((s) => s.url), ['/v1/repos/acme/shop/app-sees']);
    assert.strictEqual(out.text.includes('WXYZ-1234'), false);
  } finally { f.server.closeAllConnections?.(); f.server.close(); }
});
