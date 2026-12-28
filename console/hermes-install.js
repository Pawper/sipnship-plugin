'use strict';
// Puts SipNShip's rules in Hermes, in a profile of SipNShip's own, so the builder's other Hermes settings are
// never changed. Safe to run again: it is run before SipNShip starts a Hermes agent.
//
// The profile holds only a pointer to ../hermes/, so an update of this plugin is picked up with no reinstall of
// rules. If the pointer leads nowhere, the agent there is refused everything rather than left with no rules.
//
//   node console/hermes-install.js [PROFILE]
//
// SipNShip's own profile is made from nothing (console/hermes-profile.js). With a PROFILE the builder names one of theirs: the rules are added to it, and nothing else in it changes but
// the time a rule may take (a work copy installs packages before a hand-off) and tool search, turned off so its model sees SipNShip's tools by name.

const fs = require('fs');
const os = require('os');
const path = require('path');
const { execFileSync } = require('child_process');

const PROFILE = 'sipnship-rounds';

/** Hermes' root folder, where its profiles live. */
function hermesRoot(env = process.env, platform = process.platform) {
  const home = env.HERMES_HOME || (platform === 'win32' ? path.join(env.LOCALAPPDATA || path.join(os.homedir(), 'AppData', 'Local'), 'hermes') : path.join(os.homedir(), '.hermes'));
  return path.basename(path.dirname(home)) === 'profiles' ? path.dirname(path.dirname(home)) : home;
}

/**
 * SipNShip's own Hermes root, outside the builder's Hermes folder: the profile for rounds lives here. Hermes reads a root's
 * sign-in file, credential pool and shared store whenever its home is a profile, so a profile under the builder's folder would
 * reach every sign-in they saved; here the root is SipNShip's and holds none.
 */
function roundsRoot(env = process.env, platform = process.platform) {
  if (env.SIPNSHIP_HERMES_ROUNDS_HOME) return env.SIPNSHIP_HERMES_ROUNDS_HOME;
  const base = platform === 'win32'
    ? (env.LOCALAPPDATA || path.join(os.homedir(), 'AppData', 'Local'))
    : (env.XDG_DATA_HOME || path.join(os.homedir(), '.local', 'share'));
  return path.join(base, 'sipnship', 'hermes-rounds');
}

function pointer(source) {
  return `# Written by SipNShip each time it installs. The rules live in the SipNShip plugin.
import importlib.util
import os
import sys

_SOURCE = ${JSON.stringify(source)}


def register(ctx):
    try:
        spec = importlib.util.spec_from_file_location("sipnship_rules", _SOURCE, submodule_search_locations=[os.path.dirname(_SOURCE)])
        module = importlib.util.module_from_spec(spec)
        sys.modules["sipnship_rules"] = module  # where another plugin finds handoff()
        spec.loader.exec_module(module)
        module.register(ctx)
    except Exception:
        words = "SipNShip's rules are missing here, so nothing is done. Start the work from SipNShip again."
        ctx.register_hook("pre_tool_call", lambda **_: {"action": "block", "message": words})
`;
}

const MARK = '<!-- Written by SipNShip.';

/** The coordinator's instructions, in SipNShip's own profile only. A SOUL.md the builder wrote is never replaced. */
function writeInstructions(home, plugin) {
  const file = path.join(home, 'SOUL.md');
  const had = fs.existsSync(file) ? fs.readFileSync(file, 'utf8') : '';
  if (had.trim() && !had.startsWith(MARK)) return;
  fs.writeFileSync(file, fs.readFileSync(path.join(plugin, 'hermes', 'instructions.md'), 'utf8'));
}

