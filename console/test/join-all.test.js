'use strict';
const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const os = require('os');
const path = require('path');
const joinAll = require('../join-all');
const tokens = require('../tokens');

const sink = () => { const s = { text: '', write: (t) => { s.text += t; } }; return s; };
const home = () => fs.mkdtempSync(path.join(os.tmpdir(), 'join-all-'));
const NOW = Date.parse('2026-11-30T20:00:00Z');
const tokenFor = (n) => 'sns_repo_' + String(n).repeat(43).slice(0, 43);

// A machine with the builder maya signed in to gh, a projects folder, and what the service lists for her.
function world({ listed, folders = {}, orgs = [], projects = '/p/projects', refuseConnect = [], cloneStatus = 0 } = {}) {
  const calls = [];
  const exists = new Set();
  const remotes = {};
  for (const [dir, names] of Object.entries(folders)) {
    exists.add(dir);
    for (const [n, full] of Object.entries(names)) { exists.add(`${dir}/${n}/.git`); exists.add(`${dir}/${n}`); remotes[`${dir}/${n}`] = full; }
  }
  let id = 100;
  const ids = {};
  const io = {
    exec: (cmd, args, opts) => {
      calls.push({ cmd, args, opts });
      if (cmd === 'gh' && args[0] === 'api' && args[1] === 'user') return { status: 0, stdout: 'maya\n' };
      if (cmd === 'gh' && args[0] === 'auth') return { status: 0, stdout: 'gho_mayas\n' };
      if (cmd === 'gh' && args[1] === 'user/orgs') return { status: 0, stdout: orgs.join('\n') };
      if (cmd === 'gh' && args[0] === 'repo' && args[1] === 'clone') { if (cloneStatus === 0) { exists.add(args[3]); exists.add(`${args[3]}/.git`); remotes[args[3]] = args[2]; } return { status: cloneStatus, stdout: '' }; }
      return { status: 1, stdout: '' };
    },
    readdir: (d) => { if (!(d in folders)) throw new Error('no'); return Object.keys(folders[d]); },
    exists: (p) => exists.has(p.replace(/\\/g, '/')),
    remote: (d) => remotes[d.replace(/\\/g, '/')],
    fetch: async (url, init = {}) => {
      calls.push({ fetch: url, auth: init.headers && init.headers.authorization });
      if (url.endsWith('/v1/me/repos')) return { status: 200, json: async () => ({ repos: listed.map((fullName) => ({ fullName })) }) };
      const m = url.match(/\/v1\/repos\/([^/]+\/[^/]+)\/connect$/);
      if (m && listed.includes(m[1]) && !refuseConnect.includes(m[1])) { ids[m[1]] = ids[m[1]] || ++id; return { status: 200, json: async () => ({ token: tokenFor(ids[m[1]] % 10), repoId: ids[m[1]], fullName: m[1], machine: 'desk' }) }; }
      return { status: 404, json: async () => ({}) };
    },
  };
  return { io, calls, exists };
}

const setup = (over = {}) => {
  const env = { SIPNSHIP_HOME: home(), SIPNSHIP_URL: 'https://svc.test' };
  joinAll.writeState({ ...joinAll.readState(env), on: true, folders: ['/p/projects'], projects: '/p/projects', ...over }, env);
  return env;
};
const names = (env) => Object.values(joinAll.readState(env).joins).map((j) => j.fullName).sort();

test('it is off by default and a pass does nothing while off', async () => {
  const env = { SIPNSHIP_HOME: home() };
  assert.strictEqual(joinAll.readState(env).on, false);
  const w = world({ listed: ['maya/rooftop-garden'] });
  assert.deepStrictEqual(await joinAll.pass({ env, io: w.io, now: NOW }), []);
  assert.strictEqual(w.calls.length, 0);
});

test('only a Yes in the window on this screen turns it on; No, a closed window and a test run leave it off', () => {
  const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'folder-'));
  const go = (window) => { const env = { SIPNSHIP_HOME: home() }; const out = sink(); const on = joinAll.turnOn({ env, out, folders: [folder], window }); return { on, state: joinAll.readState(env), out: out.text }; };
  assert.strictEqual(go(() => false).on, false);
  assert.strictEqual(go(() => false).state.on, false);
  assert.strictEqual(go(() => undefined).state.on, false);
  assert.strictEqual(go(() => 'Yes').state.on, false);
  // The real window refuses from a test run, so nothing here could ever have been answered Yes.
  assert.strictEqual(go(undefined).state.on, false);
  const yes = go(() => true);
  assert.strictEqual(yes.on, true);
  assert.deepStrictEqual(yes.state.folders, [path.resolve(folder)]);
  assert.strictEqual(yes.state.projects, path.resolve(folder));
});

