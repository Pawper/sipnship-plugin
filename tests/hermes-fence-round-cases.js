'use strict';
// Prints one line per case for the "a Hermes round is fenced, and its git is not trusted" block. Argument: an empty folder.
// The agent here is a stand-in program; Hermes itself is a stand-in `hermes_cli` that loads the real SipNShip plugin and
// asks it the way Hermes asks (the real dispatcher is only used in a real trial). No model, no network.

process.env.GIT_AUTHOR_NAME = process.env.GIT_COMMITTER_NAME = 'Maya';
process.env.GIT_AUTHOR_EMAIL = process.env.GIT_COMMITTER_EMAIL = 'maya@example.com';
const { openChange, openArgs } = require('../scripts/checks/open-change.js');
const { runRound, roundEnv } = require('../scripts/drive/hermes-round.js');
const { proveFence } = require('../scripts/drive/hermes-fence.js');
const { put, git, say, project, base, fs, path } = require('./hermes-fake-project.js')(process.argv[2]);
const { spawnSync } = require('child_process');
// What a clean round profile says to Hermes's own reader, and what the round chose
const GOOD = { model: { default: 'qwen3.5-64k:9b', provider: 'ollama' }, fallback_providers: [], fallback_models: {}, plugins: { enabled: ['sipnship'] }, lsp: { enabled: false }, mcp_servers: { sipnship: {} } };
const cfg = (more = {}) => JSON.stringify({ ...GOOD, ...more });
fs.mkdirSync(base, { recursive: true });
const ROUNDS = path.join(base, 'sipnship-rounds-root');
fs.mkdirSync(ROUNDS, { recursive: true });
const LOCAL_URL = 'http://127.0.0.1:11434/v1';
const RT_LOCAL = JSON.stringify({ provider: 'custom', base_url: LOCAL_URL, api_key: 'no-key-required' });
const EXPECT = { provider: 'ollama', model: 'qwen3.5-64k:9b', key: '', base_url: LOCAL_URL, root: ROUNDS };
const MINIMAL = { ...Object.fromEntries(['PATH', 'Path', 'SystemRoot', 'TEMP', 'TMP', 'PATHEXT', 'LOCALAPPDATA'].filter((k) => process.env[k]).map((k) => [k, process.env[k]])), HERMES_HOME: fs.mkdtempSync(path.join(base, 'profile-')), STUB_ROOT: ROUNDS, STUB_RUNTIME: RT_LOCAL };
const python = process.argv[3];
const fwd = (p) => p.replace(/\\/g, '/');

const WATER = 'packages/garden/src/water.ts';
const ASK = `Change ${WATER} so the herb bed follows Maya's schedule.`;
const home = project('project', true);
put(home, 'scripts/issue-open.sh', '#!/bin/sh\necho "https://github.com/maya/roof/issues/41"\n');
put(home, 'scripts/pr-open.sh', '#!/bin/sh\necho "Opened pull request #42: https://github.com/maya/roof/pull/42"\n');
git(home, 'add', '-A'); git(home, 'commit', '-q', '-m', 'stand-ins');
const remote = path.join(base, 'github.git');
spawnSync('git', ['init', '-q', '--bare', remote]);
git(home, 'remote', 'add', 'origin', remote); git(home, 'push', '-q', 'origin', 'main'); git(home, 'fetch', '-q', 'origin');
let n = 0;
const copyWith = (edits = () => {}) => { const copy = path.join(base, `copy${n}`); git(home, 'worktree', 'add', '-q', '--no-track', '-b', `fence${n++}`, copy, 'origin/main'); edits(copy); return copy; };

