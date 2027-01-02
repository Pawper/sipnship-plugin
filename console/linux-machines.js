'use strict';
// The machines in the Linux this computer already has (spec 047), for a project set up before setup added them:
// an approved request to add machines adds them too, from this ordinary side, never the administrator's. Where the
// computer lacks what they need, or the project's queue knows no Linux place, nothing runs and nothing is said.

const fs = require('fs');
const path = require('path');

const ADD_MS = 30 * 60000;

// Never throws and never changes the request's outcome: the Windows machines that were asked for are added either way.
function addLinuxMachines(ctx) {
  const script = path.join(ctx.root, 'scripts', 'ci', 'add-linux-runner.ps1');
  let drain = '';
  try { drain = fs.readFileSync(path.join(ctx.root, '.github', 'workflows', 'queue-drain.yml'), 'utf8'); } catch { return; }
  if (!fs.existsSync(script) || !drain.includes('vars.CI_LINUX_LANDING')) return;
  const r = ctx.exec('gh', ['api', `repos/${ctx.fullName}/actions/runners?per_page=100`, '--paginate', '--jq', '.runners[].labels[].name'], { cwd: ctx.root, timeoutMs: 60000 });
  if (r.status !== 0) return;
  const marks = String(r.stdout).split(/\r?\n/);
  if (marks.includes('linux-landing')) return;
  const run = (...args) => ctx.exec('powershell', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', script, ...args], { cwd: ctx.root, timeoutMs: ADD_MS }).status;
  if (run('-Check') !== 0) return;
  // A project that already has a Linux build machine takes only the landing place.
  run(...(marks.includes('linux-build') ? ['-Landing'] : []));
}

module.exports = { addLinuxMachines };
