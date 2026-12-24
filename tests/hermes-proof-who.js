'use strict';
// Who starts the Hermes proof: reads the workflow's own condition and asks it about each kind of author of a change to
// Maya's rooftop-garden app. Argument: the workflow file. Prints one line.
const cond = /\n    if: >-\n\s*\$\{\{([\s\S]*?)\}\}/.exec(require('fs').readFileSync(process.argv[2], 'utf8').replace(/\r/g, ''))[1];
const run = new Function('github', 'contains', 'fromJSON', `return (${cond});`);
const HERMES = 'A Hermes agent wrote this; its tests have not been run on this computer.';
const ask = (login, association, from = 'maya/roof', body = HERMES) => (run({ repository: 'maya/roof', event: { pull_request: { head: { repo: { full_name: from } }, user: { login }, author_association: association, body } } }, (a, b) => a.includes(b), JSON.parse) ? 'yes' : 'no');
console.log([
  `writer=${ask('maya', 'OWNER')}`,
  `app=${ask('sipnship[bot]', 'NONE')}`,
  `app-fork=${ask('sipnship[bot]', 'NONE', 'sam/roof')}`,
  `outsider=${ask('sam', 'NONE')}`,
  `other-app=${ask('other[bot]', 'NONE')}`,
  `other-change=${ask('sipnship[bot]', 'NONE', 'maya/roof', 'Water the herb bed.')}`,
].join(' '));