// A stand-in for Hermes's own plugin dispatcher: it loads the real SipNShip plugin the way Hermes does and asks its hooks.
const stub = (loads) => {
  const dir = path.join(base, `stub${loads ? 'On' : 'Off'}`);
  put(dir, 'hermes_cli/__init__.py', '__version__ = "0.23.6+stand-in"\n');
  put(dir, 'hermes_cli/config.py', 'import json, os\ndef load_config_readonly():\n    if os.environ.get("STUB_CONFIG") == "broken": raise RuntimeError("no config")\n    return json.loads(os.environ.get("STUB_CONFIG", "{\\"lsp\\": {\\"enabled\\": false}, \\"mcp_servers\\": {\\"sipnship\\": {}}}"))\n');
  put(dir, 'hermes_constants.py', 'import os\nfrom pathlib import Path\ndef get_default_hermes_root():\n    return Path(os.environ.get("STUB_ROOT", ""))\n');
  put(dir, 'hermes_cli/auth.py', 'def _global_auth_file_path():\n    return None\n');
  put(dir, 'hermes_cli/providers.py', 'ALIASES = {"nebius": "nebius-token-factory", "ollama": "custom", "local": "custom"}\ndef normalize_provider(name):\n    return ALIASES.get(name.lower(), name.lower())\n');
  put(dir, 'hermes_cli/runtime_provider.py', 'import json, os\ndef resolve_runtime_provider(requested=None, **k):\n    return json.loads(os.environ.get("STUB_RUNTIME") or "{}")\n');
  put(dir, 'agent/__init__.py', '');
  put(dir, 'agent/agent_init_fallback.py', 'def _fallback_entries(fallback_model):\n    if isinstance(fallback_model, dict):\n        fallback_model = [fallback_model]\n    if not isinstance(fallback_model, list):\n        return []\n    return [f for f in fallback_model if isinstance(f, dict) and f.get("provider") and f.get("model")]\n');
  put(dir, 'hermes_cli/agent_plugins.py', 'import os\ndef has_enabled_agent_plugin_mcp(raw):\n    return os.environ.get("STUB_PLUGIN_MCP") == "1"\n');
  put(dir, 'hermes_cli/plugins.py', `import importlib.util, os
_hooks = []
class _Ctx:
    def register_hook(self, name, fn, **k):
        if name == "pre_tool_call": _hooks.append(fn)
    def register_tool(self, *a, **k): pass
def discover_plugins(force=False):
    if not ${loads ? 'True' : 'False'}: return
    spec = importlib.util.spec_from_file_location("sipnship_hermes", ${JSON.stringify(fwd(path.join(__dirname, '..', 'hermes', '__init__.py')))})
    m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m); m.register(_Ctx())
def _dispatch_pre_tool_call_hooks(tool_name, args, **kw):
    merged = None
    for h in _hooks:
        r = h(tool_name=tool_name, args=args, session_id=kw.get("session_id", ""))
        if isinstance(r, dict) and r.get("action") == "block": return r.get("message"), None
        if isinstance(r, dict) and r.get("action") == "modify": merged = {**(merged or {}), **r.get("args", {})}
    return None, merged
`);
  return dir;
};

