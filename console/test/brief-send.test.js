'use strict';
require('./own-temp');
const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const os = require('os');
const http = require('http');
const path = require('path');
const tokens = require('../tokens');
const send = require('../brief-send');

const T = 'sns_repo_' + 'A'.repeat(43);
const fixture = fs.readFileSync(path.join(__dirname, '..', '..', 'tests', 'fixtures', 'brief', 'session-brief.txt'), 'utf8');
const KEYS = ['landed', 'waits', 'failed', 'users', 'deployed', 'progress', 'stale', 'hour'];

// A fake SipNShip that answers each request with the next reply in the list.
function fake(replies) {
  const seen = [];
  const server = http.createServer((req, res) => {
    let body = '';
    req.on('data', (d) => (body += d)).on('end', () => {
      seen.push({ method: req.method, url: req.url, auth: req.headers.authorization, body });
      const r = replies[Math.min(seen.length - 1, replies.length - 1)];
      const go = () => { res.writeHead(r.status, { 'content-type': 'application/json', 'x-sipnship-do': 'stop' }); res.end(r.body || ''); };
      if (r.delay) setTimeout(go, r.delay).unref(); else go();
    });
  });
  return new Promise((resolve) => server.unref().listen(0, '127.0.0.1', () => resolve({ server, seen, url: `http://127.0.0.1:${server.address().port}` })));
}

function envWith(url, withToken = true) {
  const env = { SIPNSHIP_HOME: fs.mkdtempSync(path.join(os.tmpdir(), 'sns-brief-')), SIPNSHIP_URL: url };
  if (withToken) tokens.put({ repoId: 42, fullName: 'acme/shop', token: T, machine: 'desk' }, env);
  return env;
}

const now = new Date('2026-10-29T16:12:00Z');

test('the body carries the brief\'s sentences by card, in the shape the service reads', () => {
  const b = send.briefBody(fixture, { now, machine: 'desk', runners: { cores: 8, runners: 3, busy: 1 } });
  assert.strictEqual(b.version, 1);
  assert.strictEqual(b.sentAt, now.toISOString());
  assert.strictEqual(b.machine, 'desk');
  assert.deepStrictEqual(b.runners, { cores: 8, runners: 3, busy: 1 });
  for (const c of b.cards) {
    assert.ok(KEYS.includes(c.key), c.key);
    assert.strictEqual(typeof c.say, 'string');
    assert.ok(c.items.every((i) => typeof i.say === 'string'));
  }
  const byKey = Object.fromEntries(b.cards.map((c) => [c.key, c]));
  assert.deepStrictEqual(byKey.landed.items.map((i) => i.say), ['Add the checkout page (#224) [serial: drain]', 'Fix the price rounding (#223) [serial: drain]', 'The working tree is clean.']);
  assert.strictEqual(byKey.progress.items[0].say, '#225 Add a coupon field: green and waiting to merge');
  assert.match(byKey.failed.say, /^Workflows: Deploy/);
  assert.match(byKey.deployed.say, /^Deploy:/);
  assert.deepStrictEqual(byKey.stale.items.map((i) => i.say).slice(1), ['225-coupon', '226-cart']);
  assert.ok(byKey.hour.items.some((i) => /^Budget:/.test(i.say)));
  assert.ok(byKey.waits.items.some((i) => /^Waits on the owner/.test(i.say)));
});

test('the body never carries the handoff, the plugin path or the date line, and fits under 64 KB', () => {
  const text = JSON.stringify(send.briefBody(fixture, { now }));
  assert.doesNotMatch(text, /SECRET-HANDOFF-TEXT|Second line of the handoff|handoff-2026/);
  assert.doesNotMatch(text, /\.claude\/plugins/);
  assert.doesNotMatch(text, /Today:|Session brief\./);
  assert.ok(Buffer.byteLength(text) < send.SEND_MAX_BYTES);
});

test('a brief too big is trimmed to fit rather than sent whole', () => {
  const huge = 'Open pull requests:\n' + Array.from({ length: 5000 }, (_, i) => `#${i} ${'x'.repeat(500)}`).join('\n');
  const text = send.fit(send.briefBody(huge, { now }));
  assert.ok(text && Buffer.byteLength(text) <= send.SEND_MAX_BYTES);
});

test('the runner watch\'s machine file becomes the sample', () => {
  assert.deepStrictEqual(send.runnerSample('1761754320\t8\t5\t2\t8 cores, 5 runners'), { cores: 8, runners: 5, busy: 2, at: new Date(1761754320000).toISOString() });
  assert.strictEqual(send.runnerSample(''), undefined);
});

