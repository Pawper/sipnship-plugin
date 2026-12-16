'use strict';
// Puts SipNShip's rules in Hermes, in a profile of SipNShip's own, so the builder's other Hermes settings are
// never changed. Safe to run again: it is run before SipNShip starts a Hermes agent.
//
// The profile holds only a pointer to ../hermes/, so an update of this plugin is picked up with no reinstall of
// rules. If the pointer leads nowhere, the agent there is refused everything rather than left with no rules.
//
//   node console/hermes-install.js [PROFILE]
//
// With a PROFILE the builder names one of theirs: the rules are added to it, and nothing else in it changes but
// the time a rule may take (a work copy installs packages before a hand-off).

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

function install({ env = process.env, plugin = path.resolve(__dirname, '..'), platform = process.platform, run, profile = PROFILE } = {}) {
  if (!/^[a-z0-9][a-z0-9_-]*$/.test(profile)) throw new Error(`not a Hermes profile name: ${profile}`);
  const root = hermesRoot(env, platform);
  const home = path.join(root, 'profiles', profile);
  const own = path.join(root, 'bin', platform === 'win32' ? 'hermes.exe' : 'hermes');
  const hermes = run || ((args) => execFileSync(fs.existsSync(own) ? own : 'hermes', args, { env: { ...env, HERMES_HOME: root }, stdio: ['ignore', 'pipe', 'pipe'], timeout: 120000 }));
  // Its model and sign-in to the model are copied from the builder's own profile, once; no command alias is made.
  if (!fs.existsSync(path.join(home, 'config.yaml'))) hermes(['profile', 'create', profile, '--clone', '--no-alias']);
  const dir = path.join(home, 'plugins', 'sipnship');
  fs.mkdirSync(dir, { recursive: true });
  fs.copyFileSync(path.join(plugin, 'hermes', 'plugin.yaml'), path.join(dir, 'plugin.yaml'));
  fs.writeFileSync(path.join(dir, '__init__.py'), pointer(path.join(plugin, 'hermes', '__init__.py').replace(/\\/g, '/')));
  if (profile === PROFILE) writeInstructions(home, plugin);
  hermes(['-p', profile, 'plugins', 'enable', 'sipnship', '--no-allow-tool-override']);
  hermes(['-p', profile, 'config', 'set', 'plugins.hook_callback_timeout', '480']);
  if (profile === PROFILE) hermes(['-p', profile, 'config', 'set', 'lsp.enabled', 'false']); // a write must not start a language server; the round's proof reads it back
  return { profile, home };
}

module.exports = { install, hermesRoot, PROFILE };
if (require.main === module) {
  const done = install({ profile: process.argv[2] || PROFILE });
  console.log(`SipNShip's rules are in the Hermes profile "${done.profile}".`);
}
