'use strict';
// Gives a test file one temporary folder of its own, removed when the file ends, so a test run straight with
// node --test leaves nothing behind in the machine's Temp folder (#6449). Require it first in a test file:
// every folder the test makes with os.tmpdir() lands inside it, and so does every process the test starts.
const fs = require('fs');
const os = require('os');
const path = require('path');

const own = fs.mkdtempSync(path.join(os.tmpdir(), 'sns-test-'));
process.env.TMPDIR = process.env.TEMP = process.env.TMP = own;
process.on('exit', () => {
  try { fs.rmSync(own, { recursive: true, force: true, maxRetries: 3 }); } catch (e) { /* a file still held open; the next run's folder is its own */ }
});
module.exports = own;