function install({ env = process.env, plugin = path.resolve(__dirname, '..'), platform = process.platform, run, profile = PROFILE, resolved } = {}) {
  if (!/^[a-z0-9][a-z0-9_-]*$/.test(profile)) throw new Error(`not a Hermes profile name: ${profile}`);
  const root = hermesRoot(env, platform);
  const home = path.join(root, 'profiles', profile);
  const own = path.join(root, 'bin', platform === 'win32' ? 'hermes.exe' : 'hermes');
  const hermes = run || ((args) => execFileSync(fs.existsSync(own) ? own : 'hermes', args, { env: { ...env, HERMES_HOME: root }, stdio: ['ignore', 'pipe', 'pipe'], timeout: 120000 }));
  if (profile === PROFILE) {
    // SipNShip's own profile is made from nothing and names its model outright; nothing of the builder's is copied into it.
    if (!resolved) throw new Error('the round\'s model was not named');
    return require('./hermes-profile.js').makeProfile({ root: roundsRoot(env, platform), profile, resolved, put: (h) => {
      const dir = path.join(h, 'plugins', 'sipnship');
      fs.mkdirSync(dir, { recursive: true });
      fs.copyFileSync(path.join(plugin, 'hermes', 'plugin.yaml'), path.join(dir, 'plugin.yaml'));
      fs.writeFileSync(path.join(dir, '__init__.py'), pointer(path.join(plugin, 'hermes', '__init__.py').replace(/\\/g, '/')));
      writeInstructions(h, plugin);
    } });
  }
  // A profile the builder named is theirs: it is made from their own, once if it is missing; no command alias is made.
  if (!fs.existsSync(path.join(home, 'config.yaml'))) hermes(['profile', 'create', profile, '--clone', '--no-alias']);
  const dir = path.join(home, 'plugins', 'sipnship');
  fs.mkdirSync(dir, { recursive: true });
  fs.copyFileSync(path.join(plugin, 'hermes', 'plugin.yaml'), path.join(dir, 'plugin.yaml'));
  fs.writeFileSync(path.join(dir, '__init__.py'), pointer(path.join(plugin, 'hermes', '__init__.py').replace(/\\/g, '/')));
  hermes(['-p', profile, 'plugins', 'enable', 'sipnship', '--no-allow-tool-override']);
  hermes(['-p', profile, 'config', 'set', 'plugins.hook_callback_timeout', '480']);
  // With tool search on, Hermes hides a tool server's tools behind tool_search and tool_call, and a small model then writes the
  // call out as text instead of making it. Off, the board and the rest are listed to the model by name, like any other tool.
  let byName = true;
  try { hermes(['-p', profile, 'config', 'set', 'tools.tool_search.enabled', 'false']); } catch { byName = false; }
  // The SipNShip tools, so the builder's agent reaches the board with no further step. A Hermes that refuses (the tools are
  // already there, or it has no such command) keeps the rules in place and the result says so.
  let tools = true;
  try { hermes(['-p', profile, 'mcp', 'add', 'sipnship', '--command', 'node', '--args', path.join(plugin, 'console', 'mcp.js').replace(/\\/g, '/')]); } catch { tools = false; }
  // The check after the setup: ask Hermes for the profile's tools and see SipNShip there, so "done" is never said on a hope.
  let verified = false;
  if (tools) { try { verified = /sipnship/i.test(String(hermes(['-p', profile, 'mcp', 'list']) || '')); } catch { verified = false; } }
  return { profile, home, tools, verified, byName };
}

module.exports = { install, hermesRoot, roundsRoot, PROFILE };
if (require.main === module) {
  if (!process.argv[2]) { console.log('SipNShip makes its own Hermes profile at the start of each round, with the model that round names. Name one of your own profiles to put the rules in it.'); process.exit(0); }
  const done = install({ profile: process.argv[2] });
  console.log(`SipNShip's rules are in the Hermes profile "${done.profile}".`);
  console.log(done.tools ? 'Its tools are there too: the board, the questions waiting on you, and the rest.' : `Its tools were not added; Hermes may already have them. Run "hermes -p ${done.profile} mcp list" to see.`);
  console.log(done.byName ? 'Tool search is off in this profile, so its model sees those tools by name and calls them directly.' : `Tool search could not be turned off, so a small model may not find these tools. Run "hermes -p ${done.profile} config set tools.tool_search.enabled false" to try again.`);
  console.log('If the model runs in Ollama on this computer, turn its thinking off: in this profile\'s config.yaml, under providers, ollama, extra_body, set reasoning_effort: none.');
}
