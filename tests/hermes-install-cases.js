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
console.log(path.resolve(hermesRoot({ HERMES_HOME: path.join(root, 'profiles', 'mine') })) === path.resolve(root) ? 'root=ok' : 'root=wrong');
