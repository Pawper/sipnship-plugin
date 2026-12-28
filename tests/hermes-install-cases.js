'use strict';
// Installs into a throwaway Hermes root with a stand-in for the hermes program. Argument: that root.
const fs = require('fs');
const path = require('path');
const { install, hermesRoot } = require('../console/hermes-install');

const root = process.argv[2];
const own = `${root}-rounds`; // SipNShip's own Hermes root, a different folder from the builder's
const calls = [];
const run = (args) => {
  calls.push(args.join(' '));
  if (args.includes('list')) return 'sipnship  node  enabled';
  if (args[1] === 'create') {
    fs.mkdirSync(path.join(root, 'profiles', args[2]), { recursive: true });
    fs.writeFileSync(path.join(root, 'profiles', args[2], 'config.yaml'), '');
  }
};
install({ env: { HERMES_HOME: root, SIPNSHIP_HERMES_ROUNDS_HOME: own }, run, resolved: { provider: 'ollama', model: 'qwen3.5-64k:9b', base_url: 'http://127.0.0.1:11434/v1', context: 64000 } });
install({ env: { HERMES_HOME: root, SIPNSHIP_HERMES_ROUNDS_HOME: own }, run, resolved: { provider: 'ollama', model: 'qwen3.5-64k:9b', base_url: 'http://127.0.0.1:11434/v1', context: 64000 } });
console.log(calls.join(' | ') || 'no-hermes-command');
console.log(fs.existsSync(path.join(root, 'profiles', 'sipnship-rounds')) ? 'builders-folder=touched' : 'builders-folder=untouched');
calls.length = 0;
fs.mkdirSync(path.join(root, 'profiles', 'mine'), { recursive: true });
fs.writeFileSync(path.join(root, 'profiles', 'mine', 'config.yaml'), '');
install({ env: { HERMES_HOME: root }, run, profile: 'mine' });
console.log(calls.some((c) => c.includes('create')) ? 'named=created' : 'named=ok');
console.log(calls.some((c) => c.includes('lsp')) ? 'named-keeps-its-settings=wrong' : 'named-keeps-its-settings=ok');
console.log(calls.some((c) => c.includes('mcp add sipnship --command node --args') && c.includes('console/mcp.js')) ? 'tools=ok' : 'tools=wrong');
console.log(calls.includes('-p mine config set tools.tool_search.enabled false') ? 'tools-by-name=ok' : 'tools-by-name=wrong');
const older = install({ env: { HERMES_HOME: root }, run: (args) => { if (args.includes('tools.tool_search.enabled')) throw new Error('unknown key'); return run(args); }, profile: 'mine' });
console.log(!older.byName && older.verified ? 'no-tool-search-still-set-up=ok' : 'no-tool-search-still-set-up=wrong');
console.log(path.resolve(hermesRoot({ HERMES_HOME: path.join(root, 'profiles', 'mine') })) === path.resolve(root) ? 'root=ok' : 'root=wrong');
const named = install({ env: { HERMES_HOME: root }, run, profile: 'mine' });
console.log(named.verified ? 'verified=ok' : 'verified=wrong');
const soul = path.join(own, 'profiles', 'sipnship-rounds', 'SOUL.md');
console.log(fs.existsSync(soul) && fs.readFileSync(soul, 'utf8').includes('SipNShip coordinator') && !fs.existsSync(path.join(root, 'profiles', 'mine', 'SOUL.md')) ? 'soul=ok' : 'soul=wrong');
fs.writeFileSync(soul, "The builder's own words.");
install({ env: { HERMES_HOME: root, SIPNSHIP_HERMES_ROUNDS_HOME: own }, run, resolved: { provider: 'ollama', model: 'qwen3.5-64k:9b', base_url: 'http://127.0.0.1:11434/v1', context: 64000 } });
console.log(fs.readFileSync(soul, 'utf8') === "The builder's own words." ? 'kept=ok' : 'kept=wrong');
