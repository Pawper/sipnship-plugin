'use strict';
// The command a message names for the builder to run (#7294): this copy's own cli.js by its full path, since
// SipNShip's command is not on npm and a message must never name one that cannot be run.

const path = require('path');

const CLI = path.join(__dirname, 'cli.js');

/** `node "<this copy>/console/cli.js" WORDS`. */
const command = (words) => `node "${CLI}" ${words}`;

module.exports = { command, CLI };
