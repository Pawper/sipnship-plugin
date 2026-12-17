'use strict';
// Prints one line per case for the "a Hermes round on a hosted model" block. Argument: an empty folder to build in.
// The whole round on the installed Hermes (hermes-run.py), in one rounds folder, in the order hosted, local, hosted: the hosted choice is
// glm-5.3 on nebius with a made-up key and the provider's address (NEBIUS_BASE_URL) pointed at a stand-in on 127.0.0.1; the local one is a
// second stand-in. Each hosted stand-in has the agent call all four file tools and one the fence refuses, so the replies Hermes sends back
// (and so every later request) are read as well as the first. Nothing real is called and no real key is used; the Hermes root is a throwaway
// folder. With no Hermes installed this prints nothing, and the block says so itself. Maya's rooftop-garden app is the project.

process.env.GIT_AUTHOR_NAME = process.env.GIT_COMMITTER_NAME = 'Maya';
process.env.GIT_AUTHOR_EMAIL = process.env.GIT_COMMITTER_EMAIL = 'maya@example.com';
const os = require('os');
const { say, project, base, fs, path, git } = require('./hermes-fake-project.js')(process.argv[2]);
const stand = require('./hermes-stand-in-model.js');
const rounds = path.join(base, 'rounds');
process.env.SIPNSHIP_HERMES_ROUNDS_HOME = rounds;
const round = require('../scripts/drive/hermes-round.js');
if (!fs.existsSync(round.hermesPython().python)) process.exit(0);

const KEY = 'made-up-not-a-key-4732';
const home = project('project', true);
const NAMED = 'packages/garden/src/gardener.ts';
const TEST = 'packages/garden/test/gardener.test.ts';
// The project's own text holds this account's name and a path under its home, as a real project's may: the model must be told it exactly, and
// an agent that writes it back must write it exactly. Only what the tools add (their paths, their words) is hidden.
const ME = os.userInfo().username;
const HOME_BEDS = `${os.homedir().replace(/\\/g, '/')}/beds`;
const SOURCE = `export const gardener = '${ME}';\n// beds are read from ${HOME_BEDS}\nexport const note = 1;\n`;
const WRITTEN = `it('reads ${HOME_BEDS}', () => { if ('${ME}' !== '${ME}') throw new Error('no'); });\n`;
fs.mkdirSync(path.dirname(path.join(home, NAMED)), { recursive: true });
fs.writeFileSync(path.join(home, NAMED), SOURCE);
// A package file and a lock file, so that Hermes gives the project the same prompt a real project gets (its Workspace block, with the root).
fs.writeFileSync(path.join(home, 'package.json'), JSON.stringify({ name: 'rooftop-garden', scripts: { test: 'vitest run' } }, null, 2) + '\n');
fs.writeFileSync(path.join(home, 'package-lock.json'), JSON.stringify({ name: 'rooftop-garden', lockfileVersion: 3, packages: {} }, null, 2) + '\n');
git(home, 'add', '-A');
git(home, 'commit', '-q', '-m', 'the gardener');
const lineFor = (first) => {
  const line = JSON.parse(fs.readFileSync(path.join(__dirname, 'fixtures', 'workflow-line.txt'), 'utf8').trim());
  line.kinds['small-change'].first = first;
  line.kinds['small-change'].second = { harness: 'claude', provider: 'anthropic', model: 'haiku', effort: 'medium', thinking: true };
  return JSON.stringify(line);
};
const HOSTED = lineFor({ harness: 'hermes', provider: 'nebius', model: 'glm-5.3' });
const LOCAL = lineFor({ harness: 'hermes', provider: 'local', model: 'local' });
const ISSUE = (number) => ({ number, title: 'Water the herb bed on a schedule', body: `The herb bed is watered once a day. It should follow the schedule Maya sets. Change ${NAMED}.`, open: true, pull: false });
const opened = [];
const flat = (s) => String(s).replace(/\\\\/g, '/').replace(/\\/g, '/').toLowerCase();
// A read, two searches, a patch, a write, and a read the fence refuses (a file outside the copy, named relatively): then one sentence.
const TOOLS = [
  { call: [{ name: 'read_file', args: { path: NAMED } }] },
  { call: [{ name: 'search_files', args: { pattern: 'beds', path: 'packages' } }] },
  { call: [{ name: 'search_files', args: { pattern: '*.ts', target: 'files', path: 'packages' } }] },
  { call: [{ name: 'patch', args: { path: NAMED, old_string: 'note = 1', new_string: 'note = 2' } }] },
  { call: [{ name: 'write_file', args: { path: TEST, content: WRITTEN } }] },
  { call: [{ name: 'read_file', args: { path: '../outside.txt' } }] },
  { text: 'Watering now follows the schedule.' },
];

