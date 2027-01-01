'use strict';
// The records each Hermes job on this computer keeps while it runs, read by the drive's turn (hermes-turn.js): ending an
// agent a tick left behind, and counting the jobs on this computer's own model.

const fs = require('fs');
const path = require('path');
const round = require('./hermes-round.js');
const identity = require('./process-identity.js');

const readJson = (file) => { try { return JSON.parse(fs.readFileSync(file, 'utf8')); } catch { return null; } };
const writeJson = (file, value) => { fs.mkdirSync(path.dirname(file), { recursive: true }); fs.writeFileSync(file, JSON.stringify(value)); };

/**
 * Ends a Hermes agent a tick that ended left behind: a job not ended and older than its own time allows. Only a process
 * that is still the one that was started (same start time and program) is ended; a number another program now holds, or one
 * the system will not name, is left alone and written down as left. Returns what it left alone, as { file, why }.
 */
function sweep(dir, now = Date.now(), kill = round.killTree, who = identity.read) {
  const left = [];
  let files = [];
  try { files = fs.readdirSync(dir).filter((f) => f.endsWith('.json')); } catch { return left; }
  for (const f of files) {
    const file = path.join(dir, f);
    const s = readJson(file);
    if (!s || s.ended || !s.pid || !Number.isFinite(Date.parse(s.started))) continue;
    if (now - Date.parse(s.started) <= ((Number(s.budget) || round.BUDGET_SECONDS) + 120) * 1000) continue;
    let result;
    try { result = identity.endIfOurs(s, kill, who); } catch { result = 'unreadable'; }
    if (result === 'ended' || result === 'gone') writeJson(file, { ...s, ended: true });
    else { writeJson(file, { ...s, ended: true, left: result }); left.push({ file, why: identity.LEFT_ALONE[result] }); }
  }
  return left;
}

/**
 * How many jobs on this computer's own model are working now, from every project's job records. A record counts while it is
 * not ended, within its own time, and its process is not known to be gone or to be another program's.
 */
function localWorking(dir, now = Date.now(), who = identity.read) {
  let files = [];
  try { files = fs.readdirSync(dir).filter((f) => f.endsWith('.json')); } catch { return 0; }
  return files.filter((f) => {
    const s = readJson(path.join(dir, f));
    if (!s || !s.local || s.ended || !s.pid || !(now - Date.parse(s.started) <= ((Number(s.budget) || round.BUDGET_SECONDS) + 120) * 1000)) return false;
    const is = who(s.pid);
    if (is.gone) return false;
    return Boolean(is.unreadable || !s.identity || identity.same(is, s.identity));
  }).length;
}

module.exports = { sweep, localWorking };