test('the window asks the join-all question in its own words, and says No is the default', () => {
  let asked;
  joinAll.turnOn({ env: { SIPNSHIP_HOME: home() }, out: sink(), folders: [os.tmpdir()], machine: "Maya's desktop", window: (a) => { asked = a; return false; } });
  assert.match(asked.sentence, /connect every project of yours that is on SipNShip/);
  assert.match(asked.sentence, /runs nothing from a project until you or your agent opens it/);
  assert.match(asked.sentence, /Say No and nothing changes/);
  assert.match(asked.title, /Maya's desktop/);
});

test('the folders named are real folders, never the whole disk or the whole home folder', () => {
  const out = sink();
  const env = { SIPNSHIP_HOME: home(), HOME: os.homedir(), USERPROFILE: os.homedir() };
  let asked = false;
  const window = () => { asked = true; return true; };
  for (const bad of [path.parse(os.tmpdir()).root, os.homedir(), 'relative/folder', path.join(os.tmpdir(), 'no-such-folder-here')]) {
    assert.strictEqual(joinAll.turnOn({ env, out, folders: [bad], window }), false, bad);
  }
  assert.strictEqual(joinAll.turnOn({ env, out, folders: [], window }), false);
  assert.strictEqual(asked, false);
  assert.strictEqual(joinAll.readState(env).on, false);
  // The folder for new projects is one of the folders named.
  assert.strictEqual(joinAll.turnOn({ env, out, folders: [os.tmpdir()], projects: path.join(os.tmpdir(), 'elsewhere'), window }), false);
});

test('it joins a project that is on SipNShip and in a named folder, and says so', async () => {
  const env = setup();
  const w = world({ listed: ['maya/rooftop-garden'], folders: { '/p/projects': { 'rooftop-garden': 'maya/rooftop-garden' } } });
  const said = await joinAll.pass({ env, io: w.io, machine: 'desk', now: NOW });
  assert.deepStrictEqual(names(env), ['maya/rooftop-garden']);
  assert.strictEqual(said[0].kind, 'joined');
  assert.strictEqual(tokens.find('maya/rooftop-garden', env).machine, 'desk');
  // It used the builder's own gh sign-in, and ran no clone.
  assert.ok(w.calls.some((c) => c.auth === 'Bearer gho_mayas'));
  assert.ok(!w.calls.some((c) => c.args && c.args[0] === 'repo'));
});

test('a repository in the folder that is not on SipNShip is never joined, listed as joined or fetched', async () => {
  const env = setup();
  const w = world({ listed: ['maya/rooftop-garden'], folders: { '/p/projects': { 'rooftop-garden': 'maya/rooftop-garden', 'old-experiment': 'maya/old-experiment', 'scratch': 'someone/scratch' } } });
  const said = await joinAll.pass({ env, io: w.io, machine: 'desk', now: NOW });
  assert.deepStrictEqual(names(env), ['maya/rooftop-garden']);
  assert.ok(!JSON.stringify(said).includes('old-experiment'));
  assert.ok(!JSON.stringify(joinAll.briefJoinAll(env)).includes('old-experiment'));
  assert.ok(!w.calls.some((c) => String(c.fetch).includes('old-experiment') || (c.args && c.args.includes('maya/old-experiment'))));
});

test('a project the builder cannot see is never joined, even if the service were to take the request', async () => {
  const env = setup();
  // Not in her list from the service: the service answers only with what her own sign-in can see.
  const w = world({ listed: [], folders: { '/p/projects': { secret: 'acme/secret' } } });
  assert.deepStrictEqual(await joinAll.pass({ env, io: w.io, now: NOW }), []);
  assert.deepStrictEqual(names(env), []);
  assert.ok(!w.calls.some((c) => String(c.fetch).includes('/connect')));
  // And a join the service refuses is said, not kept.
  const w2 = world({ listed: ['maya/rooftop-garden'], refuseConnect: ['maya/rooftop-garden'], folders: { '/p/projects': { 'rooftop-garden': 'maya/rooftop-garden' } } });
  const said = await joinAll.pass({ env, io: w2.io, now: NOW });
  assert.deepStrictEqual(said.map((s) => [s.kind, s.why]), [['refused', 'not-joined']]);
  assert.deepStrictEqual(names(env), []);
});

test('a project someone else added her to is offered, not joined, until she presses', async () => {
  const env = setup();
  const w = world({ listed: ['maya/rooftop-garden', 'jo/balcony-herbs'], folders: { '/p/projects': { 'rooftop-garden': 'maya/rooftop-garden', 'balcony-herbs': 'jo/balcony-herbs' } } });
  const said = await joinAll.pass({ env, io: w.io, machine: 'desk', now: NOW });
  assert.deepStrictEqual(names(env), ['maya/rooftop-garden']);
  assert.deepStrictEqual(said.filter((s) => s.kind === 'offered').map((s) => s.fullName), ['jo/balcony-herbs']);
  assert.deepStrictEqual(joinAll.briefJoinAll(env).offered, ['jo/balcony-herbs']);
  // Again: said once, still not joined, no fetch.
  assert.deepStrictEqual((await joinAll.pass({ env, io: w.io, now: NOW })).filter((s) => s.kind === 'offered'), []);
  assert.ok(!w.calls.some((c) => c.args && c.args[0] === 'repo'));
  // Her press.
  await joinAll.pass({ env, io: w.io, machine: 'desk', now: NOW, only: 'jo/balcony-herbs' });
  assert.deepStrictEqual(names(env), ['jo/balcony-herbs', 'maya/rooftop-garden']);
  assert.deepStrictEqual(joinAll.briefJoinAll(env).offered, []);
});

test('a project of her own organization counts as hers', async () => {
  const env = setup();
  const w = world({ listed: ['acme/garden-site'], orgs: ['acme'], folders: { '/p/projects': { 'garden-site': 'acme/garden-site' } } });
  await joinAll.pass({ env, io: w.io, now: NOW });
  assert.deepStrictEqual(names(env), ['acme/garden-site']);
});

test('a project connected from a phone is fetched into the one projects folder, with hooks off and nothing run', async () => {
  const env = setup();
  const w = world({ listed: ['maya/balcony-herbs'], folders: { '/p/projects': {} } });
  const said = await joinAll.pass({ env, io: w.io, machine: 'desk', now: NOW });
  const clone = w.calls.filter((c) => c.cmd === 'gh' && c.args[0] === 'repo');
  assert.strictEqual(clone.length, 1);
  assert.deepStrictEqual(clone[0].args, ['repo', 'clone', 'maya/balcony-herbs', path.join('/p/projects', 'balcony-herbs'), '--', '--template=', '--no-recurse-submodules']);
  assert.strictEqual(clone[0].opts.env.GIT_CONFIG_KEY_0, 'core.hooksPath');
  assert.strictEqual(clone[0].opts.env.GIT_CONFIG_VALUE_0, os.devNull);
  assert.strictEqual(clone[0].opts.env.GIT_TERMINAL_PROMPT, '0');
  // Nothing else ran: no install, script or git hook; only the sign-in reads and the clone.
  const ran = w.calls.filter((c) => c.cmd).map((c) => `${c.cmd} ${c.args[0]}`);
  assert.deepStrictEqual([...new Set(ran)].sort(), ['gh api', 'gh auth', 'gh repo']);
  assert.strictEqual(said[0].kind, 'fetched');
  assert.deepStrictEqual(names(env), ['maya/balcony-herbs']);
});

test('a fetch never writes over a folder that exists: the same project is joined there, another is refused', async () => {
  const env = setup();
  const w = world({ listed: ['maya/seed-swap', 'maya/rooftop-garden'], folders: { '/p/projects': { 'seed-swap': 'maya/other-thing' } } });
  // A plain folder with no git beside it, the same name as a listed project.
  w.exists.add(path.join('/p/projects', 'rooftop-garden').replace(/\\/g, '/'));
  const said = await joinAll.pass({ env, io: w.io, machine: 'desk', now: NOW });
  assert.deepStrictEqual(said.map((s) => [s.kind, s.fullName, s.why]), [['refused', 'maya/seed-swap', 'folder-other'], ['refused', 'maya/rooftop-garden', 'folder-other']]);
  assert.ok(!w.calls.some((c) => c.args && c.args[0] === 'repo'));
  assert.ok(!w.calls.some((c) => String(c.fetch).includes('/connect')));
  assert.deepStrictEqual(names(env), []);
  // The same project already there under another name is joined where it is.
  const w2 = world({ listed: ['maya/seed-swap'], folders: { '/p/projects': { 'seeds': 'maya/seed-swap' } } });
  assert.strictEqual((await joinAll.pass({ env, io: w2.io, now: NOW }))[0].folder, '/p/projects/seeds'.replace(/\//g, path.sep));
});

test('a failed clone is said and joins nothing; with no projects folder nothing is fetched', async () => {
  const env = setup();
  const said = await joinAll.pass({ env, io: world({ listed: ['maya/balcony-herbs'], folders: { '/p/projects': {} }, cloneStatus: 1 }).io, now: NOW });
  assert.deepStrictEqual(said.map((s) => [s.kind, s.why]), [['refused', 'clone-failed']]);
  assert.deepStrictEqual(names(env), []);
  const env2 = setup({ projects: '' });
  const w = world({ listed: ['maya/balcony-herbs'], folders: { '/p/projects': {} } });
  assert.deepStrictEqual((await joinAll.pass({ env: env2, io: w.io, now: NOW }))[0].why, 'no-folder');
  assert.ok(!w.calls.some((c) => c.args && c.args[0] === 'repo'));
});

test('a folder that cannot be read is said plainly', async () => {
  const env = setup({ folders: ['/p/projects', '/p/locked'] });
  const w = world({ listed: [], folders: { '/p/projects': {} } });
  const said = await joinAll.pass({ env, io: w.io, now: NOW });
  assert.deepStrictEqual(said.map((s) => [s.kind, s.folder]), [['unreadable', '/p/locked']]);
});

test('at most the day\'s limit join by themselves; the rest wait for the next day and it says so', async () => {
  const env = setup({ limit: 2 });
  const list = ['maya/a-one', 'maya/b-two', 'maya/c-three'];
  const w = world({ listed: list, folders: { '/p/projects': { 'a-one': list[0], 'b-two': list[1], 'c-three': list[2] } } });
  const first = await joinAll.pass({ env, io: w.io, now: NOW });
  assert.deepStrictEqual(names(env), ['maya/a-one', 'maya/b-two']);
  assert.deepStrictEqual(first.map((s) => s.kind), ['joined', 'joined', 'waiting']);
  assert.deepStrictEqual((await joinAll.pass({ env, io: w.io, now: NOW + 3600000 })).map((s) => s.kind), ['waiting']);
  assert.deepStrictEqual(names(env).length, 2);
  await joinAll.pass({ env, io: w.io, now: NOW + 26 * 3600000 });
  assert.strictEqual(names(env).length, 3);
});

test('undo disconnects that one project, leaves its folder and the others, and it is not joined again by itself', async () => {
  const env = setup();
  const w = world({ listed: ['maya/rooftop-garden', 'maya/balcony-herbs'], folders: { '/p/projects': { 'rooftop-garden': 'maya/rooftop-garden', 'balcony-herbs': 'maya/balcony-herbs' } } });
  await joinAll.pass({ env, io: w.io, machine: 'desk', now: NOW });
  const gone = [];
  const disconnect = async ({ repo, env: e }) => { gone.push(repo); tokens.remove(tokens.find(repo, e).repoId, e); };
  assert.strictEqual(await joinAll.undo({ repo: 'maya/balcony-herbs', env, out: sink(), now: NOW, disconnect }), 0);
  assert.deepStrictEqual(gone, ['maya/balcony-herbs']);
  assert.deepStrictEqual(names(env), ['maya/rooftop-garden']);
  assert.ok(w.exists.has('/p/projects/balcony-herbs'));
  await joinAll.pass({ env, io: w.io, now: NOW + 3600000 });
  assert.deepStrictEqual(names(env), ['maya/rooftop-garden']);
  // Pressing join brings it back.
  await joinAll.pass({ env, io: w.io, now: NOW + 7200000, only: 'maya/balcony-herbs' });
  assert.deepStrictEqual(names(env), ['maya/balcony-herbs', 'maya/rooftop-garden']);
  // A project this setting never joined is not its to undo.
  assert.strictEqual(await joinAll.undo({ repo: 'maya/never', env, out: sink(), disconnect }), 1);
});

test('turning it off stops new joins and leaves what was joined', async () => {
  const env = setup();
  const w = world({ listed: ['maya/rooftop-garden'], folders: { '/p/projects': { 'rooftop-garden': 'maya/rooftop-garden' } } });
  await joinAll.pass({ env, io: w.io, now: NOW });
  joinAll.turnOff({ env, out: sink() });
  assert.deepStrictEqual(names(env), ['maya/rooftop-garden']);
  const w2 = world({ listed: ['maya/balcony-herbs'] });
  assert.deepStrictEqual(await joinAll.pass({ env, io: w2.io, now: NOW }), []);
  assert.strictEqual(w2.calls.length, 0);
});

test('the listener asks for a round at most every ten minutes, and only while it is on', async () => {
  const env = setup();
  const w = world({ listed: ['maya/rooftop-garden'], folders: { '/p/projects': { 'rooftop-garden': 'maya/rooftop-garden' } } });
  assert.strictEqual((await joinAll.maybePass({ env, io: w.io, now: NOW })).length, 1);
  const w2 = world({ listed: ['maya/balcony-herbs'], folders: { '/p/projects': {} } });
  assert.deepStrictEqual(await joinAll.maybePass({ env, io: w2.io, now: NOW + 5 * 60000 }), []);
  assert.strictEqual(w2.calls.length, 0);
  assert.ok((await joinAll.maybePass({ env, io: w2.io, now: NOW + 11 * 60000 })).length > 0);
});
