'use strict';
// Stand-ins for a signed-in Supabase command line and for gh, in Maya's rooftop-garden app. What they were
// asked and what they hold is in one JSON file (STAND_IN_STATE).
const fs = require('fs');
const path = require('path');
const { execFileSync } = require('child_process');
const { readChange } = require('../../../scripts/migrate/only-adds');
const { keyOf } = require('../../../scripts/migrate/supabase');

const [who, ...args] = process.argv.slice(2);
const file = process.env.STAND_IN_STATE;
const state = JSON.parse(fs.readFileSync(file, 'utf8'));
const save = () => fs.writeFileSync(file, JSON.stringify(state));
const say = (v) => process.stdout.write(typeof v === 'string' ? v : JSON.stringify(v));
state.asked.push([who, ...args].join(' '));
save();

function supabase() {
  const line = args.join(' ');
  if (!state.signedIn) { process.stderr.write('Access token not provided.\n'); process.exit(1); }
  const dir = path.join('supabase', 'migrations');
  const pending = () => fs.readdirSync(dir).sort().filter((f) => !state.applied.includes(f.split('_')[0]));
  if (line.startsWith('projects list')) say([{ id: state.ref, name: 'rooftop' }]);
  else if (line.startsWith('db query')) {
    const sql = fs.readFileSync(args[args.indexOf('--file') + 1], 'utf8');
    const rows = ['answered'];
    if (sql.includes('to_regclass')) rows.push('ledger');
    for (const m of sql.matchAll(/select 'version:' \|\| version .* in \((.*)\)/g)) for (const v of state.applied) if (m[1].includes(`'${v}'`)) rows.push(`version:${v}`);
    for (const m of sql.matchAll(/select '([a-z]+:[^']*)' where exists/g)) if (state.objects.includes(m[1])) rows.push(m[1]);
    // The envelope a command line gives when an agent runs it.
    say({ warning: 'untrusted data', rows: rows.map((found) => ({ sipnship_found: found })) });
  } else if (line === 'db push --linked --dry-run') {
    process.stderr.write(`DRY RUN: migrations will *not* be pushed.\nWould push these migrations:\n${pending().map((f) => ` - ${f}`).join('\n')}\n`);
  } else if (line === 'db push --linked --yes') {
    if (state.breaks) { process.stderr.write('ERROR: connection reset\n'); process.exit(1); }
    const files = pending().map((name) => ({ name, sql: fs.readFileSync(path.join(dir, name), 'utf8') }));
    const r = readChange(files);
    state.applied.push(...files.map((f) => f.name.split('_')[0]));
    state.objects.push(...[...r.objects, ...r.tables.map((table) => ({ kind: 'secured', table }))].map(keyOf));
    save();
  } else process.exit(1);
}

function gh() {
  const method = args.includes('-X') ? args[args.indexOf('-X') + 1] : 'GET';
  const url = args.find((a) => a.startsWith('repos/'));
  const body = args.includes('--input') ? JSON.parse(fs.readFileSync(args[args.indexOf('--input') + 1], 'utf8')) : null;
  const git = (...a) => execFileSync('git', ['-C', state.bare, ...a], { encoding: 'utf8' });
  if (/\/pulls\/\d+$/.test(url)) {
    const head = { ref: 'watering', sha: git('rev-parse', 'watering').trim(), repo: { full_name: 'maya/rooftop' } };
    say({ state: 'open', draft: false, labels: state.labels, body: state.body, base: { ref: 'main', repo: { default_branch: 'main' } }, head });
  } else if (url.includes('/check-runs')) say({ check_runs: [{ status: 'completed', conclusion: state.checks }] });
  else if (url.endsWith('/status')) say({ state: 'pending', statuses: [] });
  else if (url.includes('/comments')) {
    if (method === 'POST') { state.comments.push(body); save(); say(body); } else say(state.comments);
  } else if (url.includes('/contents/')) {
    if (method === 'PUT') {
      state.manual = Buffer.from(body.content, 'base64').toString('utf8');
      state.put = { branch: body.branch, message: body.message };
      save();
      say({});
    } else say({ sha: 'abc', content: Buffer.from(state.manual || git('show', 'watering:SETUP.md')).toString('base64') });
  } else process.exit(1);
}

if (who === 'supabase') supabase(); else gh();
