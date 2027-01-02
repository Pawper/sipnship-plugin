#!/usr/bin/env node
'use strict';
// Runs a held change's database files for the builder, when they only add (spec 050). Run from the project's
// folder: node run.js PULL_REQUEST. It looks for a way in, does a dry run, applies once, confirms from the
// database, says on the change what ran and marks the manual's line, on the change's branch.
// The first line it prints starts with what happened: done, held, no way in, or failed. Exit 0, 2, 3, 4.
const fs = require('fs');
const os = require('os');
const path = require('path');
const crypto = require('crypto');
const { find, run, json } = require('./tools');
const { readChange } = require('./only-adds');
const supabase = require('./supabase');
const record = require('./record');

const FOLDER = 'supabase/migrations';
class Stop extends Error { constructor(code, word, why) { super(`${word}: ${why}`); this.code = code; } }
const held = (why) => new Stop(2, 'held', why);
const noWay = (why) => new Stop(3, 'no way in', why);
const failed = (why) => new Stop(4, 'failed', why);

const root = process.cwd();
const home = process.env.SIPNSHIP_HOME || path.join(os.homedir(), '.sipnship');

function need(name) {
  const program = find(name, { not: [root] });
  if (!program) throw noWay(`${name === 'supabase' ? 'the Supabase command line' : name} is not installed on this computer`);
  return program;
}

function git(args, optional) {
  const r = run(need('git'), args, { cwd: root, seconds: 120 });
  if (!r.ok && !optional) throw failed(`git ${args[0]} did not answer`);
  return r.ok ? r.out : null;
}

function gh(args) {
  const r = run(need('gh'), ['api', ...args], { cwd: root });
  const value = r.ok ? json(r.out) : undefined;
  if (value === undefined) throw failed('GitHub did not answer');
  return value;
}

// The main checkout holds the builder's private link to their database; a worktree of a change does not.
function mainCheckout() {
  const common = git(['rev-parse', '--git-common-dir']).trim();
  return path.dirname(path.resolve(root, common));
}

// Which database: this computer's private link, or what main says. Never what the change being run says.
function projectRef(main, base) {
  const linked = path.join(main, 'supabase', '.temp', 'project-ref');
  const tracked = git(['ls-files', 'supabase/.temp/project-ref'], true);
  let ref = '';
  if (fs.existsSync(linked) && !(tracked || '').trim()) ref = fs.readFileSync(linked, 'utf8');
  if (!ref) ref = git(['show', `origin/${base}:supabase/.temp/project-ref`], true) || '';
  if (!ref) ref = (json(git(['show', `origin/${base}:.claude/project-drive.json`], true) || '') || {}).supabaseProjectRef || '';
  ref = String(ref).trim();
  if (!supabase.REF.test(ref)) throw noWay('this computer does not say which Supabase project is this one\'s: link it once with the signed-in tool, from the project\'s own folder');
  return ref;
}

function manualPath(main) {
  let text = '';
  try { text = fs.readFileSync(path.join(main, 'scripts', 'ci', 'setup-paths.txt'), 'utf8'); } catch { /* the usual one */ }
  const line = /^manual[ \t]+(\S+)/m.exec(text);
  return line ? line[1] : 'SETUP.md';
}

// Ready in every other way: open, not held for the builder to read, and its checks pass.
function mustBeReady(repo, pull) {
  if (pull.state !== 'open' || pull.draft) throw held('the change is not open and ready');
  if (pull.base.ref !== pull.base.repo.default_branch) throw held('the change does not go into the main branch');
  if (!pull.head.repo || pull.head.repo.full_name !== repo) throw held('the change comes from a copy of the project, not from the project');
  if ((pull.labels || []).some((l) => l.name === 'queue:hold') || /^Queue:[ \t]*hold/im.test(pull.body || '')) throw held('the change is held for you to read first');
  const runs = gh([`repos/${repo}/commits/${pull.head.sha}/check-runs?per_page=100`]).check_runs || [];
  const bad = runs.filter((c) => c.status !== 'completed' || !['success', 'neutral', 'skipped'].includes(c.conclusion));
  const status = gh([`repos/${repo}/commits/${pull.head.sha}/status`]);
  if (!runs.length && !(status.statuses || []).length) throw held('the change has no checks yet');
  if (bad.length || ((status.statuses || []).length && status.state !== 'success')) throw held('the change\'s checks have not all passed');
}

