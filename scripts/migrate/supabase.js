'use strict';
// The way in to a Supabase project's database with the command line already signed in on this computer
// (spec 050, "How it runs"). The database files and the link are laid out in a folder of the script's own, so
// nothing the change carries (its settings, its seeds, its scripts) is ever read by the tool, and the change
// cannot say which database it goes to.
const fs = require('fs');
const path = require('path');
const { run, json, valuesOf } = require('./tools');

const REF = /^[a-z0-9]{20}$/;

// files: every database file of the commit that will land, as [{ name, sql }].
function stage(dir, ref, files, localTemp) {
  fs.rmSync(dir, { recursive: true, force: true });
  const base = path.join(dir, 'supabase');
  fs.mkdirSync(path.join(base, 'migrations'), { recursive: true });
  fs.mkdirSync(path.join(base, '.temp'), { recursive: true });
  fs.writeFileSync(path.join(base, 'config.toml'), 'project_id = "sipnship-database"\n');
  fs.writeFileSync(path.join(base, '.temp', 'project-ref'), ref);
  // The address the tool kept for this same project, where it has one: some networks reach no other.
  const pooler = localTemp && path.join(localTemp, 'pooler-url');
  if (pooler && fs.existsSync(pooler)) {
    const url = fs.readFileSync(pooler, 'utf8');
    if (url.includes(`postgres.${ref}`)) fs.writeFileSync(path.join(base, '.temp', 'pooler-url'), url);
  }
  for (const f of files) fs.writeFileSync(path.join(base, 'migrations', f.name), f.sql);
}

function tool(program, dir) {
  // Anything in the environment that would point the tool somewhere else is taken out.
  const env = { ...process.env };
  for (const name of ['SUPABASE_PROJECT_ID', 'SUPABASE_PROJECT_REF', 'SUPABASE_WORKDIR', 'SUPABASE_DB_URL']) delete env[name];
  const call = (args, seconds) => run(program, args, { cwd: dir, env, seconds });
  let asked = 0;

  // One question the script wrote itself; the rows' `sipnship_found` values, or null when it was not answered.
  const ask = (selects) => {
    asked += 1;
    const file = `question-${asked}.sql`;
    fs.writeFileSync(path.join(dir, file), `${["select 'answered' as sipnship_found", ...selects].join('\nunion all\n')};\n`);
    const r = call(['db', 'query', '--linked', '--output', 'json', '--file', file]);
    const found = r.ok ? valuesOf(json(r.out), 'sipnship_found') : [];
    return found.includes('answered') ? found : null;
  };

  return {
    // 'ready', or why there is no way in: 'signed-out' or 'unseen'.
    wayIn(ref) {
      const r = call(['projects', 'list', '--output', 'json']);
      const list = r.ok ? json(r.out) : undefined;
      if (list === undefined) return 'signed-out';
      return JSON.stringify(list).includes(`"${ref}"`) ? 'ready' : 'unseen';
    },
    // The versions the database's own record lists as applied, among these; null when it cannot be read.
    applied(versions) {
      const ledger = ask(["select 'ledger' where to_regclass('supabase_migrations.schema_migrations') is not null"]);
      if (!ledger) return null;
      if (!ledger.includes('ledger')) return [];
      const rows = ask([`select 'version:' || version from supabase_migrations.schema_migrations where version in (${versions.map((v) => `'${v}'`).join(', ')})`]);
      return rows && rows.filter((v) => v.startsWith('version:')).map((v) => v.slice(8));
    },
    // Which of these new things the database has, by key; null when it cannot be read. Every name was read
    // as a plain one (only-adds.js), so it is safe between quotes.
    has(objects) {
      const where = {
        table: (o) => `information_schema.tables where table_schema = 'public' and table_name = '${o.table}'`,
        column: (o) => `information_schema.columns where table_schema = 'public' and table_name = '${o.table}' and column_name = '${o.name}'`,
        index: (o) => `pg_indexes where schemaname = 'public' and indexname = '${o.name}'`,
        type: (o) => `pg_type t join pg_namespace n on n.oid = t.typnamespace where n.nspname = 'public' and t.typname = '${o.name}'`,
        value: (o) => `pg_enum e join pg_type t on t.oid = e.enumtypid join pg_namespace n on n.oid = t.typnamespace where n.nspname = 'public' and t.typname = '${o.type}' and e.enumlabel = '${o.name}'`,
        secured: (o) => `pg_class c join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public' and c.relname = '${o.table}' and c.relrowsecurity`,
      };
      if (!objects.length) return [];
      const rows = ask(objects.map((o) => `select '${keyOf(o)}' where exists (select 1 from ${where[o.kind](o)})`));
      return rows && rows.filter((v) => v !== 'answered');
    },
    // The database files the tool says it would apply; null when the dry run failed.
    wouldApply() {
      const r = call(['db', 'push', '--linked', '--dry-run']);
      return r.ok ? [...new Set(`${r.out}\n${r.err}`.match(/\d+_[A-Za-z0-9_.-]*?\.sql/g) || [])].sort() : null;
    },
    // Once, never tried again on its own.
    apply() { return call(['db', 'push', '--linked', '--yes'], 300); },
  };
}

const keyOf = (o) => [o.kind, o.table || o.type || '', o.name || ''].join(':');

module.exports = { REF, stage, tool, keyOf };
