'use strict';
require('./own-temp');
const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { execFileSync } = require('child_process');
const { keys, readRequest } = require('../keys-page');
const { findTool, workerFolders } = require('../keys-steps');

// Every value here is made up. The tools are stand-ins that really run: each writes down what it was handed, and
// prints the value back the way a careless tool might, so a test can show none of that reaches the page.
const MADE_UP = "made-up value & 'quoted' for tests";
const SIMPLE = 'made-up-token-for-tests';
const HOSTING_KEY = 'made-up-hosting-key';

const STUB = `const fs = require('fs'), path = require('path');
const [tool, ...args] = process.argv.slice(2);
const home = __dirname;
const cmd = args.join(' ');
let input = '';
if (!/^(whoami( --non-interactive)?|auth status)$/.test(cmd)) input = fs.readFileSync(0, 'utf8');
fs.appendFileSync(path.join(home, 'calls.jsonl'), JSON.stringify({ tool, args, input, cwd: process.cwd(), key: process.env.VERCEL_TOKEN || process.env.CLOUDFLARE_API_TOKEN || '' }) + '\\n');
console.log(input); console.error(input);
if (cmd.startsWith('whoami') && fs.existsSync(path.join(home, tool + '.signed-out'))) { console.log('You are not authenticated.'); process.exit(1); }
if (fs.existsSync(path.join(home, tool + '.refuses')) && input) process.exit(1);
`;

function tools(names = ['vercel', 'gh', 'wrangler']) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'keys tools-'));
  fs.writeFileSync(path.join(dir, 'stub.js'), STUB);
  for (const n of names) {
    if (process.platform === 'win32') fs.writeFileSync(path.join(dir, `${n}.cmd`), `@echo off\r\n"${process.execPath}" "%~dp0stub.js" ${n} %*\r\n`);
    // The tools' PATH holds the stand-ins alone, so the script finds its folder without a command (no dirname there).
    else fs.writeFileSync(path.join(dir, n), `#!/bin/sh\nexec "${process.execPath}" "\${0%/*}/stub.js" ${n} "$@"\n`, { mode: 0o755 });
  }
  const calls = () => { try { return fs.readFileSync(path.join(dir, 'calls.jsonl'), 'utf8').trim().split('\n').map((l) => JSON.parse(l)); } catch { return []; } };
  return { dir, calls, sets: () => calls().filter((c) => c.input), mark: (f) => fs.writeFileSync(path.join(dir, f), ''), env: { ...process.env, PATH: dir, Path: dir, VERCEL_TOKEN: '', CLOUDFLARE_API_TOKEN: '' } };
}

function project(values, { env, vercel = true } = {}) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'keys-'));
  execFileSync('git', ['init', '-q', dir], { stdio: 'ignore' });
  execFileSync('git', ['-C', dir, 'remote', 'add', 'origin', 'https://github.com/maya/rooftop-garden.git'], { stdio: 'ignore' });
  fs.writeFileSync(path.join(dir, '.gitignore'), '.env\n');
  if (env !== undefined) fs.writeFileSync(path.join(dir, '.env'), env);
  if (vercel) { fs.mkdirSync(path.join(dir, '.vercel')); fs.writeFileSync(path.join(dir, '.vercel', 'project.json'), '{"projectId":"p"}'); }
  fs.writeFileSync(path.join(dir, 'request.json'), JSON.stringify({ change: 'Remember watering days', values: values.map(([name, use]) => ({ name, what: 'A made-up key', use })) }));
  return dir;
}

/** Runs the page, posts `typed` once and gives back everything a person or a log could see. */
async function press(dir, t, typed) {
  const lines = [];
  let ready;
  const url = new Promise((r) => { ready = r; });
  const run = keys({ request: 'request.json', cwd: dir, root: dir, out: { write: (s) => lines.push(s) }, open: () => {}, timeoutMs: 60000, env: t.env, onListening: (u) => ready(u) });
  const first = await Promise.race([url, run.then(() => undefined)]);
  if (!first) return { code: await run, html: '', answer: '', out: lines.join('') };
  const html = await (await fetch(first)).text();
  const answer = await (await fetch(first, { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ values: typed }) })).text();
  return { code: await run, html, answer, out: lines.join('') };
}
const envOf = (dir) => (fs.existsSync(path.join(dir, '.env')) ? fs.readFileSync(path.join(dir, '.env'), 'utf8') : '');
const unseen = (r, ...values) => { for (const v of values) { assert.ok(!r.answer.includes(v), 'the page never shows it'); assert.ok(!r.out.includes(v), 'it is never printed'); } };

test('a value is set at the hosting service, for the checks and here, each time on standard input', async () => {
  const t = tools();
  const dir = project([['API_TOKEN', ['computer', 'host', 'checks']]]);
  const r = await press(dir, t, { API_TOKEN: MADE_UP });
  assert.equal(r.code, 0, r.out);
  assert.deepEqual(t.sets().map((c) => [c.tool, c.args.join(' '), c.input]), [
    ['vercel', 'env add API_TOKEN production --force --yes', MADE_UP],
    ['gh', 'secret set API_TOKEN --repo maya/rooftop-garden', MADE_UP],
  ]);
  assert.ok(t.calls().every((c) => !c.args.join(' ').includes('made-up')), 'never on a command line');
  assert.match(envOf(dir), /API_TOKEN=/);
  assert.match(r.answer, /Set at the hosting service: API_TOKEN/);
  assert.match(r.answer, /Set for the checks: API_TOKEN/);
  assert.match(r.html, /Set at the hosting service: API_TOKEN/);
  unseen(r, MADE_UP, 'made-up value');
});