function lock(dir) {
  const file = path.join(dir, 'running');
  fs.mkdirSync(dir, { recursive: true });
  try { fs.writeFileSync(file, String(process.pid), { flag: 'wx' }); } catch {
    const other = Number(fs.readFileSync(file, 'utf8'));
    let alive = false;
    try { process.kill(other, 0); alive = true; } catch { /* gone */ }
    if (alive) throw held('another update of this database is running');
    fs.writeFileSync(file, String(process.pid));
  }
  return () => fs.rmSync(file, { force: true });
}

// Say what ran on the change, once, and mark the manual's line on the change's branch.
function leaveRecord(repo, number, pull, manualFile, files, objects, dir) {
  const now = new Date();
  const post = (name, method, url, body) => {
    const file = path.join(dir, name);
    fs.writeFileSync(file, JSON.stringify(body));
    return gh(['-X', method, url, '--input', file]);
  };
  const said = gh([`repos/${repo}/issues/${number}/comments?per_page=100`]);
  const prints = files.map((f) => f.sha.slice(0, 12));
  if (!said.some((c) => c.body.includes(record.MARK) && prints.every((p) => c.body.includes(p)))) {
    post('comment.json', 'POST', `repos/${repo}/issues/${number}/comments`, { body: record.comment(files, objects, now) });
  }
  const url = `repos/${repo}/contents/${manualFile}`;
  const kept = gh([`${url}?ref=${pull.head.ref}`]);
  const text = Buffer.from(kept.content, 'base64').toString('utf8');
  const marked = record.markRun(text, files.map((f) => f.name), record.day(now));
  if (marked !== text) {
    post('manual.json', 'PUT', url, {
      message: `Mark the database change as run on ${record.day(now)}`,
      content: Buffer.from(marked, 'utf8').toString('base64'),
      sha: kept.sha,
      branch: pull.head.ref,
    });
  }
}

