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

/** The machine's own Ollama says which model is meant and how much it holds in mind. Anything it cannot say is a no. */
async function resolveModel(choice, { ollama = process.env.SIPNSHIP_OLLAMA || OLLAMA, fetchJson } = {}) {
  if (!choice || !choice.provider) throw new Plain('No model was named, so nothing was started.');
  if (choice.provider !== 'local') {
    if (!choice.model) throw new Plain('The saved choice names no model, so nothing was started.');
    return { provider: choice.provider, model: choice.model, base_url: '', context: null };
  }
  const get = fetchJson || (async (url, body) => {
    const r = await fetch(url, body ? { method: 'POST', body: JSON.stringify(body), signal: AbortSignal.timeout(15000) } : { signal: AbortSignal.timeout(15000) });
    if (!r.ok) throw new Error(`status ${r.status}`);
    return r.json();
  });
  const unsure = (why) => new Plain(`The local model could not be told (${why}), so nothing was started. No hosted model is used instead.`);
  if (!loopback(ollama)) throw unsure('a local model runs on this computer, and the address given is not this computer\'s own');
  let tags;
  let running;
  try { tags = await get(`${ollama}/api/tags`); running = await get(`${ollama}/api/ps`); } catch { throw unsure('the machine\'s own Ollama did not answer'); }
  const installed = (tags.models || []).map((m) => m.name);
  const loaded = (running.models || []).map((m) => m.name);
  let model;
  if (choice.model && choice.model !== 'local') {
    if (!installed.includes(choice.model)) throw unsure(`Ollama does not have ${choice.model}`);
    model = choice.model;
  } else if (loaded.length === 1) model = loaded[0];
  else if (!loaded.length && installed.length === 1) model = installed[0];
  else throw unsure(loaded.length > 1 ? 'more than one model is running' : 'the choice does not name one and several are installed');
  let context = null;
  try {
    const shown = await get(`${ollama}/api/show`, { model });
    const m = /num_ctx\s+(\d+)/.exec(String(shown.parameters || ''));
    context = m ? Number(m[1]) : null;
  } catch { throw unsure(`its size in mind for ${model} was not readable`); }
  if (!context) throw unsure(`${model} has no size in mind set on it`);
  return { provider: 'ollama', model, base_url: `${ollama}/v1`, context };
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
  fs.writeFileSync(path.join(home, MADE), 'Made by SipNShip from nothing, for its rounds only, in a Hermes root of its own. SipNShip rewrites config.yaml at the start of each round.\n');
  fs.writeFileSync(path.join(home, 'profile.yaml'), 'display_name: SipNShip rounds\n');
  fs.writeFileSync(path.join(home, 'config.yaml'), `${JSON.stringify(profileConfig(resolved), null, 2)}\n`);
  put(home);
  return { profile, home };
}

module.exports = { keyNames, fromDotenv, readKey, resolveModel, profileConfig, makeProfile, loopback, Plain, MADE };
