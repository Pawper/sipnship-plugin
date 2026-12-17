'use strict';
// Prints one line per case for the "a Hermes round's profile is made clean" block. Argument: an empty folder to build in.
// Maya's rooftop-garden app is the sample project. A planted profile like a builder's own (a hosted default model with
// fallbacks, a .env with keys, memory notes, another plugin) must never reach a round. Stand-ins only: no Hermes, no Ollama,
// no model, no network.
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const { install } = require('../console/hermes-install.js');
const { resolveModel, readKey, readMinContext, keyNames, loopback, Plain } = require('../console/hermes-profile.js');
const { roundEnv, jobFor, runRound } = require('../scripts/drive/hermes-round.js');
const say = (name, ok, got) => process.stdout.write(`${name}=${ok ? 'ok' : JSON.stringify(got)}\n`);
const base = path.resolve(process.argv[2]);
fs.mkdirSync(base, { recursive: true });
const sum = (f) => crypto.createHash('sha1').update(fs.readFileSync(f)).digest('hex');
const everything = (d) => fs.readdirSync(d, { withFileTypes: true }).flatMap((e) => (e.isDirectory() ? everything(path.join(d, e.name)) : [path.join(d, e.name)]));

/** A builder's own Hermes folder, planted like the real one: a hosted default with fallbacks, keys, memory, another plugin. */
function planted(name) {
  const root = path.join(base, name);
  fs.mkdirSync(path.join(root, 'memories'), { recursive: true });
  fs.mkdirSync(path.join(root, 'plugins', 'a-mobile-connector'), { recursive: true });
  fs.writeFileSync(path.join(root, 'config.yaml'), 'model:\n  default: deepseek/deepseek-v4-pro\n  provider: openrouter\nfallback_providers:\n  - openrouter\nplugins:\n  enabled:\n    - hindsight\n');
  fs.writeFileSync(path.join(root, '.env'), 'OPENROUTER_API_KEY=planted-openrouter\nNEBIUS_API_KEY=planted-nebius\n');
  fs.writeFileSync(path.join(root, 'memories', 'MEMORY.md'), 'Maya likes the herb bed watered early.\n');
  return root;
}
/** An install of SipNShip's own profile: the builder's Hermes folder (HERMES_HOME) and SipNShip's own root are different folders. */
const rounds = (root) => path.join(base, `${path.basename(root)}-rounds`);
const installTo = (root, resolved, calls = []) => install({ env: { HERMES_HOME: root, SIPNSHIP_HERMES_ROUNDS_HOME: rounds(root) }, run: (args) => calls.push(args.join(' ')), resolved });
const LOCAL = { provider: 'ollama', model: 'qwen3.5-64k:9b', base_url: 'http://127.0.0.1:11434/v1', context: 64000 };
const HOSTED = { provider: 'nebius', model: 'glm-5.3', base_url: '', context: null };