test('a value the hosting service refuses changes nothing', async () => {
  const t = tools();
  t.mark('vercel.refuses');
  const dir = project([['API_TOKEN', ['computer', 'host', 'checks']]]);
  const r = await press(dir, t, { API_TOKEN: SIMPLE });
  assert.equal(r.code, 1);
  assert.ok(!t.sets().some((c) => c.tool === 'gh'));
  assert.equal(envOf(dir), '');
  assert.match(r.answer, /would not set API_TOKEN/);
  assert.match(r.answer, /Not done: set for the checks, save for this computer/);
  unseen(r, SIMPLE);
});

test('a step that fails after another says which was done', async () => {
  const t = tools();
  t.mark('gh.refuses');
  const r = await press(project([['API_TOKEN', ['host', 'checks']]]), t, { API_TOKEN: SIMPLE });
  assert.equal(r.code, 1);
  assert.match(r.answer, /Done:.*Set at the hosting service: API_TOKEN.*would not set API_TOKEN/s);
  unseen(r, SIMPLE);
});

test('a value only for elsewhere is not kept on this computer', async () => {
  const t = tools();
  const dir = project([['API_TOKEN', ['checks']]]);
  assert.equal((await press(dir, t, { API_TOKEN: SIMPLE })).code, 0);
  assert.equal(envOf(dir), '');
});

test('a value already saved here is not asked for again', async () => {
  const t = tools();
  const dir = project([['API_TOKEN', ['host']]], { env: `API_TOKEN=${SIMPLE}\n` });
  const r = await press(dir, t, { API_TOKEN: '' });
  assert.equal(r.code, 0, r.out);
  assert.equal(t.sets()[0].input, SIMPLE);
  assert.ok(!r.html.includes(SIMPLE));
  unseen(r, SIMPLE);
});

test('where the host tool is signed out, a hosting key is asked for and reaches only that tool', async () => {
  const t = tools();
  t.mark('vercel.signed-out');
  const dir = project([['API_TOKEN', ['host', 'checks']]]);
  const r = await press(dir, t, { API_TOKEN: SIMPLE, __hosting_key: HOSTING_KEY });
  assert.equal(r.code, 0, r.out);
  assert.match(r.html, /Your Vercel key/);
  assert.deepEqual(t.sets().map((c) => [c.tool, c.key]), [['vercel', HOSTING_KEY], ['gh', '']]);
  assert.ok(t.calls().every((c) => !c.args.join(' ').includes(HOSTING_KEY)));
  unseen(r, HOSTING_KEY, SIMPLE);
});

test('a Cloudflare project sets the value for each worker it deploys', async () => {
  const t = tools();
  const dir = project([['API_TOKEN', ['host']]], { vercel: false });
  fs.mkdirSync(path.join(dir, '.claude'));
  fs.writeFileSync(path.join(dir, '.claude', 'deploy.json'), '{"target":"cloudflare","workers":["api","web"]}');
  for (const w of ['api', 'web']) { fs.mkdirSync(path.join(dir, w)); fs.writeFileSync(path.join(dir, w, 'wrangler.toml'), ''); }
  assert.equal((await press(dir, t, { API_TOKEN: SIMPLE })).code, 0);
  assert.deepEqual(t.sets().map((c) => [c.args.join(' '), path.basename(c.cwd), c.input]), [['secret put API_TOKEN', 'api', SIMPLE], ['secret put API_TOKEN', 'web', SIMPLE]]);
  fs.writeFileSync(path.join(dir, '.claude', 'deploy.json'), '{"workers":["../elsewhere"]}');
  assert.equal(workerFolders(dir), undefined);
});

test('without an installed tool, or a sign-in for GitHub, no page opens and nothing changes', async () => {
  const dir = project([['API_TOKEN', ['host']]]);
  const r = await press(dir, tools(['gh']), {});
  assert.equal(r.code, 1);
  assert.match(r.out, /vercel\) is not installed.*Nothing was changed/);
});

test('a tool kept inside the project is never run', () => {
  const t = tools(['vercel']);
  const dir = project([['API_TOKEN', ['host']]]);
  const inProject = path.join(dir, 'node_modules', '.bin');
  fs.mkdirSync(inProject, { recursive: true });
  for (const n of ['vercel', 'vercel.cmd']) fs.writeFileSync(path.join(inProject, n), '', { mode: 0o755 });
  const found = findTool('vercel', dir, { PATH: [inProject, t.dir].join(path.delimiter) });
  assert.equal(path.dirname(found), t.dir);
});

test('a request says where a value goes only from the fixed list', () => {
  const with_ = (use) => readRequest(JSON.stringify({ change: 'c', values: [{ name: 'A', what: 'w', use }] }));
  assert.ok(with_(['host', 'checks']).request);
  for (const bad of [[], ['run this'], ['host', 'host'], 'host', ['constructor']]) assert.ok(with_(bad).problem);
});
