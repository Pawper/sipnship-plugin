'use strict';
// Installs into a throwaway Hermes root with a stand-in for the hermes program. Argument: that root.
const fs = require('fs');
const path = require('path');
const { install, hermesRoot } = require('../console/hermes-install');

const root = process.argv[2];
const calls = [];
const run = (args) => {
  calls.push(args.join(' '));
  if (args[1] === 'create') {
    fs.mkdirSync(path.join(root, 'profiles', args[2]), { recursive: true });
    fs.writeFileSync(path.join(root, 'profiles', args[2], 'config.yaml'), '');
  }
};
install({ env: { HERMES_HOME: root }, run });
install({ env: { HERMES_HOME: root }, run });
console.log(calls.join(' | '));
calls.length = 0;
fs.mkdirSync(path.join(root, 'profiles', 'mine'), { recursive: true });
fs.writeFileSync(path.join(root, 'profiles', 'mine', 'config.yaml'), '');
install({ env: { HERMES_HOME: root }, run, profile: 'mine' });
console.log(calls.some((c) => c.includes('create')) ? 'named=created' : 'named=ok');
console.log(calls.some((c) => c.includes('lsp')) ? 'named-keeps-its-settings=wrong' : 'named-keeps-its-settings=ok');
console.log(path.resolve(hermesRoot({ HERMES_HOME: path.join(root, 'profiles', 'mine') })) === path.resolve(root) ? 'root=ok' : 'root=wrong');
const soul = path.join(root, 'profiles', 'sipnship-rounds', 'SOUL.md');
console.log(fs.existsSync(soul) && fs.readFileSync(soul, 'utf8').includes('SipNShip coordinator') && !fs.existsSync(path.join(root, 'profiles', 'mine', 'SOUL.md')) ? 'soul=ok' : 'soul=wrong');
fs.writeFileSync(soul, "The builder's own words.");
install({ env: { HERMES_HOME: root }, run });
console.log(fs.readFileSync(soul, 'utf8') === "The builder's own words." ? 'kept=ok' : 'kept=wrong');