(async () => {
  // 1. Made from nothing, whatever the builder's own folder holds.
  const root = planted('hermes-1');
  const before = everything(root).map((f) => [f, sum(f)]);
  const calls = [];
  const made = installTo(root, LOCAL, calls);
  const home = path.join(rounds(root), 'profiles', 'sipnship-rounds');
  const cfg = JSON.parse(fs.readFileSync(path.join(home, 'config.yaml'), 'utf8'));
  say('made-from-nothing', calls.length === 0 && made.home === home && fs.existsSync(path.join(home, 'config.yaml')) && !fs.existsSync(path.join(root, 'profiles')), [calls, made.home]);
  say('own-root-outside-the-builders-folder', path.relative(root, rounds(root)).startsWith('..') && !fs.existsSync(path.join(rounds(root), 'auth.json')) && !fs.existsSync(path.join(rounds(root), '.env')), [root, rounds(root)]);
  say('names-its-model', cfg.model.default === 'qwen3.5-64k:9b' && cfg.model.provider === 'ollama' && cfg.model.base_url === 'http://127.0.0.1:11434/v1' && cfg.model.context_length === 64000 && cfg.model.ollama_num_ctx === 64000, cfg.model);
  say('no-fallback-no-memory-no-tool-server', cfg.fallback_providers.length === 0 && Object.keys(cfg.fallback_models).length === 0 && Object.keys(cfg.mcp_servers).length === 0 && cfg.memory.memory_enabled === false && cfg.memory.user_profile_enabled === false && cfg.memory.provider === '' && cfg.credential_pool_strategies && Object.keys(cfg.credential_pool_strategies).length === 0, cfg);
  say('only-our-plugin-and-language-servers-off', JSON.stringify(cfg.plugins.enabled) === '["sipnship"]' && cfg.lsp.enabled === false && cfg.plugins.hook_callback_timeout === 480 && cfg.plugins.entries.sipnship.allow_tool_override === false && cfg.delegation.fallback_providers.length === 0 && cfg.moa.active_preset === '', cfg);
  const files = everything(home).map((f) => path.relative(home, f).replace(/\\/g, '/'));
  say('holds-no-key-file-no-memory-no-skill', !files.some((f) => /(^|\/)(\.env|auth\.json)$/.test(f) || f.startsWith('memories/') || f.startsWith('skills/')) && fs.existsSync(path.join(home, 'sipnship-clean-profile.txt')), files);
  const text = everything(home).map((f) => fs.readFileSync(f, 'utf8')).join('\n');
  say('nothing-of-the-builders-reaches-it', !/openrouter|deepseek|hindsight|planted|Maya likes/i.test(text), 'the builder\'s settings were copied');
  say('builders-folder-unchanged', before.every(([f, h]) => sum(f) === h), 'a file of the builder was changed');

  // 2. A profile of that name that was not made this way is neither deleted nor overwritten.
  const root2 = planted('hermes-2');
  const theirs = path.join(rounds(root2), 'profiles', 'sipnship-rounds');
  fs.mkdirSync(theirs, { recursive: true });
  fs.writeFileSync(path.join(theirs, 'config.yaml'), 'model:\n  default: my-own\n');
  const calls2 = [];
  let refused = null;
  try { installTo(root2, LOCAL, calls2); } catch (e) { refused = e; }
  say('existing-profile-refused', refused instanceof Plain && /already here/.test(refused.sentence) && /left exactly as it is/.test(refused.sentence) && /move that folder aside/.test(refused.sentence) && /left for Claude/.test(refused.sentence), refused && refused.sentence);
  say('existing-profile-untouched', fs.readFileSync(path.join(theirs, 'config.yaml'), 'utf8') === 'model:\n  default: my-own\n' && everything(theirs).length === 1 && calls2.length === 0, [everything(theirs), calls2]);
  // ... and one SipNShip made is set right again for the next choice.
  installTo(root, HOSTED);
  const again = JSON.parse(fs.readFileSync(path.join(home, 'config.yaml'), 'utf8'));
  say('made-by-us-is-set-right', again.model.default === 'glm-5.3' && again.model.provider === 'nebius' && again.model.base_url === '' && !('context_length' in again.model), again.model);

  // ... the sign-in file a hosted round left (Hermes's own) is put aside for the next, whatever its kind, in a profile SipNShip made only.
  fs.writeFileSync(path.join(home, 'auth.json'), '{"version":1,"providers":{},"credential_pool":{}}\n');
  fs.writeFileSync(path.join(home, 'auth.lock'), '');
  installTo(root, LOCAL);
  say('a-hosted-rounds-sign-in-file-is-put-aside-for-the-next-round', !fs.existsSync(path.join(home, 'auth.json')) && !fs.existsSync(path.join(home, 'auth.lock')) && fs.existsSync(path.join(home, 'auth.json.last-round')), fs.readdirSync(home));

  // 3. The local model and its address are the machine's own Ollama's, or the round does not start.
  // Ollama's answers: each installed model with the room set on it, what it can do, and whether reading it fails.
  const FITS = { params: 'num_ctx 64000\nnum_predict 4096', caps: ['completion', 'tools'] };
  const ollama = ({ models = { 'qwen3.5-64k:9b': FITS }, loaded = ['qwen3.5-64k:9b'], fail = false } = {}) => async (url, body) => {
    if (fail) throw new Error('refused');
    if (url.endsWith('/api/tags')) return { models: Object.keys(models).map((name) => ({ name })) };
    if (url.endsWith('/api/ps')) return { models: loaded.map((name) => ({ name })) };
    const m = models[body.model];
    if (!m || m.breaks) throw new Error('status 500');
    return { parameters: m.params, capabilities: m.caps };
  };
  const local = { harness: 'hermes', provider: 'local', model: 'local' };
  const ask = async (choice, o) => { try { return await resolveModel(choice, { ollama: 'http://127.0.0.1:11434', fetchJson: ollama(o), minContext: 64000 }); } catch (e) { return e; } };
  const NOROOM = { params: 'temperature 1', caps: ['completion', 'tools'] };
  const EMBED = { params: 'num_ctx 64000', caps: ['embedding'] };
  const one = await ask(local);
  say('local-the-loaded-one', one.provider === 'ollama' && one.model === 'qwen3.5-64k:9b' && one.context === 64000 && one.base_url === 'http://127.0.0.1:11434/v1', one);
  const thinker = await ask(local, { models: { 'qwen3.5-64k:9b': { ...FITS, caps: ['completion', 'tools', 'thinking'] } } });
  say('local-says-whether-the-model-can-think', one.thinks === false && thinker.thinks === true, [one.thinks, thinker.thinks]);
  const idle = await ask(local, { loaded: [] });
  say('local-the-only-installed-one', idle.model === 'qwen3.5-64k:9b', idle);
  const named = await ask({ ...local, model: 'other:7b' }, { models: { 'qwen3.5-64k:9b': FITS, 'other:7b': FITS }, loaded: ['qwen3.5-64k:9b'] });
  say('local-the-named-one', named.model === 'other:7b', named);
  const no = (r, why) => r instanceof Plain && /could not be told/.test(r.sentence) && /nothing was started/.test(r.sentence) && /No hosted model is used instead/.test(r.sentence) && why.test(r.sentence);
  // The owner's computer: two models installed, neither loaded; only one has room set.
  const owners = await ask(local, { models: { 'qwen3.5-64k:9b': FITS, 'qwen3.5:9b': NOROOM }, loaded: [] });
  say('local-owners-two-models-one-fits', owners.model === 'qwen3.5-64k:9b' && owners.context === 64000, owners);
  say('local-none-fit-names-them-and-the-one-thing', no(await ask(local, { models: { 'a:1': NOROOM, 'b:2': { params: 'num_ctx 4096', caps: ['tools'] } }, loaded: [] }), /no model here has enough room set, at least 64000, and tools: a:1 \(has no room set\), b:2 \(has room for only 4096\)\. Set its room to 64000 or more in Ollama/), 'it started or said nothing');
  say('local-two-fit-never-picked', no(await ask(local, { models: { 'a:1': FITS, 'b:2': FITS }, loaded: [] }), /more than one model fits: a:1, b:2\. SipNShip does not choose between them; load the one you want/), 'it picked one');
  say('local-loaded-that-fits-wins-beside-another-that-fits', (await ask(local, { models: { 'a:1': FITS, 'b:2': FITS }, loaded: ['b:2'] })).model === 'b:2', 'the loaded one did not win');
  const notLoaded = await ask(local, { models: { 'a:1': NOROOM, 'b:2': FITS }, loaded: ['a:1'] });
  say('local-loaded-that-does-not-fit-loses-to-one-that-does', notLoaded.model === 'b:2', notLoaded);
  say('local-two-loaded-both-fit-is-not-picked', no(await ask(local, { models: { 'a:1': FITS, 'b:2': FITS }, loaded: ['a:1', 'b:2'] }), /more than one model fits/), 'it picked one');
  const embedded = await ask(local, { models: { 'nomic-embed:1': EMBED, 'b:2': FITS }, loaded: [] });
  say('local-embedding-model-never-counts', embedded.model === 'b:2' && no(await ask(local, { models: { 'nomic-embed:1': EMBED }, loaded: [] }), /nomic-embed:1 \(cannot use tools\)/), embedded);
  const noTools = await ask(local, { models: { 'a:1': { params: 'num_ctx 64000', caps: ['completion'] }, 'b:2': FITS }, loaded: [] });
  say('local-no-tools-never-counts', noTools.model === 'b:2', noTools);
  const broken = await ask(local, { models: { 'a:1': { breaks: true }, 'b:2': FITS }, loaded: [] });
  say('local-show-failing-for-one-uses-the-other', broken.model === 'b:2', broken);
  say('local-show-failing-for-the-only-one-says-so', no(await ask(local, { models: { 'a:1': { breaks: true } }, loaded: [] }), /a:1 \(could not be read\)/), 'it started');
  say('local-nothing-installed', no(await ask(local, { models: {}, loaded: [] }), /none are installed/), 'it started');
  say('local-named-that-does-not-fit', no(await ask({ ...local, model: 'a:1' }, { models: { 'a:1': NOROOM, 'b:2': FITS }, loaded: [] }), /a:1 \(has no room set\)/), 'it started the named one');
  say('local-named-not-installed', no(await ask({ ...local, model: 'absent:1' }), /does not have absent:1/), 'it fell to something else');
  say('local-ollama-silent', no(await ask(local, { fail: true }), /did not answer/), 'it fell to a hosted one');
  let unread = null;
  try { await resolveModel(local, { ollama: 'http://127.0.0.1:11434', fetchJson: ollama(), readMin: () => null }); } catch (e) { unread = e; }
  say('local-needs-hermes-to-say-what-it-needs', unread instanceof Plain && /how much room Hermes needs/.test(unread.sentence) && /nothing was started/.test(unread.sentence), unread && (unread.sentence || unread.model)); // never a number from memory
  const fake = fs.mkdtempSync(path.join(base, 'hermes-code-'));
  fs.mkdirSync(path.join(fake, 'hermes-agent', 'agent'), { recursive: true });
  fs.writeFileSync(path.join(fake, 'hermes-agent', 'agent', 'model_metadata.py'), 'X = 1\nMINIMUM_CONTEXT_LENGTH = 48_000\n');
  say('minimum-is-read-from-hermes-code', readMinContext(fake) === 48000 && readMinContext(path.join(base, 'nowhere')) === null, [readMinContext(fake), readMinContext(path.join(base, 'nowhere'))]);
  const hosted = await resolveModel({ harness: 'hermes', provider: 'nebius', model: 'glm-5.3' }, {});
  say('hosted-is-the-saved-choice', hosted.provider === 'nebius' && hosted.model === 'zai-org/GLM-5.3' && hosted.context === null, hosted);
  const unknownHosted = await resolveModel({ harness: 'hermes', provider: 'nebius', model: 'glm-9' }, {}).catch((e) => e);
  const unknownProvider = await resolveModel({ harness: 'hermes', provider: 'nowhere', model: 'glm-5.3' }, {}).catch((e) => e);
  const inherited = await resolveModel({ harness: 'hermes', provider: 'nebius', model: 'constructor' }, {}).catch((e) => e);
  say('hosted-name-with-no-entry-is-a-no-start', [unknownHosted, unknownProvider, inherited].every((e) => e instanceof Plain && /nothing was started/.test(e.sentence)), [unknownHosted.message, unknownProvider.message, inherited.message]);

  // 4. The key: the environment, else the builder's own Hermes settings; never in a file; a local choice gets none.
  const rootK = planted('hermes-3');
  const nebius = { provider: 'nebius' };
  const asks = (table) => (provider) => table[provider];
  const NAMES = ['NEBIUS_API_KEY', 'NEBIUS_TOKEN_FACTORY_API_KEY'];
  const got = keyNames(nebius, { ask: asks({ nebius: NAMES }) });
  say('key-names-come-from-hermes', JSON.stringify(got) === JSON.stringify(NAMES) && keyNames({ provider: 'local' }, {}).length === 0, got);
  let unknown = null;
  try { keyNames({ provider: 'acme' }, { ask: asks({ acme: [] }) }); } catch (e) { unknown = e; }
  say('key-names-unknown-is-a-no-start', unknown instanceof Plain && /nothing was started/.test(unknown.sentence), unknown && unknown.sentence);
  const viaEnv = readKey(nebius, { env: { NEBIUS_API_KEY: 'from-env' }, root: rootK, names: NAMES });
  const second = readKey(nebius, { env: { NEBIUS_TOKEN_FACTORY_API_KEY: 'from-the-second-name' }, root: rootK, names: NAMES });
  const viaFile = readKey(nebius, { env: {}, root: rootK, names: NAMES });
  say('key-from-env-first', viaEnv.name === 'NEBIUS_API_KEY' && viaEnv.value === 'from-env', viaEnv.name);
  say('key-found-under-either-name', second.name === 'NEBIUS_TOKEN_FACTORY_API_KEY' && second.value === 'from-the-second-name', second.name);
  say('key-from-the-builders-settings', viaFile.value === 'planted-nebius', viaFile.name);
  let missing = null;
  try { readKey({ provider: 'acme' }, { env: {}, root: rootK, names: ['ACME_API_KEY'] }); } catch (e) { missing = e; }
  say('key-missing-is-a-no-start', missing instanceof Plain && /nothing was started/.test(missing.sentence) && !/planted/.test(missing.sentence), missing && missing.sentence);
  say('local-gets-no-key', readKey({ provider: 'local' }, { env: { NEBIUS_API_KEY: 'x' }, root: rootK, names: [] }) === null, 'a key for local');
  say('local-address-must-be-this-computer', loopback('http://127.0.0.1:11434') && loopback('http://localhost:11434') && !loopback('http://192.168.1.20:11434') && !loopback('https://ollama.example.com') && !loopback('http://127.0.0.1.evil.com:11434') && !loopback('http://user:pw@127.0.0.1:11434') && !loopback('not a url'), 'a non-loopback address was accepted');
  const far = await resolveModel(local, { ollama: 'http://10.0.0.5:11434', fetchJson: ollama() }).catch((e) => e);
  say('local-refuses-an-address-that-is-not-loopback', far instanceof Plain && /not this computer's own/.test(far.sentence), far);
  const rootH = planted('hermes-4');
  installTo(rootH, HOSTED);
  const written = everything(path.join(rounds(rootH), 'profiles', 'sipnship-rounds')).map((f) => fs.readFileSync(f, 'utf8')).join('\n');
  say('key-never-written-to-the-profile', !written.includes('planted-nebius') && !written.includes('planted-openrouter'), 'a key reached a file');
  process.env.OPENROUTER_API_KEY = 'drive-openrouter';
  process.env.NEBIUS_API_KEY = 'drive-nebius';
  const localEnv = roundEnv({}, local, '/x/copy', ['a/src/x.ts'], null);
  say('local-env-has-no-key', !localEnv.OPENROUTER_API_KEY && !localEnv.NEBIUS_API_KEY, Object.keys(localEnv).filter((k) => /KEY/.test(k)));
  const hostedEnv = roundEnv({}, { provider: 'nebius' }, '/x/copy', ['a/src/x.ts'], { name: 'NEBIUS_API_KEY', value: 'from-the-builders-settings' });
  say('hosted-env-has-only-its-key', hostedEnv.NEBIUS_API_KEY === 'from-the-builders-settings' && !hostedEnv.OPENROUTER_API_KEY, Object.keys(hostedEnv).filter((k) => /KEY/.test(k)));

  // 5. A round that cannot name its model, or meets a profile it did not make, starts nothing and says why.
  const project = path.join(base, 'garden');
  fs.mkdirSync(project, { recursive: true });
  const toHermes = JSON.parse(fs.readFileSync(path.join(__dirname, 'fixtures', 'workflow-line.txt'), 'utf8').trim());
  [toHermes.kinds['small-change'].first, toHermes.kinds['small-change'].second] = [toHermes.kinds['small-change'].second, toHermes.kinds['small-change'].first];
  const line = JSON.stringify(toHermes);
  const issue = { number: 37, title: 'Water the herb bed', body: 'Change packages/garden/src/water.ts.', open: true, pull: false };
  let started = 0;
  const deps = (more) => ({ keyNames: (p) => [`${String(p).toUpperCase().replace(/[^A-Z0-9]/g, '_')}_API_KEY`], readIssue: () => issue, choiceLine: () => line, ciRunsTests: () => true, makeCopy: () => { started += 1; return base; }, ...more });
  const noModel = await runRound(project, 37, deps({ resolveModel: async () => { throw new Plain('The local model could not be told (the machine\'s own Ollama did not answer), so nothing was started. No hosted model is used instead.'); }, install: () => { started += 1; } }));
  say('round-without-a-model-starts-nothing', !noModel.done && started === 0 && /did not answer/.test(noModel.sentence) && /left for Claude/.test(noModel.sentence), [noModel, started]);
  const noKey = await runRound(project, 37, deps({ resolveModel: async (c) => ({ provider: c.provider, model: c.model, base_url: '', context: null }), readKey: () => { throw new Plain('The key for nebius was not found in the environment or in Hermes\'s own settings, so nothing was started.'); }, install: () => { started += 1; } }));
  say('round-without-a-key-starts-nothing', !noKey.done && started === 0 && /key for nebius was not found/.test(noKey.sentence) && /left for Claude/.test(noKey.sentence), [noKey, started]);
  const theirsRound = await runRound(project, 37, deps({ resolveModel: async () => LOCAL, readKey: () => null, install: () => { throw new Plain('A Hermes profile named sipnship-rounds is already here and SipNShip did not make it in its clean form, so it is left exactly as it is and nothing was started. The job is left for Claude.'); } }));
  say('round-meets-a-profile-it-did-not-make', !theirsRound.done && started === 0 && /left exactly as it is/.test(theirsRound.sentence), [theirsRound, started]);
  const given = jobFor({ briefFile: 'b', copy: 'c', names: ['a.ts'], resolved: LOCAL, record: 'r', result: 'x', root: 'z' });
  say('round-names-provider-and-model-for-local', given.provider === 'ollama' && given.model === 'qwen3.5-64k:9b' && given.base_url === LOCAL.base_url, given);
})().catch((e) => { process.stdout.write(`crashed=${JSON.stringify(String(e && e.stack))}\n`); });
