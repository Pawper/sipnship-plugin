'use strict';
// The profile a Hermes round runs in, made from nothing and named outright (spec 039).
//
// A clone of the builder's own profile would carry their default model and its fallbacks, every model key in their .env,
// their memory notes, skills and other plugins into a round. So SipNShip's profile is made empty and written here: the one
// model the saved choice names, no fallback, no memory, no skill, no tool server, no plugin but SipNShip's, no channel.
// A key never goes in a file: it goes to the agent in its environment only.
//
// The profile lives in a Hermes root of SipNShip's own, outside the builder's Hermes folder (console/hermes-install.js
// roundsRoot). Hermes reads the root's auth.json, credential pool, shared store and managed settings whenever its home is a
// profile, so a profile under the builder's folder reaches every sign-in they saved, and a round could even change them. With a
// root of its own, everything found "through the root" is SipNShip's own and empty.

const fs = require('fs');
const path = require('path');

const MADE = 'sipnship-clean-profile.txt';
const OLLAMA = 'http://127.0.0.1:11434';

/** Words for the builder, and the reason a round does not start. */
class Plain extends Error { constructor(sentence) { super(sentence); this.sentence = sentence; } }

/**
 * A hosted provider's own name for a model, by the provider and the saved name; the one table. The saved choice keeps the short name
 * (`glm-5.3`) and the round sends the provider's (Nebius lists `zai-org/GLM-5.3`, read from its own list). A hosted name with no entry
 * here is a no-start: a name guessed or passed on as it is would ask for a model the provider does not have.
 */
const HOSTED_MODELS = { nebius: { 'glm-5.3': 'zai-org/GLM-5.3' } };

/**
 * What a hosted model costs, in dollars per million tokens, by provider and the saved name: tokens in that are not cached, tokens in that
 * the provider had cached, and tokens out. Read from the provider's own price list on the date given; prices change, so a round says what
 * the table says and the date it was read. A hosted model with no entry has no known cost: the round still has its limits on steps and time.
 */
const HOSTED_PRICES = { nebius: { 'glm-5.3': { in: 1.40, cached: 0.26, out: 4.40, read: '2026-12-16' } } };

/** The price of a saved choice, or null when it is not known (a local choice costs nothing and has none). */
function priceFor(choice) {
  const has = (o, k) => Object.prototype.hasOwnProperty.call(o, k);
  return choice && has(HOSTED_PRICES, choice.provider) && has(HOSTED_PRICES[choice.provider], choice.model) ? HOSTED_PRICES[choice.provider][choice.model] : null;
}

/**
 * The environment names Hermes itself reads a hosted provider's key from, in its own order (its provider registry answers, with
 * no network); [] for a local choice, which gets no key at all. `ask` runs Hermes's own Python (scripts/drive/hermes-provider-names.py).
 */
function keyNames(choice, { ask } = {}) {
  if (!choice || !choice.provider || choice.provider === 'local') return [];
  let names;
  try { names = ask(choice.provider); } catch { names = null; }
  if (!Array.isArray(names) || !names.length || !names.every((n) => /^[A-Z][A-Z0-9_]*$/.test(n))) throw new Plain(`Hermes could not say which setting holds the key for ${choice.provider}, so nothing was started.`);
  return names;
}

