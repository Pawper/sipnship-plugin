'use strict';
// The Claude Code adapter (specs/037-any-agent, "Adapters"): what SipNShip knows about Claude Code, named in one
// place, so no other file spells out its name or its files. It answers three things SipNShip already does with it:
// held to the rules by the plugin's hooks (hooks/hooks.json), read from its own session logs (console/sessions.js
// reads them), and told what it may do by itself in the project's settings file (console/permissions.js asks).

const os = require('os');
const path = require('path');

/** The agent's name as a builder reads it. */
const NAME = 'Claude Code';
/** Where the plugin registers its rules with it, from the plugin's own folder. */
const HOOKS_FILE = 'hooks/hooks.json';
/** The project's settings file, as git and a person name it. */
const SETTINGS_FILE = '.claude/settings.json';

/** The settings file of the project at root. */
const settingsPath = (root) => path.join(root, '.claude', 'settings.json');
/** Where it keeps every project's session logs. */
const logsDir = (home = os.homedir()) => path.join(home, '.claude', 'projects');
/** Its log folder name for a working directory: every non-alphanumeric becomes a dash. */
const logFolder = (cwd) => String(cwd).replace(/[^A-Za-z0-9]/g, '-');
/** The file its subscription sign-in is kept in. */
const credentialsFile = (home = os.homedir()) => path.join(home, '.claude', '.credentials.json');

// mergeSettings(existing, allow): the settings with every rule in allow
// added once to permissions.allow; every other key and rule is kept.
function mergeSettings(existing, allow) {
  const out = existing && typeof existing === 'object' ? JSON.parse(JSON.stringify(existing)) : {};
  if (!out.permissions || typeof out.permissions !== 'object') out.permissions = {};
  const list = Array.isArray(out.permissions.allow) ? out.permissions.allow : [];
  for (const r of allow) if (!list.includes(r)) list.push(r);
  out.permissions.allow = list;
  return out;
}

module.exports = { NAME, HOOKS_FILE, SETTINGS_FILE, settingsPath, logsDir, logFolder, credentialsFile, mergeSettings };