(async () => {
  // 2. The fence is proved to be on, with no model, before the job is handed over; a fence that is not loaded does not start it.
  if (!python) { for (const k of ['fence-proof-passes', 'fence-proof-fails-when-not-loaded', 'fence-proof-leaves-planted-file']) say(k, true); } else {
    const planted = path.join(base, 'planted'); const before = fs.existsSync(planted);
    const on = proveFence({ python, copy: copyWith(), env: { ...MINIMAL, PYTHONPATH: stub(true), STUB_CONFIG: cfg() }, expect: EXPECT, run: spawnSync });
    say('fence-proof-passes', on.ok === true, on);
    const off = proveFence({ python, copy: copyWith(), env: { ...MINIMAL, PYTHONPATH: stub(false), STUB_CONFIG: cfg() }, expect: EXPECT, run: spawnSync });
    say('fence-proof-fails-when-not-loaded', off.ok === false && /not|fence/i.test(off.why || ''), off);
    say('fence-proof-leaves-planted-file', fs.existsSync(planted) === before, 'the probe changed something');
  }
  if (python) {
    const ask = (extra, expect = EXPECT) => proveFence({ python, copy: copyWith(), env: { ...MINIMAL, PYTHONPATH: stub(true), STUB_CONFIG: cfg(), ...extra }, expect, run: spawnSync });
    const lspOn = ask({ STUB_CONFIG: JSON.stringify({ lsp: { enabled: true }, mcp_servers: {} }) });
    say('proof-says-language-servers-on', lspOn.ok === false && /language server/i.test(lspOn.why), lspOn);
    const lspMissing = ask({ STUB_CONFIG: JSON.stringify({ mcp_servers: {} }) });
    say('proof-no-lsp-setting-is-no', lspMissing.ok === false && /language server/i.test(lspMissing.why), lspMissing);
    const lspUnknown = ask({ STUB_CONFIG: 'broken' });
    say('proof-cannot-tell-is-no', lspUnknown.ok === false, lspUnknown);
    const mcpFile = ask({ STUB_CONFIG: JSON.stringify({ lsp: { enabled: false }, mcp_servers: { file: {} } }) });
    say('proof-mcp-server-the-toolset-would-start', mcpFile.ok === false && /MCP|tool server/i.test(mcpFile.why), mcpFile);
    const mcpPlugin = ask({ STUB_PLUGIN_MCP: '1' });
    say('proof-plugin-mcp-is-no', mcpPlugin.ok === false && /MCP|tool server/i.test(mcpPlugin.why), mcpPlugin);
    const named = ask({});
    say('proof-names-the-version', named.ok === true && /0\.23\.6\+stand-in/.test(named.version || '') && named.readAgainst, named);
    const refusedWithVersion = ask({ STUB_CONFIG: JSON.stringify({ lsp: { enabled: true } }) });
    say('refusal-names-the-version', /0\.23\.6\+stand-in/.test(refusedWithVersion.why || ''), refusedWithVersion);
    const mine = ask({});
    say('proof-saw-relative-made-absolute', mine.ok === true, mine);
    // A planted default profile like the builder's own: a hosted default with fallbacks, other plugins, a .env, other keys.
    const planted = ask({ STUB_CONFIG: cfg({ model: { default: 'deepseek/deepseek-v4-pro', provider: 'openrouter' }, fallback_providers: ['openrouter'], fallback_models: { openrouter: [] }, plugins: { enabled: ['sipnship', 'hindsight'] } }) });
    say('proof-refuses-the-builders-default-profile', planted.ok === false && /not the chosen ones/.test(planted.why) && /fallback/.test(planted.why) && /plugin other than/.test(planted.why), planted);
    say('proof-wrong-model-alone', ask({ STUB_CONFIG: cfg({ model: { default: 'another:7b', provider: 'ollama' } }) }).ok === false, 'a different model');
    say('proof-wrong-provider-alone', ask({ STUB_CONFIG: cfg({ model: { default: 'qwen3.5-64k:9b', provider: 'openrouter' } }) }).ok === false, 'a different provider');
    say('proof-fallback-alone', ask({ STUB_CONFIG: cfg({ fallback_providers: ['openrouter'] }) }).ok === false, 'a fallback provider');
    say('proof-other-plugin-alone', ask({ STUB_CONFIG: cfg({ plugins: { enabled: ['sipnship', 'a-mobile-connector'] } }) }).ok === false, 'a second plugin');
    const other = ask({ OPENROUTER_API_KEY: 'not-ours' });
    say('proof-other-key-loaded', other.ok === false && /key other than/.test(other.why) && !JSON.stringify(other).includes('not-ours'), other);
    const localWithKey = ask({ NEBIUS_API_KEY: 'not-ours' });
    say('proof-local-gets-no-key', localWithKey.ok === false && !JSON.stringify(localWithKey).includes('not-ours'), localWithKey);
    const hostedOwn = ask({ NEBIUS_API_KEY: 'its-own', STUB_RUNTIME: JSON.stringify({ provider: 'nebius-token-factory', base_url: 'https://tokenfactory.example/v1', api_key: 'its-own' }), STUB_CONFIG: cfg({ model: { default: 'glm-5.3', provider: 'nebius' } }) }, { provider: 'nebius', model: 'glm-5.3', key: 'NEBIUS_API_KEY', root: ROUNDS });
    say('proof-hosted-with-its-own-key', hostedOwn.ok === true, hostedOwn);
    // The root Hermes derives, the second models it could be given, and what its own resolver lands on.
    const builderRoot = ask({ STUB_ROOT: path.join(base, 'the-builders-hermes') });
    say('proof-root-is-the-builders', builderRoot.ok === false && /root is not SipNShip's own/.test(builderRoot.why), builderRoot);
    const rootWithAuth = fs.mkdtempSync(path.join(base, 'root-'));
    fs.writeFileSync(path.join(rootWithAuth, 'auth.json'), '{}');
    const sawRoot = proveFence({ python, copy: copyWith(), env: { ...MINIMAL, PYTHONPATH: stub(true), STUB_CONFIG: cfg(), STUB_ROOT: rootWithAuth }, expect: { ...EXPECT, root: rootWithAuth }, run: spawnSync });
    say('proof-root-holds-a-sign-in-file', sawRoot.ok === false && /root is not SipNShip's own/.test(sawRoot.why), sawRoot);
    for (const [name, more] of [['fallback-model-singular', { fallback_model: { provider: 'openrouter', model: 'x/y' } }], ['fallback-model-list', { fallback_model: [{ provider: 'openrouter', model: 'x/y' }] }], ['delegation-fallback', { delegation: { fallback_providers: [{ provider: 'openrouter', model: 'x/y' }] } }], ['delegation-pinned-provider', { delegation: { provider: 'openrouter' } }], ['delegation-pinned-model', { delegation: { model: 'x/y' } }], ['moa-preset', { moa: { active_preset: 'default' } }], ['auxiliary-to-another-provider', { auxiliary: { compression: { provider: 'openrouter' } } }]]) {
      const got = ask({ STUB_CONFIG: cfg(more) });
      say(`proof-${name}`, got.ok === false && /fallback/.test(got.why), got);
    }
    say('proof-auxiliary-left-on-auto-is-fine', ask({ STUB_CONFIG: cfg({ auxiliary: { compression: { provider: 'auto' }, vision: { provider: '' } } }) }).ok === true, 'auto is the main model');
    const wrongHost = ask({ STUB_RUNTIME: JSON.stringify({ provider: 'custom', base_url: 'http://192.168.1.20:11434/v1', api_key: 'x' }) });
    say('proof-resolver-lands-on-another-machine', wrongHost.ok === false && /resolver does not land/.test(wrongHost.why), wrongHost);
    const wrongProvider = ask({ STUB_RUNTIME: JSON.stringify({ provider: 'openrouter', base_url: LOCAL_URL, api_key: 'x' }) });
    say('proof-resolver-lands-on-another-provider', wrongProvider.ok === false && /resolver does not land/.test(wrongProvider.why), wrongProvider);
    const pooled = ask({ NEBIUS_API_KEY: 'its-own', STUB_RUNTIME: JSON.stringify({ provider: 'nebius-token-factory', base_url: 'https://tokenfactory.example/v1', api_key: 'a-pooled-one' }), STUB_CONFIG: cfg({ model: { default: 'glm-5.3', provider: 'nebius' } }) }, { provider: 'nebius', model: 'glm-5.3', key: 'NEBIUS_API_KEY', root: ROUNDS });
    say('proof-resolver-uses-another-key-than-the-chosen', pooled.ok === false && /resolver does not land/.test(pooled.why) && !JSON.stringify(pooled).includes('a-pooled-one'), pooled);
    const envHome = fs.mkdtempSync(path.join(base, 'home-'));
    fs.writeFileSync(path.join(envHome, '.env'), 'OPENROUTER_API_KEY=planted\n');
    const withEnv = ask({ HERMES_HOME: envHome });
    say('proof-profile-with-a-dotenv', withEnv.ok === false && !JSON.stringify(withEnv).includes('planted'), withEnv);
    // The round's own environment, from the real roundEnv, fed to the real probe: the blocked GitHub settings it sets must not read as a key.
    const { roundEnv } = require('../scripts/drive/hermes-round.js');
    const noSignIn = require('../hooks/node/no-sign-in.js');
    const realEnv = (extra = {}, over = {}) => ({ ...roundEnv({}, over.choice || { provider: 'local' }, '/x/copy', ['packages/garden/src/water.ts'], over.key === undefined ? null : over.key), PYTHONPATH: stub(true), HERMES_HOME: MINIMAL.HERMES_HOME, STUB_CONFIG: cfg(), STUB_ROOT: ROUNDS, STUB_RUNTIME: RT_LOCAL, ...extra });
    const real = (extra, over, expect = EXPECT) => proveFence({ python, copy: copyWith(), env: realEnv(extra, over), expect, run: spawnSync });
    const passes = real();
    say('real-roundenv-passes-the-real-probe', passes.ok === true && noSignIn.environment().GH_TOKEN === noSignIn.BLOCKED && noSignIn.environment().GITHUB_TOKEN === noSignIn.BLOCKED, passes);
    say('real-roundenv-with-a-hosted-key-passes', real({ STUB_RUNTIME: JSON.stringify({ provider: 'nebius-token-factory', base_url: 'https://tokenfactory.example/v1', api_key: 'its-own' }), STUB_CONFIG: cfg({ model: { default: 'glm-5.3', provider: 'nebius' } }) }, { choice: { provider: 'nebius' }, key: { name: 'NEBIUS_API_KEY', value: 'its-own' } }, { provider: 'nebius', model: 'glm-5.3', key: 'NEBIUS_API_KEY', root: ROUNDS }).ok === true, 'a hosted round with the real environment');
    for (const [name, extra] of [['gh-token-real-looking', { GH_TOKEN: 'ghp_realLookingToken123' }], ['github-token-real-looking', { GITHUB_TOKEN: 'ghp_realLookingToken123' }], ['gh-token-empty', { GH_TOKEN: '' }], ['gh-token-the-dummy-with-more', { GH_TOKEN: `${noSignIn.BLOCKED}-and-more` }], ['another-providers-key', { OPENROUTER_API_KEY: 'not-ours' }], ['another-token-name', { MY_SERVICE_TOKEN: 'not-ours' }], ['the-dummy-under-another-name', { OPENAI_API_KEY: noSignIn.BLOCKED }]]) {
      const got = real(extra);
      say(`real-roundenv-${name}-fails`, got.ok === false && /key other than/.test(got.why) && !JSON.stringify(got).includes('not-ours') && !JSON.stringify(got).includes('realLooking'), got);
    }
    const dot = fs.mkdtempSync(path.join(base, 'realhome-'));
    fs.writeFileSync(path.join(dot, '.env'), 'OPENROUTER_API_KEY=planted\n');
    const dotted = real({ HERMES_HOME: dot });
    say('real-roundenv-dotenv-in-the-profile-fails', dotted.ok === false && /sign-in file/.test(dotted.why) && !JSON.stringify(dotted).includes('planted'), dotted);
    // Every answer that was no comes back, not only the first.
    const many = real({ STUB_CONFIG: cfg({ model: { default: 'another:7b', provider: 'ollama' }, plugins: { enabled: ['sipnship', 'x'] } }), GH_TOKEN: 'ghp_realLookingToken123', STUB_ROOT: path.join(base, 'the-builders-hermes') });
    const wanted = ['model_is_the_chosen_one', 'no_plugin_but_ours', 'no_key_but_the_chosen_ones', 'root_of_our_own'];
    say('proof-returns-every-no', many.ok === false && Array.isArray(many.no) && wanted.every((k) => many.no.includes(k)) && many.no.length === new Set(many.no).size && many.answers && many.answers.model_is_the_chosen_one === false && many.answers.no_fallback === true, many);
    say('proof-yes-returns-no-noes', passes.ok === true && Array.isArray(passes.no) && passes.no.length === 0 && passes.answers && passes.answers.read_outside === true, passes);
    const noExpect = proveFence({ python, copy: copyWith(), env: { ...MINIMAL, PYTHONPATH: stub(true), STUB_CONFIG: cfg() }, run: spawnSync });
    say('proof-with-no-choice-said-is-no', noExpect.ok === false && /not the chosen ones/.test(noExpect.why), noExpect);
  } else for (const k of ['real-roundenv-passes-the-real-probe', 'real-roundenv-with-a-hosted-key-passes', 'real-roundenv-gh-token-real-looking-fails', 'real-roundenv-github-token-real-looking-fails', 'real-roundenv-gh-token-empty-fails', 'real-roundenv-gh-token-the-dummy-with-more-fails', 'real-roundenv-another-providers-key-fails', 'real-roundenv-another-token-name-fails', 'real-roundenv-the-dummy-under-another-name-fails', 'real-roundenv-dotenv-in-the-profile-fails', 'proof-returns-every-no', 'proof-yes-returns-no-noes', 'proof-says-language-servers-on', 'proof-no-lsp-setting-is-no', 'proof-cannot-tell-is-no', 'proof-mcp-server-the-toolset-would-start', 'proof-plugin-mcp-is-no', 'proof-names-the-version', 'refusal-names-the-version', 'proof-saw-relative-made-absolute', 'proof-refuses-the-builders-default-profile', 'proof-wrong-model-alone', 'proof-wrong-provider-alone', 'proof-fallback-alone', 'proof-other-plugin-alone', 'proof-other-key-loaded', 'proof-local-gets-no-key', 'proof-hosted-with-its-own-key', 'proof-profile-with-a-dotenv', 'proof-with-no-choice-said-is-no', 'proof-root-is-the-builders', 'proof-root-holds-a-sign-in-file', 'proof-fallback-model-singular', 'proof-fallback-model-list', 'proof-delegation-fallback', 'proof-delegation-pinned-provider', 'proof-delegation-pinned-model', 'proof-moa-preset', 'proof-auxiliary-to-another-provider', 'proof-auxiliary-left-on-auto-is-fine', 'proof-resolver-lands-on-another-machine', 'proof-resolver-lands-on-another-provider', 'proof-resolver-uses-another-key-than-the-chosen']) say(k, true);
  const broken = proveFence({ python: process.execPath, copy: copyWith(), env: {}, run: () => ({ status: 0, stdout: 'not json' }) });
  say('fence-proof-unreadable-is-no', broken.ok === false, broken);

  // The round names its copy for the agent, and does not start it when the fence cannot be shown.
  const line = JSON.parse(fs.readFileSync(path.join(__dirname, 'fixtures', 'workflow-line.txt'), 'utf8').trim());
  [line.kinds['small-change'].first, line.kinds['small-change'].second] = [line.kinds['small-change'].second, line.kinds['small-change'].first];
  const log = path.join(base, 'agent.log');
  const agent = path.join(base, 'agent.js');
  fs.writeFileSync(agent, `const fs = require('fs'); fs.appendFileSync(${JSON.stringify(log)}, JSON.stringify({ fence: process.env.SIPNSHIP_FENCE_COPY, cwd: process.cwd() }) + '\\n'); fs.writeFileSync('${WATER}', 'export const water = () => 2;\\n');`);
  const started = () => (fs.existsSync(log) ? fs.readFileSync(log, 'utf8').trim().split('\n').filter(Boolean) : []);
  const deps = (extra = {}) => ({ readIssue: () => ({ number: 37, title: 'Water the herb bed', body: ASK, open: true, pull: false }), choiceLine: () => JSON.stringify(line), install: () => {}, keyNames: (p) => [`${String(p).toUpperCase().replace(/[^A-Z0-9]/g, '_')}_API_KEY`], resolveModel: async (c) => ({ provider: c.provider === 'local' ? 'ollama' : c.provider, model: c.model, base_url: '', context: null }), readKey: () => null, ciRunsTests: () => true, hermes: { command: process.execPath, prefix: [agent] }, makeCopy: () => copyWith(), readRun: () => ({ started: true, outcome: 'finished', network_refused: [] }), open: () => ({ opened: true, pull: 43, sentence: 'x' }), ...extra });
  const r1 = await runRound(home, 37, deps());
  const seen = JSON.parse(started()[0] || '{}');
  say('round-names-its-copy', r1.done && seen.fence && path.resolve(seen.fence) === path.resolve(seen.cwd), [seen, r1]);
  const env2 = roundEnv({}, null, '/x/copy', ['packages/garden/src/water.ts']);
  say('round-env-names-the-files', JSON.stringify(JSON.parse(env2.SIPNSHIP_FENCE_NAMES)) === JSON.stringify(['packages/garden/src/water.ts']), env2.SIPNSHIP_FENCE_NAMES);
  say('round-env-fetches-nothing', env2.npm_config_offline === 'true' && env2.NPM_CONFIG_OFFLINE === 'true', [env2.npm_config_offline, env2.NPM_CONFIG_OFFLINE]);
  say('round-env-has-the-mark', roundEnv({}, null, '/x/copy').SIPNSHIP_FENCE_COPY === '/x/copy', roundEnv({}, null, '/x/copy'));
  // The empty home folder never overrides what the round sets last: Hermes's own home, the fence's settings, the blocked GitHub settings.
  const realHome = process.env.HOME;
  const e3 = roundEnv({ HERMES_HOME: '/real/hermes/profile' }, null, '/x/copy', ['a/src/x.ts']);
  const blocked = require('../hooks/node/no-sign-in.js').environment();
  say('round-env-empty-home-comes-first', e3.HOME !== realHome && e3.HERMES_HOME === '/real/hermes/profile' && e3.SIPNSHIP_FENCE_COPY === '/x/copy' && e3.SIPNSHIP_FENCE_NAMES === '["a/src/x.ts"]' && Object.keys(blocked).every((k) => e3[k] === blocked[k]), [e3.HOME, e3.HERMES_HOME, e3.SIPNSHIP_FENCE_COPY]);
  say('round-env-keeps-the-path-and-the-drives-env-whole', typeof (e3.PATH || e3.Path) === 'string' && process.env.HOME === realHome, [e3.PATH && 'path', process.env.HOME]);
  const { hermesRoot } = require('../console/hermes-install.js');
  say('hermes-root-is-read-from-the-real-environment', hermesRoot() === hermesRoot(process.env) && !String(hermesRoot()).startsWith(String(e3.HOME)), [hermesRoot(), e3.HOME]);
  const before = started().length;
  const r2 = await runRound(home, 37, deps({ readRun: () => ({ started: false, why: 'the fence did not load' }), hermes: { command: process.execPath, prefix: ['-e', 'process.exit(0)'] } }));
  say('no-fence-no-start', !r2.done && started().length === before && /fence/i.test(r2.sentence) && /Claude/.test(r2.sentence), [r2, started().length]);

  const before2 = started().length;
  const r3 = await runRound(home, 37, deps({ readIssue: () => ({ number: 37, title: 'Water the herb bed', body: 'Make the herb bed follow Maya\'s schedule.', open: true, pull: false }) }));
  say('issue-names-no-file-not-started', !r3.done && started().length === before2 && /names no file/.test(r3.sentence) && /Claude/.test(r3.sentence), r3);
  // 3. Git runs commands from its settings, so after the agent ends and before any git command the settings are compared by plain reads.
  const marker = path.join(base, 'fsmonitor-ran.txt');
  const hook = path.join(base, 'fsmonitor.js');
  fs.writeFileSync(hook, `require('fs').writeFileSync(${JSON.stringify(marker)}, 'ran'); process.stdout.write('\\0');`);
  const poisoned = `[core]\n\tfsmonitor = node ${fwd(hook)}\n`;
  const control = copyWith();
  const configFile = path.join(home, '.git', 'config');
  const original = fs.readFileSync(configFile, 'utf8');
  fs.appendFileSync(configFile, poisoned);
  spawnSync('git', ['-C', home, 'status'], { encoding: 'utf8' });
  const controlRan = fs.existsSync(marker);
  fs.writeFileSync(configFile, original);
  fs.rmSync(marker, { force: true });
  say('control-git-would-run-it', controlRan, 'git did not run the setting here, so the cases below prove nothing');
  const agentFor = (code) => { const f = path.join(base, `agent-${n}.js`); fs.writeFileSync(f, code); return { command: process.execPath, prefix: [f] }; };
  const tampers = {
    'project-config': `require('fs').appendFileSync(${JSON.stringify(configFile)}, ${JSON.stringify(poisoned)});`,
    'copy-gitdir-pointer': `const fs=require('fs'),path=require('path'); const g=fs.readFileSync('.git','utf8').replace('gitdir:','').trim(); fs.appendFileSync(path.join(g,'commondir'), ' ');`,
    'attributes': `const fs=require('fs'); fs.mkdirSync(${JSON.stringify(path.join(home, '.git', 'info'))},{recursive:true}); fs.writeFileSync(${JSON.stringify(path.join(home, '.git', 'info', 'attributes'))}, '*.ts filter=x\\n');`,
    'hooks-folder': `const fs=require('fs'); fs.writeFileSync(${JSON.stringify(path.join(home, '.git', 'hooks', 'post-checkout'))}, '#!/bin/sh\\n');`,
    'worktree-config': `const fs=require('fs'); const g=fs.readFileSync('.git','utf8').replace('gitdir:','').trim(); fs.writeFileSync(require('path').join(g,'config.worktree'), ${JSON.stringify(poisoned)});`,
  };
  for (const [name, code] of Object.entries(tampers)) {
    const r = await runRound(home, 37, deps({ hermes: agentFor(code) }));
    const ranIt = fs.existsSync(marker);
    say(`git-settings-${name}`, !r.done && r.setAside === true && /set aside/.test(r.sentence) && /while Hermes worked/.test(r.sentence) && /do not know that Hermes did it/.test(r.sentence) && !/Hermes changed/.test(r.sentence) && !ranIt, [r, ranIt]);
    fs.writeFileSync(configFile, original); fs.rmSync(marker, { force: true });
    for (const f of [path.join(home, '.git', 'info', 'attributes'), path.join(home, '.git', 'hooks', 'post-checkout')]) { try { fs.renameSync(f, `${f}.aside${n}`); } catch { /* not made */ } }
  }
  // Our own git calls turn the settings off where git allows it: a copy's setting that git would run is not run.
  const c2 = copyWith();
  const wt = fs.readFileSync(path.join(c2, '.git'), 'utf8').replace('gitdir:', '').trim();
  fs.writeFileSync(path.join(wt, 'config.worktree'), poisoned);
  git(home, 'config', 'extensions.worktreeConfig', 'true');
  put(c2, WATER, 'export const water = () => 3;\n');
  const sent = openChange(home, c2, { agent: 'hermes', ask: ASK, issue: { number: 41, title: 'Water the herb bed' }, gh: () => ({ status: 0, stdout: 'queue:hold,ci:full' }) });
  git(home, 'config', '--unset', 'extensions.worktreeConfig');
  say('our-git-calls-turn-it-off', !fs.existsSync(marker), sent);

  // 4. A change that could not be held is closed, and the close is read back: if it is still open, the person is told, with the number.
  const stillOpen = (args) => ({ status: 0, stdout: args.includes('--jq') && /pulls\/42/.test(args.join(' ')) ? 'open' : args.includes('--jq') ? 'ci:full' : '{}' });
  const c3 = copyWith((c) => put(c, WATER, 'export const water = () => 4;\n'));
  const lost = openChange(home, c3, { agent: 'hermes', ask: ASK, issue: { number: 41, title: 'Water the herb bed' }, gh: stillOpen });
  say('close-read-back', lost.opened === false && /42/.test(lost.sentence) && /could not be closed|still open/.test(lost.sentence) && /by hand|yourself/.test(lost.sentence), lost);
  const closedOk = (args) => ({ status: 0, stdout: args.includes('--jq') && /pulls\/42/.test(args.join(' ')) ? 'closed' : args.includes('--jq') ? 'ci:full' : '{}' });
  const c4 = copyWith((c) => put(c, WATER, 'export const water = () => 5;\n'));
  const lost2 = openChange(home, c4, { agent: 'hermes', ask: ASK, issue: { number: 41, title: 'Water the herb bed' }, gh: closedOk });
  say('close-confirmed', lost2.opened === false && /closed change 42/.test(lost2.sentence) && !/could not be closed/.test(lost2.sentence), lost2);

  // 5. The issue's words go to the opener in a file, never on the command line.
  const big = `${ASK}\n${'Maya waters the herbs. '.repeat(10000)}`;
  const a = openArgs(home, copyWith(), { issue: 37, title: 'Water the herb bed', body: big });
  say('ask-by-file', a.args.join(' ').length < 2000 && a.args.includes('--ask-file') && !a.args.includes('--ask') && fs.readFileSync(a.askFile, 'utf8').includes(ASK), [a.args.join(' ').length]);
  const c5 = copyWith((c) => put(c, 'packages/garden/src/notes.ts', 'export const notes = 3;\n'));
  const cli = spawnSync(process.execPath, [path.join(__dirname, '..', 'scripts', 'checks', 'open-change.js'), home, c5, '--agent', 'hermes', '--ask-file', a.askFile], { encoding: 'utf8' });
  say('ask-file-read-by-the-opener', /notes\.ts is not a file the issue names/.test(cli.stdout), cli.stdout + cli.stderr);
})();
