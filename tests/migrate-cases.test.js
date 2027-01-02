'use strict';
// specs/050: a held change whose database file only adds is run, confirmed and recorded with no ask. Maya's
// rooftop-garden app, a stand-in for the signed-in database tool (tests/fixtures/migrate/stand-in.js).
const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { execFileSync, spawnSync } = require('child_process');
const { readChange } = require('../scripts/migrate/only-adds');
const record = require('../scripts/migrate/record');

const RUN = path.join(__dirname, '..', 'scripts', 'migrate', 'run.js');
const STAND_IN = path.join(__dirname, 'fixtures', 'migrate', 'stand-in.js');
const REF = 'abcdefghijklmnopqrst';
const FILE = '0002_watering_days.sql';
const SQL = `-- which days each planter is watered
create table watering_days (id bigint primary key, planter_id bigint references planters (id), day text not null);
alter table watering_days enable row level security;
alter table planters add column note text default 'none';
`;
const MANUAL = '# Setup\n\n## Migrations run\n\n| Migration | Ran in production |\n|---|---|\n| `0001_planters` | 2026-12-01 |\n\n## Services\n';
const allow = (sql) => readChange([{ name: 'x.sql', sql }]);
const secured = 'create table beds (id int); alter table beds enable row level security;';

test('only adds: what is allowed', () => {
  for (const sql of [
    SQL,
    secured,
    'alter table public.planters add column a int, add column if not exists b timestamptz default null, add c numeric(6,2) default -1.5;',
    'create index planters_bed on planters (bed_id desc nulls last);',
    `${secured} create unique index beds_one on beds (lower(id::text)) where id > 0; create policy "own beds" on beds for select using (true); grant select, insert on table beds to anon, authenticated;`,
    "create type mood as enum ('dry', 'wet'); alter type mood add value if not exists 'soaked' after 'wet'; comment on table planters is 'one pot';",
    '/* a /* nested */ note; drop table planters; */ -- drop table planters',
  ]) assert.deepStrictEqual(allow(sql).yes, [], sql);
});

test('only adds: everything else needs a yes', () => {
  for (const sql of [
    'drop table planters;',
    'alter table planters drop column note;',
    'alter table planters rename to pots;',
    'alter table planters alter column note type int;',
    "update planters set note = 'x';",
    'insert into planters values (1);',
    'delete from planters;',
    'truncate planters;',
    'alter table planters add column a int not null default 1;',
    'alter table planters add column a timestamptz default now();',
    'alter table planters add column a serial;',
    'alter table planters add column a int references beds (id);',
    'alter table planters add column a int unique;',
    'alter table planters add constraint c check (id > 0);',
    'alter table planters add column a int, drop column b;',
    'alter table planters disable row level security;',
    'alter table planters enable row level security;',
    'create table beds (id int);',
    `${secured} create table copies (like planters);`,
    'create unique index u on planters (name);',
    'create index i on planters (lower(name));',
    'create index on planters (name);',
    'create policy p on planters for select using (true);',
    'grant select on planters to anon;',
    'create view v as select 1;',
    'create function f() returns int language sql as $$ select 1 $$;',
    'create trigger t after insert on planters execute function f();',
    'do $$ begin delete from planters; end $$;',
    "create type t as enum ('a'); comment on table planters is null;",
    'create table auth.beds (id int); alter table auth.beds enable row level security;',
    "select e'a\\'; drop table planters; --';",
    "comment on table planters is 'unclosed;",
    '\\! echo hello',
    `${secured}\u00a0drop table planters;`,
  ]) assert.notDeepStrictEqual(allow(sql).yes, [], sql);
});