function main(number) {
  if (!/^\d+$/.test(number || '')) throw failed('usage: run.js PULL_REQUEST');
  const remote = git(['remote', 'get-url', 'origin']).trim();
  const repo = (/github\.com[:/]([A-Za-z0-9_.-]+\/[A-Za-z0-9_.-]+?)(\.git)?\/?$/.exec(remote) || [])[1];
  if (!repo) throw failed('this folder is not a GitHub project');
  const pull = gh([`repos/${repo}/pulls/${number}`]);
  const base = pull.base.ref;
  const head = pull.head.sha;
  if (!/^[A-Za-z0-9_./-]+$/.test(`${base}${pull.head.ref}`)) throw held('the branch has a name the script does not pass on');
  git(['fetch', '-q', 'origin', base, pull.head.ref]);

  const changed = git(['diff', '--no-renames', '--name-status', `origin/${base}...${head}`, '--', FOLDER]).split('\n').filter(Boolean).map((l) => l.split('\t'));
  if (!changed.length) { console.log('done: the change has no database files to run'); return; }
  if (changed.some(([kind]) => kind !== 'A')) throw held('the change edits or removes a database file that is already there; the fix is a new file');
  const added = changed.map(([, file]) => file.slice(FOLDER.length + 1)).sort();
  if (added.some((name) => !/^\d+_[A-Za-z0-9_.-]*\.sql$/.test(name))) throw held(`a new file under ${FOLDER} is not named as a database file`);
  const main_ = mainCheckout();
  const manualFile = manualPath(main_);
  if (record.recorded(git(['show', `${head}:${manualFile}`], true) || '', added)) { console.log('done: the manual already says these ran'); return; }
  mustBeReady(repo, pull);

  const read = (name) => git(['show', `${head}:${FOLDER}/${name}`]);
  const files = added.map((name) => { const sql = read(name); return { name, sql, sha: crypto.createHash('sha256').update(sql).digest('hex') }; });
  const reading = readChange(files);
  if (reading.yes.length) throw held(`this needs your yes before it runs.\n${reading.yes.map((y) => `- ${y.file}: ${y.why}`).join('\n')}`);

  const ref = projectRef(main_, base);
  const program = need('supabase');
  const dir = path.join(home, 'database', ref);
  const unlock = lock(dir);
  try {
    const work = path.join(dir, 'work');
    const all = git(['ls-tree', '--name-only', head, `${FOLDER}/`]).split('\n').filter((f) => f.endsWith('.sql')).map((f) => f.slice(FOLDER.length + 1));
    supabase.stage(work, ref, all.map((name) => ({ name, sql: read(name) })), path.join(main_, 'supabase', '.temp'));
    const db = supabase.tool(program, work);
    const way = db.wayIn(ref);
    if (way === 'signed-out') throw noWay('the Supabase command line is not signed in');
    if (way === 'unseen') throw noWay(`the account signed in on this computer cannot see the project ${ref}`);

    const logFile = path.join(dir, 'applied.json');
    let log = {};
    try { log = JSON.parse(fs.readFileSync(logFile, 'utf8')); } catch { /* the first */ }
    const versions = added.map((name) => name.split('_')[0]);
    const before = db.applied(versions);
    if (!before) throw noWay('the database did not answer a read-only question');
    const wanted = [...reading.objects, ...reading.tables.map((table) => ({ kind: 'secured', table }))];
    if (before.length) {
      if (before.length !== versions.length) throw failed('only some of the change\'s database files are in the database');
      if (files.some((f) => !log[f.name] || log[f.name] !== f.sha)) throw held('the database already has a file under this number that may differ from this one; the fix is a new file');
    } else {
      // "Create if missing" on something already there would change nothing and still look done.
      const there = db.has(reading.objects);
      if (!there) throw noWay('the database did not answer a read-only question');
      if (there.length) throw held('the database already has something this change says is new, so what it would do there cannot be told');
      const would = db.wouldApply();
      if (!would) throw failed('the dry run did not finish');
      if (would.join('\n') !== added.join('\n')) throw held(`the dry run would apply ${would.join(', ') || 'nothing'}, not just this change's files`);
      if (files.some((f) => (log.failed || []).includes(f.sha))) throw failed('this update did not finish before, and it is not tried again on its own; the fix is a new or changed file');
      for (const f of files) log[f.name] = f.sha;
      fs.writeFileSync(logFile, JSON.stringify(log, null, 2));
      const ran = db.apply();
      fs.writeFileSync(path.join(dir, 'last-run.log'), `${ran.out}\n${ran.err}`);
      if (!ran.ok) {
        fs.writeFileSync(logFile, JSON.stringify({ ...log, failed: [...(log.failed || []), ...files.map((f) => f.sha)] }, null, 2));
        throw failed('the database update did not finish; nothing is landed, and it is not tried again on its own');
      }
    }
    const after = db.applied(versions);
    const there = db.has(wanted);
    if (!after || !there || after.length !== versions.length || new Set(there).size !== new Set(wanted.map(supabase.keyOf)).size) {
      throw failed('the database does not show everything the change adds; nothing is landed');
    }
    // The line is marked only while the branch still carries the files that ran.
    git(['fetch', '-q', 'origin', pull.head.ref]);
    if (git(['diff', '--name-only', head, `origin/${pull.head.ref}`, '--', FOLDER]).trim()) throw failed('the change\'s database files were changed while they ran; the line is not marked');
    leaveRecord(repo, number, pull, manualFile, files, reading.objects, dir);
    console.log(`done: the database was updated and confirmed (${added.join(', ')}); the change says so and ${manualFile} is marked on its branch`);
  } finally { unlock(); }
}

try { main(process.argv[2]); } catch (e) {
  if (!(e instanceof Stop)) throw e;
  console.log(e.message);
  process.exitCode = e.code;
}