/** The value of a name in a .env file's text; null when it is not there or empty. Never printed. */
function fromDotenv(text, name) {
  for (const line of String(text).split(/\r?\n/)) {
    const m = /^\s*(?:export\s+)?([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*?)\s*$/.exec(line);
    if (m && m[1] === name) { const v = m[2].replace(/^(['"])(.*)\1$/, '$2'); return v || null; }
  }
  return null;
}

/** The chosen hosted provider's key: the environment first, else the builder's own Hermes settings; null for a local choice. */
function readKey(choice, { env = process.env, root, names = [] } = {}) {
  if (!names.length) return null;
  for (const name of names) if (env[name]) return { name, value: env[name] };
  let text = '';
  try { text = fs.readFileSync(path.join(root, '.env'), 'utf8'); } catch { /* not there */ }
  for (const name of names) {
    const value = fromDotenv(text, name);
    if (value) return { name, value };
  }
  throw new Plain(`The key for ${choice.provider} was not found in the environment or in Hermes's own settings, so nothing was started.`);
}

/** True only for this computer's own address: the project's code never goes to another machine as "local". */
function loopback(address) {
  try {
    const u = new URL(address);
    return u.protocol === 'http:' && ['127.0.0.1', 'localhost', '[::1]'].includes(u.hostname) && !u.username && !u.password;
  } catch { return false; }
}

/**
 * The machine's own Ollama says which model is meant and how much it holds in mind. A local choice is only "local": the one model that
 * can do the job (room set for what Hermes needs, and tools) is used, the loaded one winning if it fits; none or several is a no that says
 * what was found. Anything Ollama cannot say is a no.
 */
async function resolveModel(choice, { ollama = process.env.SIPNSHIP_OLLAMA || OLLAMA, fetchJson, minContext, readMin = readMinContext } = {}) {
  if (!choice || !choice.provider) throw new Plain('No model was named, so nothing was started.');
  if (choice.provider !== 'local') {
    if (!choice.model) throw new Plain('The saved choice names no model, so nothing was started.');
    const has = (o, k) => Object.prototype.hasOwnProperty.call(o, k);
    const own = has(HOSTED_MODELS, choice.provider) && has(HOSTED_MODELS[choice.provider], choice.model) ? HOSTED_MODELS[choice.provider][choice.model] : null;
    if (!own) throw new Plain(`SipNShip does not know ${choice.provider}'s own name for ${choice.model}, so nothing was started.`);
    return { provider: choice.provider, model: own, base_url: '', context: null };
  }
  const get = fetchJson || (async (url, body) => {
    const r = await fetch(url, body ? { method: 'POST', body: JSON.stringify(body), signal: AbortSignal.timeout(15000) } : { signal: AbortSignal.timeout(15000) });
    if (!r.ok) throw new Error(`status ${r.status}`);
    return r.json();
  });
  const unsure = (why) => new Plain(`The local model could not be told (${why}), so nothing was started. No hosted model is used instead.`);
  if (!loopback(ollama)) throw unsure('a local model runs on this computer, and the address given is not this computer\'s own');
  const need = minContext || readMin();
  if (!need) throw unsure('how much room Hermes needs could not be read from the installed Hermes');
  let tags;
  let running;
  try { tags = await get(`${ollama}/api/tags`); running = await get(`${ollama}/api/ps`); } catch { throw unsure('the machine\'s own Ollama did not answer'); }
  const installed = (tags.models || []).map((m) => m.name);
  const loaded = (running.models || []).map((m) => m.name);
  if (choice.model && choice.model !== 'local' && !installed.includes(choice.model)) throw unsure(`Ollama does not have ${choice.model}`);
  // A model is a candidate only if it can do the job: room set for at least what Hermes needs, and tools. Ollama says both (/api/show).
  const asked = choice.model && choice.model !== 'local' ? [choice.model] : installed;
  const shown = [];
  for (const name of asked) {
    try {
      const info = await get(`${ollama}/api/show`, { model: name });
      const m = /num_ctx\s+(\d+)/.exec(String(info.parameters || ''));
      const context = m ? Number(m[1]) : null;
      const tools = Array.isArray(info.capabilities) && info.capabilities.includes('tools');
      const thinks = Array.isArray(info.capabilities) && info.capabilities.includes('thinking');
      shown.push({ name, context, tools, thinks, why: !tools ? 'cannot use tools' : !context ? 'has no room set' : context < need ? `has room for only ${context}` : null });
    } catch { shown.push({ name, context: null, tools: false, why: 'could not be read' }); }
  }
  const fits = shown.filter((x) => !x.why);
  const who = (list) => list.map((x) => (x.why ? `${x.name} (${x.why})` : x.name)).join(', ');
  const loadedFit = fits.filter((x) => loaded.includes(x.name));
  let pick;
  if (loadedFit.length === 1) pick = loadedFit[0];
  else if (fits.length === 1) pick = fits[0];
  else if (!fits.length) throw unsure(`no model here has enough room set, at least ${need}, and tools: ${who(shown) || 'none are installed'}. Set its room to ${need} or more in Ollama for the one model you want a Hermes round to use`);
  else throw unsure(`more than one model fits: ${who(fits)}. SipNShip does not choose between them; load the one you want in Ollama, or take the other out`);
  return { provider: 'ollama', model: pick.name, base_url: `${ollama}/v1`, context: pick.context, thinks: pick.thinks === true };
}

/** How much room Hermes needs a model to have, read from the installed Hermes's own code (never written here from memory), or null. */
function readMinContext(root = require('./hermes-install.js').hermesRoot()) {
  try {
    const m = /^MINIMUM_CONTEXT_LENGTH\s*=\s*([\d_]+)/m.exec(fs.readFileSync(path.join(root, 'hermes-agent', 'agent', 'model_metadata.py'), 'utf8'));
    return m ? Number(m[1].replace(/_/g, '')) : null;
  } catch { return null; }
}

/** What the round's profile says, in full. JSON is YAML, so the file is plain to Hermes and needs no escaping. */
function profileConfig(resolved) {
  const model = { default: resolved.model, provider: resolved.provider, base_url: resolved.base_url || '' };
  if (resolved.context) { model.context_length = resolved.context; model.ollama_num_ctx = resolved.context; }
  return {
    model,
    fallback_providers: [],
    fallback_models: {},
    credential_pool_strategies: {},
    mcp_servers: {},
    memory: { memory_enabled: false, user_profile_enabled: false, provider: '' },
    lsp: { enabled: false }, // a write must not start a language server; the round's proof reads it back
    plugins: { hook_callback_timeout: 480, enabled: ['sipnship'], entries: { sipnship: { allow_tool_override: false } } },
    delegation: { fallback_providers: [], provider: '', model: '', base_url: '' },
    moa: { active_preset: '' },
  };
}

/**
 * Makes the round's profile in SipNShip's own Hermes root, or sets it right again when SipNShip made it. One that is there and
 * was not made this way is never deleted or overwritten: the round says so and stops. `put` writes the rules' files (the
 * pointer and the instructions). No Hermes command is needed: the profile is a folder of plain files.
 */
function makeProfile({ root, profile, resolved, put }) {
  const home = path.join(root, 'profiles', profile);
  if (fs.existsSync(home) && !fs.existsSync(path.join(home, MADE))) {
    throw new Plain(`A Hermes profile named ${profile} is already here and SipNShip did not make it in its clean form, so it is left exactly as it is and nothing was started. To let SipNShip make its own, move that folder aside (${home}) and the next round makes a clean one. The job is left for Claude.`);
  }
  fs.mkdirSync(home, { recursive: true });
  // The sign-in file and its lock are Hermes's own, written by a hosted round for the key it was given. A round on another kind of
  // model (a local one is given no key and must find no such file) starts from a profile without them, so they are put aside here, in
  // this profile only (it carries the mark above, so SipNShip made it), never in the builder's Hermes folder; a hosted round makes them again.
  for (const name of ['auth.json', 'auth.lock']) {
    try { fs.renameSync(path.join(home, name), path.join(home, `${name}.last-round`)); } catch { /* not there */ }
  }
  fs.writeFileSync(path.join(home, MADE), 'Made by SipNShip from nothing, for its rounds only, in a Hermes root of its own. SipNShip rewrites config.yaml at the start of each round.\n');
  fs.writeFileSync(path.join(home, 'profile.yaml'), 'display_name: SipNShip rounds\n');
  fs.writeFileSync(path.join(home, 'config.yaml'), `${JSON.stringify(profileConfig(resolved), null, 2)}\n`);
  put(home);
  return { profile, home };
}

module.exports = { HOSTED_MODELS, HOSTED_PRICES, priceFor, readMinContext, keyNames, fromDotenv, readKey, resolveModel, profileConfig, makeProfile, loopback, Plain, MADE };