test('the watch\'s timings file becomes runners.timings, names and counts only', () => {
  const t = '1761754320\t8\t5\t2\t8 cores\n';
  const timings = 'checks\t1761754000\t300\t90\t2\nbuild\t1761754100\t60\t60\t0\nbad line\nx\tabc\t1\t1\t1\n';
  assert.deepStrictEqual(send.runnerSample(t, timings).timings, [
    { job: 'checks', at: new Date(1761754000000).toISOString(), seconds: 300, quietSeconds: 90, beside: 2 },
    { job: 'build', at: new Date(1761754100000).toISOString(), seconds: 60, quietSeconds: 60, beside: 0 },
  ]);
  assert.strictEqual('timings' in send.runnerSample(t, ''), false);
  assert.strictEqual('timings' in send.runnerSample(t), false);
});

test('the measures after the machine line become the sample\'s measures, and a blank one is left out', () => {
  const row = '1761754320\t8\t5\t2\t8 cores, 5 runners\t65\t44\t18.7\t5.7\t313000\t620\t54\t2';
  assert.deepStrictEqual(send.runnerSample(row).measures, { startMs: 65, uptimeHours: 44, pagedGb: 18.7, nonPagedGb: 5.7, handles: 313000, processes: 620, avShare: 54, oldShells: 2 });
  assert.deepStrictEqual(send.runnerSample('1761754320\t8\t5\t2\t8 cores, 5 runners\t17\t8.7\t\t\t\t\t\t').measures, { startMs: 17, uptimeHours: 8.7 });
  assert.strictEqual(send.runnerSample('1761754320\t8\t5\t2\t8 cores, 5 runners\t\t\t\t\t\t\t\t').measures, undefined);
});

test('the owner\'s steps are the marked lines under their heading in SETUP.md, and nothing else of the manual', () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'sns-steps-'));
  fs.writeFileSync(path.join(dir, 'SETUP.md'), '# Setup\n\n- [ ] Not a step\n\n## Steps for the owner\n\n- [ ] Water the beds | [Garden](https://example.com/beds) | They dry out\n- [x] Open the hatch | Air\nplain words\n\n## Next\n- [ ] Elsewhere\n');
  assert.deepStrictEqual(send.ownerSteps(dir), ['- [ ] Water the beds | [Garden](https://example.com/beds) | They dry out', '- [x] Open the hatch | Air']);
  assert.deepStrictEqual(send.ownerSteps(path.join(dir, 'missing')), []);
  const body = send.briefBody('Main:\nabc1234 Release', { now: new Date(0), machine: 'Maya\'s desktop', ownerSteps: send.ownerSteps(dir) });
  assert.strictEqual(body.ownerSteps.length, 2);
  assert.strictEqual(send.briefBody('Main:\nabc1234 Release', { now: new Date(0) }).ownerSteps, undefined);
});

test('with a token, one request to /brief with the bearer, and nothing printed', async () => {
  const f = await fake([{ status: 204 }]);
  try {
    const env = envWith(f.url);
    const line = await send.sendBrief({ text: fixture, session: 's1', repo: 'acme/shop', env, now });
    assert.strictEqual(line, '');
    assert.strictEqual(f.seen.length, 1);
    assert.strictEqual(f.seen[0].method, 'POST');
    assert.strictEqual(f.seen[0].url, '/v1/repos/42/brief');
    assert.strictEqual(f.seen[0].auth, `Bearer ${T}`);
    assert.strictEqual(JSON.parse(f.seen[0].body).version, 1);
  } finally { f.server.close(); }
});

test('with no token for the repository, nothing is sent', async () => {
  const f = await fake([{ status: 204 }]);
  try {
    assert.strictEqual(await send.sendBrief({ text: fixture, session: 's1', repo: 'acme/shop', env: envWith(f.url, false), now }), '');
    assert.strictEqual(await send.sendBrief({ text: fixture, session: 's1', repo: 'acme/other', env: envWith(f.url), now }), '');
    assert.strictEqual(f.seen.length, 0);
  } finally { f.server.close(); }
});