test('the manual line says the day it ran', () => {
  const marked = record.markRun(MANUAL, [FILE], '2027-01-01');
  assert.match(marked, /\| `0001_planters` \| 2026-12-01 \|\n\| `0002_watering_days` \| 2027-01-01 \|\n\n## Services/);
  assert.strictEqual(record.markRun('| `0002_watering_days` | Not yet run |', [FILE], '2027-01-01'), '| `0002_watering_days` | Done 2027-01-01 |');
  assert.strictEqual(record.recorded(MANUAL, [FILE]), false);
  assert.strictEqual(record.recorded(marked, [FILE]), true);
  assert.strictEqual(record.recorded('Run `0002_watering_days` next.', [FILE]), false);
});

// A project with a held change that adds a database file, and the stand-ins first on the path.
function fixture(change = {}) {
  const top = fs.mkdtempSync(path.join(os.tmpdir(), 'rooftop-')).replace(/\\/g, '/');
  const bare = `${top}/github.com/maya/rooftop.git`;
  const project = `${top}/project`;
  const git = (...a) => execFileSync('git', ['-c', 'user.name=maya', '-c', 'user.email=maya@example.test', '-c', 'core.autocrlf=false', '-C', project, ...a], { encoding: 'utf8' });
  const write = (name, text) => { const f = path.join(project, name); fs.mkdirSync(path.dirname(f), { recursive: true }); fs.writeFileSync(f, text); };
  execFileSync('git', ['init', '-q', '--bare', '-b', 'main', bare]);
  execFileSync('git', ['init', '-q', '-b', 'main', project]);
  write('SETUP.md', MANUAL);
  write('supabase/migrations/0001_planters.sql', 'create table planters (id bigint);\n');
  write('.gitignore', 'supabase/.temp/\n');
  git('add', '-A');
  git('commit', '-qm', 'start');
  git('remote', 'add', 'origin', bare);
  git('push', '-q', 'origin', 'main');
  git('checkout', '-qb', 'watering');
  write(`supabase/migrations/${FILE}`, change.sql || SQL);
  git('add', '-A');
  git('commit', '-qm', 'watering days');
  git('push', '-q', 'origin', 'watering');
  git('checkout', '-q', 'main');
  write('supabase/.temp/project-ref', REF);
  const bin = `${top}/bin`;
  fs.mkdirSync(bin);
  for (const who of ['supabase', 'gh']) {
    fs.writeFileSync(`${bin}/${who}`, `#!/bin/sh\nexec "${process.execPath.replace(/\\/g, '/')}" "${STAND_IN.replace(/\\/g, '/')}" ${who} "$@"\n`, { mode: 0o755 });
    fs.writeFileSync(`${bin}/${who}.cmd`, `@"${process.execPath}" "${STAND_IN}" ${who} %*\r\n`);
  }
  const stateFile = `${top}/state.json`;
  fs.writeFileSync(stateFile, JSON.stringify({ bare, ref: REF, signedIn: true, applied: ['0001'], objects: [], comments: [], labels: [], body: '', checks: 'success', asked: [], ...change }));
  const env = { ...process.env, SIPNSHIP_HOME: `${top}/home`, STAND_IN_STATE: stateFile };
  const old = env.PATH || env.Path;
  delete env.Path;
  env.PATH = `${path.resolve(bin)}${path.delimiter}${old}`;
  return () => {
    const r = spawnSync(process.execPath, [RUN, '7'], { cwd: project, env, encoding: 'utf8' });
    const state = JSON.parse(fs.readFileSync(stateFile, 'utf8'));
    return { code: r.status, out: r.stdout + r.stderr, state, pushes: state.asked.filter((a) => a === 'supabase db push --linked --yes').length };
  };
}

test('a held change that only adds is applied, confirmed and recorded with no ask', () => {
  const go = fixture();
  const first = go();
  assert.strictEqual(first.code, 0, first.out);
  assert.match(first.out, /^done: the database was updated and confirmed/);
  assert.strictEqual(first.pushes, 1);
  assert.strictEqual(first.state.comments.length, 1);
  assert.match(first.state.comments[0].body, /it now has a new table, watering_days and a new column, note, on planters\. Nothing already stored was changed/);
  assert.match(first.state.manual, /\| `0002_watering_days` \| \d{4}-\d\d-\d\d \|/);
  assert.strictEqual(first.state.put.branch, 'watering');
  // Run again: the database is asked, nothing is applied twice and nothing is said twice.
  const again = go();
  assert.strictEqual(again.code, 0, again.out);
  assert.strictEqual(again.pushes, 1);
  assert.strictEqual(again.state.comments.length, 1);
});

test('what is not safe to run is left held and the database is not touched', () => {
  for (const [change, code, say] of [
    [{ sql: 'alter table planters drop column note;\n' }, 2, /needs your yes/],
    [{ labels: [{ name: 'queue:hold' }] }, 2, /held for you to read/],
    [{ checks: 'failure' }, 2, /checks have not all passed/],
    [{ signedIn: false }, 3, /not signed in/],
    [{ ref: 'zzzzzzzzzzzzzzzzzzzz' }, 3, /cannot see the project/],
    [{ objects: ['table:watering_days:'] }, 2, /already has something/],
    [{ applied: ['0001', '0002'] }, 2, /may differ/],
    [{ breaks: true }, 4, /did not finish/],
  ]) {
    const r = fixture(change)();
    assert.strictEqual(r.code, code, r.out);
    assert.match(r.out, say);
    assert.strictEqual(r.state.comments.length, 0);
    assert.strictEqual(r.state.manual, undefined);
    assert.strictEqual(r.pushes, change.breaks ? 1 : 0);
  }
});

test('an update that did not finish is not tried again on its own', () => {
  const go = fixture({ breaks: true });
  go();
  const again = go();
  assert.strictEqual(again.code, 4, again.out);
  assert.match(again.out, /did not finish before/);
  assert.strictEqual(again.pushes, 1);
});