(async () => {
  const results = [];
  for (const [number, kind] of [[61, 'hosted'], [62, 'local'], [63, 'hosted']]) {
    const model = await stand.start(kind === 'hosted' ? TOOLS : [{ text: 'Watering now follows the schedule.' }]);
    if (kind === 'hosted') { process.env.NEBIUS_API_KEY = KEY; process.env.NEBIUS_BASE_URL = model.url; }
    const deps = { readIssue: () => ISSUE(number), choiceLine: () => (kind === 'hosted' ? HOSTED : LOCAL), ciRunsTests: () => true, budget: 120, grace: 30,
      open: (root, copy, o) => { opened.push(o); return { opened: true, pull: 40 + number, sentence: 'SipNShip opened a change.', copy }; } };
    if (kind === 'local') deps.resolveModel = async () => ({ provider: 'ollama', model: 'stand-in', base_url: model.url, context: 64000, thinks: false });
    const r = await round.runRound(home, number, deps);
    const run = r.ledger ? round.readRun(r.ledger.result) : {};
    results.push({ kind, r, run, raw: model.raw.slice() });
    await model.close();
  }
  const profile = path.join(rounds, 'profiles', 'sipnship-rounds');
  const hosted = results.filter((x) => x.kind === 'hosted');
  const local = results[1];
  const chat = hosted.flatMap((x) => x.raw.filter((q) => q.method === 'POST' && /\/chat\/completions/.test(q.url)));
  const bodies = chat.map((q) => JSON.parse(q.body));
  const all = hosted.flatMap((x) => x.raw);
  const copies = results.map((x) => x.r.copy).filter(Boolean);
  const finished = (x) => x.r.done === true && x.run.outcome === 'finished';

  say('hosted-round-finishes', hosted.every(finished), hosted.map((x) => [x.r.sentence, x.run.outcome, x.run.why, x.run.network_refused]));
  say('a-local-round-after-a-hosted-one-finishes', finished(local) && local.raw.some((q) => /\/chat\/completions/.test(q.url)), [local.r.sentence, local.run.why]);
  say('a-hosted-round-after-both-finishes-in-the-same-folder', finished(hosted[1]) && opened.length === 3 && new Set(copies).size === 3, [hosted[1].r.sentence, hosted[1].run.why]);
  say('the-local-round-is-sent-no-key-of-the-hosted-ones', local.raw.every((q) => !q.body.includes(KEY) && !/Bearer made-up/.test(q.authorization)), local.raw.map((q) => q.authorization));
  say('the-provider-is-sent-its-own-model-name', bodies.length >= 14 && bodies.every((b) => b.model === 'zai-org/GLM-5.3'), bodies.map((b) => b.model));
  say('exactly-the-four-file-tools-are-offered', bodies.length >= 14 && bodies.every((b) => JSON.stringify((b.tools || []).map((t) => t.function.name).sort()) === JSON.stringify(['patch', 'read_file', 'search_files', 'write_file'])), bodies.map((b) => (b.tools || []).map((t) => t.function.name)));
  say('all-four-tools-and-a-refused-call-were-made-and-answered', hosted.every((x) => x.run.calls && x.run.calls.made === 6 && x.run.calls.judged === 6 && x.run.calls.refused === 1), hosted.map((x) => x.run.calls));
  const secrets = [os.homedir(), os.tmpdir(), home, ...copies, os.userInfo().username.length >= 6 ? os.userInfo().username : ''].filter(Boolean).map(flat);
  // What is the project's own text (this account's name in quotes, the path under its home) is allowed to be there; nothing else may name them.
  const theirs = [flat(`'${ME}'`), flat(HOME_BEDS)];
  const sent = all.map((q) => theirs.reduce((t, mine) => t.split(mine).join(''), flat(q.body)));
  say('no-account-name-or-folder-is-sent-in-any-request', sent.length >= 14 && secrets.every((s) => sent.every((b) => !b.includes(s))), secrets.filter((s) => sent.some((b) => b.includes(s))).map((s) => { const b = sent.find((x) => x.includes(s)); const at = b.indexOf(s); return b.slice(Math.max(0, at - 500), at + 400); }));
  // The model is told the project's text exactly: the file read back, the matched line of a search, the lines of a patch's diff.
  const toolReplies = (x) => { const last = x.raw.filter((q) => /\/chat\/completions/.test(q.url)).pop(); return last ? JSON.parse(last.body).messages.filter((m) => m.role === 'tool').map((m) => { try { return JSON.parse(m.content); } catch { return {}; } }) : []; };
  const told = hosted.map(toolReplies);
  const readReply = (t) => t.find((r) => typeof r.content === 'string' && r.content.includes('gardener')) || {};
  const searchReply = (t) => t.find((r) => Array.isArray(r.matches) && r.matches.some((m) => /gardener/.test(m.path))) || { matches: [] };
  const patchReply = (t) => t.find((r) => typeof r.diff === 'string') || {};
  say('the-model-is-told-the-projects-own-text-exactly', told.length === 2 && told.every((t) => readReply(t).content.includes(`1|export const gardener = '${ME}';`) && readReply(t).content.includes(`// beds are read from ${HOME_BEDS}`)
    && searchReply(t).matches.some((m) => m.content.replace(/\r$/, '') === `// beds are read from ${HOME_BEDS}`)
    && patchReply(t).diff.includes(`export const gardener = '${ME}';`) && patchReply(t).diff.includes(`-export const note = 1;`) && patchReply(t).diff.includes(`+export const note = 2;`)), told.map((t) => [readReply(t).content, searchReply(t).matches, patchReply(t).diff]));
  say('what-the-tools-added-names-no-folder-but-says-where', told.every((t) => !/\\/.test(readReply(t).resolved_path || '') && searchReply(t).matches.every((m) => !m.path.includes(':') && /gardener\.ts$/.test(m.path) || !/gardener/.test(m.path)) && patchReply(t).resolved_path === 'packages/garden/src/gardener.ts'.replace(/\//g, '/') || patchReply(t).resolved_path === 'packages\\garden\\src\\gardener.ts'), told.map((t) => [patchReply(t).resolved_path, searchReply(t).matches.map((m) => m.path)]));
  // The files afterwards are right byte for byte, apart from the asked change.
  const bytes = (f) => (fs.existsSync(f) ? fs.readFileSync(f, 'latin1') : null);
  const original = bytes(path.join(home, NAMED));
  const eolOf = (copy) => (/\r\n/.test(bytes(path.join(copy, 'packages/garden/src/notes.ts')) || '') ? '\r\n' : '\n'); // the copy's own line ends, as git checked it out; Hermes keeps a file's own
  say('the-files-afterwards-are-right-byte-for-byte-apart-from-the-asked-change', hosted.every((x) => x.r.copy && bytes(path.join(x.r.copy, NAMED)) === original.replace(/\r?\n/g, eolOf(x.r.copy)).replace('note = 1', 'note = 2') && bytes(path.join(x.r.copy, TEST)) === Buffer.from(WRITTEN, 'utf8').toString('latin1')), hosted.map((x) => x.r.copy && [bytes(path.join(x.r.copy, NAMED)), bytes(path.join(x.r.copy, TEST))]));
  const systemOf = (b) => b.messages.filter((m) => m.role === 'system').map((m) => (typeof m.content === 'string' ? m.content : JSON.stringify(m.content))).join('\n');
  const hostedSystems = bodies.map(systemOf);
  const systems = [...hostedSystems, ...local.raw.filter((q) => /\/chat\/completions/.test(q.url)).map((q) => systemOf(JSON.parse(q.body)))];
  say('the-prompt-has-the-workspace-block-with-a-dot-for-a-root', hostedSystems.length >= 14 && hostedSystems.every((t) => /Workspace \(snapshot/.test(t) && /- Root: \.(\\n|\n)/.test(t)), hostedSystems.slice(0, 1).map((t) => t.slice(t.indexOf('Workspace'), t.indexOf('Workspace') + 300)));
  say('no-prompt-of-any-round-tells-the-agent-to-push-or-open-a-pull-request', systems.length >= 15 && systems.every((t) => !/commit and push your changes|open a PR/i.test(t)), systems.filter((t) => /open a PR/i.test(t)).map((t) => t.slice(Math.max(0, t.search(/open a PR/i) - 200))));
  say('no-home-folder-or-working-folder-lines-in-the-prompt', bodies.every((b) => !/user home directory|current working directory/i.test(JSON.stringify(b.messages))), 'the host lines were sent');
  say('only-the-providers-own-address-is-asked', all.length > 0 && all.every((q) => /^\/(v1|api)\//.test(q.url)) && results.every((x) => (x.run.network_refused || []).length === 0), [all.map((q) => q.url), results.map((x) => x.run.network_refused)]);
  say('the-key-is-sent-as-the-providers-sign-in-and-nowhere-else', chat.length >= 14 && chat.every((q) => q.authorization === `Bearer ${KEY}`) && all.every((q) => !q.body.includes(KEY)), chat.map((q) => q.authorization.replace(KEY, 'KEY')));
  const authFile = path.join(profile, 'auth.json');
  const authText = fs.existsSync(authFile) ? fs.readFileSync(authFile, 'utf8') : '';
  say('the-sign-in-file-hermes-wrote-holds-no-key', !authText.includes(KEY) && !fs.existsSync(path.join(profile, '.env')) && !fs.existsSync(path.join(rounds, 'auth.json')), authText ? 'it holds the key' : 'none written');
  const saved = fs.readdirSync(path.join(rounds, 'profiles')).sort().join();
  say('the-round-wrote-no-catalogue-beside-its-profile', !fs.existsSync(path.join(profile, 'models_dev_cache.json')) && saved === 'sipnship-rounds', saved);
})();
