'use strict';
// Reads the saved choice of who does each kind of work (the one line the project keeps, from the variable
// SIPNSHIP_WORKFLOW_MODELS) and prints what the drive can act on, one `name<TAB>value` line each: roundModel,
// roundEffort, dispatchModel, dispatchEffort. A line that is not exactly the saved shape, or not one SipNShip can run,
// prints nothing, so the drive keeps its defaults. Nothing is written and nothing is started (specs/039-agentic-workflows).
const path = require('path');
const { driveChoices } = require(path.join(__dirname, '..', '..', 'console', 'workflow-rules.js'));

const c = driveChoices(process.argv[2] || '');
if (c) {
  process.stdout.write(`roundModel\t${c.round}\nroundEffort\t${c.roundEffort}\ndispatchModel\t${c.dispatch}\ndispatchEffort\t${c.dispatchEffort}\n`);
}
