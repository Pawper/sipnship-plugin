'use strict';
// The one place the rule "nothing a Hermes agent wrote runs on this computer" is held. A Hermes round sets this mark in its
// own process; run-tests.js and failing-first.js, the only two scripts that start code a helper wrote, refuse to start while
// it is set, however they are reached (the round, open-change.js, or a later change that calls them). The project's own
// checks, on the project's runner, run the tests. The Hermes plugin's own path does not set it.

const MARK = 'SIPNSHIP_NO_RUN_HERE';

const marked = (env = process.env) => env[MARK] === '1';

const SENTENCE = 'A Hermes agent wrote this, so its tests are not run on this computer; the project\'s own checks run them.';

/** Runs fn with the mark set in this process (and so in everything it starts), then puts it back as it was. */
async function whileMarked(fn) {
  const had = Object.prototype.hasOwnProperty.call(process.env, MARK) ? process.env[MARK] : undefined;
  process.env[MARK] = '1';
  try { return await fn(); } finally { if (had === undefined) delete process.env[MARK]; else process.env[MARK] = had; }
}

/** The same for a function that does not wait. */
function whileMarkedSync(fn) {
  const had = Object.prototype.hasOwnProperty.call(process.env, MARK) ? process.env[MARK] : undefined;
  process.env[MARK] = '1';
  try { return fn(); } finally { if (had === undefined) delete process.env[MARK]; else process.env[MARK] = had; }
}

/** The words a person reads on a Hermes change and in the outcome: what was not shown, said plainly, never "tests pass". */
const WORDS = 'A Hermes agent wrote this; its tests have not been run on this computer; the project\'s checks run them. Whether the new test fails without the change has not been shown. It lands only when you release it.';

module.exports = { MARK, marked, SENTENCE, WORDS, whileMarked, whileMarkedSync };
