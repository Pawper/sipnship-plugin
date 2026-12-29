'use strict';
// A wake that stepped back because the project's own drive run was going is not lost (specs/030-plugin-wake). The tick says
// which run it stepped back for; the ticker holds that one wake and, at its half-minute beat, asks GitHub about that one run
// (by REST, no more than every two minutes) and takes the wake again, as a wake, once the run has ended. Then the check runs,
// so the approved list is real: a round the run already started is claimed (claim.sh turns a second starter away), and one
// with nothing approved any more starts no model. At most one wake is held per project; it is given up after the run's own
// time limit, counted from the first hold, and the log says so. The hold is kept in the wake folder (`<repo>.held`, a name
// of its own beside `<repo>.pid` and `<repo>.release`), so a restart of the connection does not lose it. A project with no
// drive-wake.yml never has one held.

const fs = require('fs');

/** The drive job's own time limit in drive-wake.yml (timeout-minutes), after which a held wake is given up. */
const HELD_MAX_MS = 100 * 60000;
/** How often GitHub is asked about the held run. */
const ASK_EVERY_MS = 2 * 60000;

/** Whether run ID has ended: one REST read of that run only. A read that fails is not an end. */
async function runEnded(root, id, run) {
  const r = await run('gh', ['api', `repos/{owner}/{repo}/actions/runs/${id}`, '--jq', '.status'], { cwd: root, timeoutMs: 20000 });
  return !!r && r.status === 0 && String(r.stdout).trim() === 'completed';
}

/** What the ticker keeps for a wake that stepped back: the run, how to ask about it, and when it was first held. */
const hold = (h, at) => (h && h.runId ? { runId: h.runId, ended: h.ended, since: at, checkedAt: at } : null);

/** The held wake kept in a file of the wake folder: { runId, since } and nothing else. A file that cannot be read is no held wake. */
function fileStore(file, root, run) {
  const runner = (...a) => (run || require('./wake-tick').exec)(...a);
  return {
    read() {
      try {
        const o = JSON.parse(fs.readFileSync(file, 'utf8'));
        return o && Number.isInteger(o.runId) && o.runId > 0 && Number.isFinite(o.since) ? { runId: o.runId, since: o.since } : null;
      } catch { return null; }
    },
    save(h) { try { fs.writeFileSync(file, JSON.stringify({ runId: h.runId, since: h.since })); } catch { /* held in memory still */ } },
    clear() { try { fs.rmSync(file, { force: true }); } catch { /* gone */ } },
    ended: (id) => runEnded(root, id, runner),
  };
}

/** At start: a wake held before a restart is held again, with its first time. */
function restore(t, store) {
  const r = store && store.read();
  if (r) t.held = { runId: r.runId, since: r.since, checkedAt: 0, ended: () => store.ended(r.runId) };
}

/**
 * What is held after a tick ended. Only a wake holds or drops: a look that ends leaves the held wake as it was. The same run
 * held again keeps its first time. The file follows.
 */
function after(t, kind, result, at) {
  if (kind !== 'wake') return t.held;
  const next = hold(result && result.held, at);
  if (next && t.held && t.held.runId === next.runId) next.since = t.held.since;
  if (t.store) { if (next) t.store.save(next); else t.store.clear(); }
  return next;
}

/**
 * At a heartbeat, after a waiting wake has been taken: the held wake is given up after its time limit, asked about no more
 * than every two minutes, and taken again as a wake once its run has ended. `blocked` holds it back (the signed-out wait).
 * Returns a promise when it is holding one, else null.
 */
function step(t, now, note, wake, blocked = false) {
  const h = t.held;
  if (!h || t.running) return null;
  const drop = () => { t.held = null; if (t.store) t.store.clear(); };
  if (now() - h.since >= HELD_MAX_MS) { drop(); note(`gave up waiting for the project's own run ${h.runId}: it passed its own time limit`); return Promise.resolve(); }
  if (blocked || now() - h.checkedAt < ASK_EVERY_MS) return Promise.resolve();
  h.checkedAt = now();
  return Promise.resolve().then(() => h.ended()).catch(() => false).then((over) => {
    if (!over || t.held !== h) return;
    drop();
    note(`the project's own run ${h.runId} has ended; taking the held wake again`);
    return wake('wake', { own: true }); // the same press still waiting, not a new one
  });
}

module.exports = { runEnded, hold, after, fileStore, restore, step, HELD_MAX_MS, ASK_EVERY_MS };