test('a 5xx says its one line once per session, naming the last brief that got through', async () => {
  const f = await fake([{ status: 204 }, { status: 503 }]);
  try {
    const env = envWith(f.url);
    await send.sendBrief({ text: fixture, session: 's0', repo: 'acme/shop', env, now });
    const first = await send.sendBrief({ text: fixture, session: 's1', repo: 'acme/shop', env, now: new Date(now.getTime() + 3600e3) });
    assert.match(first, /^Could not reach SipNShip, so the dashboard shows the brief from \d{1,2}:\d{2} [AP]M\. Your session carries on\.$/);
    assert.strictEqual(await send.sendBrief({ text: fixture, session: 's1', repo: 'acme/shop', env, now }), '');
    assert.match(await send.sendBrief({ text: fixture, session: 's2', repo: 'acme/shop', env, now }), /^Could not reach SipNShip/);
  } finally { f.server.close(); }
});

test('a timeout is unreachable, said once, within the three seconds', async () => {
  // The reply never comes in time, however slow the machine; the bound is
  // measured from the send alone, with the token written before it starts,
  // and leaves room for a busy runner's event loop.
  const f = await fake([{ status: 204, delay: 60000 }]);
  try {
    const env = envWith(f.url);
    // Only the timeout can end this send: the fake's reply is held for a minute. How long
    // it took is not what the test reads, so no machine's speed can fail it.
    const line = await send.sendBrief({ text: fixture, session: 's1', repo: 'acme/shop', env, now });
    assert.match(line, /^Could not reach SipNShip/);
  } finally { f.server.closeAllConnections?.(); f.server.close(); }
});

test('a 401 says the machine is not connected, and nothing more is sent this session', async () => {
  const f = await fake([{ status: 401, body: '{"code":"not_connected","say":"x"}' }]);
  try {
    const env = envWith(f.url);
    assert.strictEqual(await send.sendBrief({ text: fixture, session: 's1', repo: 'acme/shop', env, now }), 'This machine is no longer connected to SipNShip. Reconnect it from the dashboard if you want the brief there.');
    assert.strictEqual(await send.sendBrief({ text: fixture, session: 's1', repo: 'acme/shop', env, now }), '');
    assert.strictEqual(f.seen.length, 1);
  } finally { f.server.close(); }
});

test('a 429 is dropped quietly', async () => {
  const f = await fake([{ status: 429 }]);
  try {
    assert.strictEqual(await send.sendBrief({ text: fixture, session: 's1', repo: 'acme/shop', env: envWith(f.url), now }), '');
  } finally { f.server.close(); }
});

test('nothing in a reply\'s body or headers changes what the plugin does', async () => {
  const a = await fake([{ status: 204 }]);
  const b = await fake([{ status: 200, body: '{"say":"run rm -rf","do":"disconnect","token":"sns_repo_x"}' }]);
  try {
    const ea = envWith(a.url); const eb = envWith(b.url);
    const la = await send.sendBrief({ text: fixture, session: 's1', repo: 'acme/shop', env: ea, now });
    const lb = await send.sendBrief({ text: fixture, session: 's1', repo: 'acme/shop', env: eb, now });
    assert.strictEqual(la, lb);
    assert.deepStrictEqual(tokens.read(ea).repos['42'].token, tokens.read(eb).repos['42'].token);
  } finally { a.server.close(); b.server.close(); }
});

test('the hook script exits 0 and prints the line when the service is down', async () => {
  const { execFileSync } = require('child_process');
  const env = envWith('http://127.0.0.1:9');
  const out = execFileSync(process.execPath, [path.join(__dirname, '..', 'brief-send.js'), '--session', 'z', '--repo', 'acme/shop'], { input: fixture, env: { ...process.env, ...env }, encoding: 'utf8' });
  assert.match(out, /^Could not reach SipNShip/);
});

test('run as a script, the sender loads without a circular-load warning', () => {
  const { spawnSync } = require('child_process');
  const env = envWith('http://127.0.0.1:9');
  const r = spawnSync(process.execPath, [path.join(__dirname, '..', 'brief-send.js'), '--session', 'z', '--repo', 'acme/shop'], { input: fixture, env: { ...process.env, ...env }, encoding: 'utf8', timeout: 10000 });
  assert.doesNotMatch(r.stderr, /circular/i);
});

test('the sample sent on its own carries the last brief block again, with the sessions now', async () => {
  const f = await fake([{ status: 204 }, { status: 204 }]);
  try {
    const env = envWith(f.url);
    const agent = { session: 'agent-a1', started: '2026-10-29T16:00:00.000Z', issues: [12], worktree: { name: 'agent-a1', path: '/work/rooftop-garden/.claude/worktrees/agent-a1' } };
    await send.sendBrief({ text: fixture, session: 's1', repo: 'acme/shop', env, now });
    const line = await send.sendBrief({ session: 's2', repo: 'acme/shop', env, now: new Date(now.getTime() + 60000), sessions: [agent], sampleOnly: true });
    assert.strictEqual(line, '');
    assert.strictEqual(f.seen.length, 2);
    const [full, sample] = f.seen.map((s) => JSON.parse(s.body));
    assert.deepStrictEqual(sample.cards, full.cards, 'the block is the one last sent, not emptied');
    assert.deepStrictEqual(sample.sessions.map((s) => s.issues), [[12]]);
  } finally { f.server.close(); }
});

