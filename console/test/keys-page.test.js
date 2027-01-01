'use strict';
require('./own-temp');
const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { execFileSync } = require('child_process');
const { keys, readRequest, saveForThisComputer, quoted } = require('../keys-page');

// Every value here is made up.
const MADE_UP = 'made-up-database-address-for-tests';
const REQUEST = { change: "Remember each planter's watering days", values: [{ name: 'DATABASE_URL', what: 'Database address: where your app keeps its data', where: 'https://example.com/settings', find: 'Press Copy' }] };

const sink = () => { const lines = []; return { lines, write: (s) => lines.push(s) }; };
function project({ ignore = '.env\n', env } = {}) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'keys-'));
  execFileSync('git', ['init', '-q', dir], { stdio: 'ignore' });
  if (ignore) fs.writeFileSync(path.join(dir, '.gitignore'), ignore);
  if (env !== undefined) fs.writeFileSync(path.join(dir, '.env'), env);
  fs.writeFileSync(path.join(dir, 'request.json'), JSON.stringify(REQUEST));
  return dir;
}
const envOf = (dir) => fs.readFileSync(path.join(dir, '.env'), 'utf8');
const post = (url, body, headers = {}) => fetch(url, { method: 'POST', headers: { 'content-type': 'application/json', ...headers }, body: JSON.stringify(body) });

function opened(dir) {
  const out = sink();
  let ready;
  const url = new Promise((r) => { ready = r; });
  const run = keys({ request: 'request.json', cwd: dir, root: dir, out, open: () => {}, timeoutMs: 20000, onListening: (u) => ready(u) });
  return { url, run, out };
}

test('the page saves a pasted value in the project\'s .env and never shows or prints it', async () => {
  const dir = project({ env: 'OTHER=stays\n' });
  const p = opened(dir);
  const url = await p.url;
  const html = await (await fetch(url)).text();
  assert.match(html, /Add your keys for Remember each planter&#39;s watering days/);
  assert.match(html, /type="password" name="DATABASE_URL"/);
  const answer = await (await post(url, { values: { DATABASE_URL: MADE_UP } })).text();
  assert.equal(await p.run, 0);
  assert.equal(envOf(dir), `OTHER=stays\nDATABASE_URL=${MADE_UP}\n`);
  assert.ok(!answer.includes(MADE_UP), 'the page never shows it');
  assert.ok(!p.out.lines.join('').includes(MADE_UP), 'it is never printed');
});

test('a value already saved is not asked for again, and is not sent to the page', async () => {
  const dir = project({ env: `DATABASE_URL=${MADE_UP}\n` });
  const p = opened(dir);
  const url = await p.url;
  const html = await (await fetch(url)).text();
  assert.match(html, /Already saved on this computer/);
  assert.ok(!html.includes(MADE_UP));
  await post(url, { values: { DATABASE_URL: '' } });
  assert.equal(await p.run, 0);
  assert.equal(envOf(dir), `DATABASE_URL=${MADE_UP}\n`);
});

test('another site or another address is not answered, and Not now saves nothing', async () => {
  const dir = project();
  const p = opened(dir);
  const url = await p.url;
  assert.equal((await fetch(new URL('/', url))).status, 404);
  assert.equal((await post(url, { values: { DATABASE_URL: MADE_UP } }, { origin: 'https://example.com' })).status, 404);
  await post(url, { later: true });
  assert.equal(await p.run, 2);
  assert.ok(!fs.existsSync(path.join(dir, '.env')));
});

test('nothing is saved while git would save .env with the code', async () => {
  const dir = project({ ignore: '' });
  const out = sink();
  assert.equal(await keys({ request: 'request.json', cwd: dir, root: dir, out, open: () => { throw new Error('no page'); } }), 1);
  assert.match(out.lines.join(''), /Git would save/);
  assert.match(saveForThisComputer(dir, { DATABASE_URL: MADE_UP }), /Git would save/);
  assert.ok(!fs.existsSync(path.join(dir, '.env')));
});

test('a request holds names and never a value or a step of its own', () => {
  assert.ok(readRequest(JSON.stringify(REQUEST)).request);
  const with_ = (over) => readRequest(JSON.stringify({ ...REQUEST, ...over }));
  assert.ok(with_({ steps: ['run this'] }).problem);
  assert.ok(with_({ values: [{ ...REQUEST.values[0], value: MADE_UP }] }).problem);
  assert.ok(with_({ values: [{ ...REQUEST.values[0], name: 'not a name' }] }).problem);
  assert.ok(with_({ values: [{ ...REQUEST.values[0], where: 'javascript:alert(1)' }] }).problem);
  assert.ok(with_({ values: [] }).problem);
});

test('a changed value replaces its own line, and one that cannot be held changes nothing', () => {
  const dir = project({ env: '# settings\r\nexport DATABASE_URL="old"\r\nOTHER=stays\r\nDATABASE_URL=older\r\n' });
  assert.equal(saveForThisComputer(dir, { DATABASE_URL: 'made up & quoted' }), undefined);
  assert.equal(envOf(dir), "# settings\r\nDATABASE_URL='made up & quoted'\r\nOTHER=stays\r\n");
  assert.match(saveForThisComputer(dir, { DATABASE_URL: 'a\'b"c' }), /cannot hold/);
  assert.equal(envOf(dir), "# settings\r\nDATABASE_URL='made up & quoted'\r\nOTHER=stays\r\n");
  assert.equal(quoted('two\nlines'), undefined);
});