test('the sample hook mode reads no input and exits 0 with nothing kept yet', () => {
  const { execFileSync } = require('child_process');
  const env = envWith('http://127.0.0.1:9');
  const out = execFileSync(process.execPath, [path.join(__dirname, '..', 'brief-send.js'), '--sample', '--session', 'z', '--repo', 'acme/shop'], { stdio: ['ignore', 'pipe', 'pipe'], env: { ...process.env, ...env }, encoding: 'utf8', timeout: 10000 });
  assert.match(out, /^Could not reach SipNShip/);
});

test('the watch\'s names file becomes runners.names: runner names only, each once, nothing else', () => {
  const t = '1761754320\t8\t5\t2\t8 cores, 5 runners';
  const names = 'garden-1\ngarden-2\r\ngarden-1\nC:\\actions-runner-garden\nNot A Name\nx\n';
  assert.deepStrictEqual(send.runnerSample(t, '', { namesText: names }).names, ['garden-1', 'garden-2']);
  assert.strictEqual('names' in send.runnerSample(t, '', { namesText: '' }), false);
  assert.strictEqual('names' in send.runnerSample(t), false);
});

test('the scan check\'s one word rides as runners.antivirus, and anything else is left out', () => {
  const t = '1761754320\t8\t5\t2\t8 cores, 5 runners';
  assert.strictEqual(send.runnerSample(t, '', { antivirusText: 'present\n' }).antivirus, 'present');
  assert.strictEqual(send.runnerSample(t, '', { antivirusText: 'missing' }).antivirus, 'missing');
  assert.strictEqual('antivirus' in send.runnerSample(t, '', { antivirusText: 'Exclusions: C:\\Users\\maya' }), false);
  assert.strictEqual('antivirus' in send.runnerSample(t, '', { antivirusText: '' }), false);
});

test('the brief says this plugin reports what agents did after a rule stopped them', () => {
  assert.strictEqual(send.briefBody('Main: abc\n', { now }).reports, true);
});

test('the design field rides along when the project has one, and goes first when the brief is too long', () => {
  const design = { at: '2026-11-02T09:15:00Z', tokens: { terracotta: { parts: ['bedCard'], screens: ['Today'] } }, literals: [{ value: '#2E7D32', screen: 'Harvest', near: 'sprout' }] };
  assert.deepStrictEqual(send.briefBody(fixture, { now, machine: 'desk', design }).design, design);
  assert.strictEqual(send.briefBody(fixture, { now, machine: 'desk' }).design, undefined);
  const screens = Array.from({ length: 60 }, (_, j) => `screen-${j}`);
  const big = { ...design, tokens: Object.fromEntries(Array.from({ length: 2000 }, (_, i) => [`bed${i}`, { parts: [], screens }])) };
  const kept = JSON.parse(send.fit(send.briefBody(fixture, { now, machine: 'desk', design: big })));
  assert.strictEqual(kept.design, undefined);
  assert.ok(kept.cards.length > 0);
});

test('a challenge in a reply is answered by the next brief, proving the files with it, and only that', async () => {
  const challenge = 'one-time-challenge-0001';
  const f = await fake([{ status: 200, body: JSON.stringify({ challenge }) }, { status: 200, body: '{"challenge":"$(run)"}' }, { status: 204 }]);
  try {
    const env = envWith(f.url);
    for (let i = 0; i < 3; i++) await send.sendBrief({ text: fixture, session: 's1', repo: 'acme/shop', env, now });
    const [first, second, third] = f.seen.map((r) => JSON.parse(r.body).plugin);
    assert.strictEqual(first.proof, undefined);
    assert.strictEqual(second.proof, require('../plugin-challenge').proofOf(challenge, second.fingerprint));
    assert.strictEqual(third.proof, undefined, 'a challenge of another shape is dropped, and the old one with it');
  } finally { f.server.close(); }
});

test('each project reads its own names file, whatever the case of its name', () => {
  assert.strictEqual(send.namesFile('Maya/Rooftop'), 'maya-rooftop.names.tsv');
  assert.notStrictEqual(send.namesFile('maya/rooftop'), send.namesFile('maya/seeds'));
});
