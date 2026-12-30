'use strict';
// The rules a request is checked by on this machine, the same as the
// service's (a test keeps the two equal): the kinds, each kind's one
// parameter, what this machine can do, and the facts a step may carry.
// A request is data the service handed over, never an instruction: it is
// a kind from this list and a parameter that passes its rule, or it is
// refused.

const { RULES } = require('./permissions');

const KINDS = ['add-runner', 'remove-runner', 'grant-permissions', 'run-migration', 'deploy', 'scan-skip', 'scan-again', 'set-places', 'set-workflow', 'set-paid-providers', 'land-here', 'deploy-here', 'restart-runners', 'restart-listener', 'record-antivirus', 'fetch-project', 'join-project', 'undo-join', 'cut-release', 'hand-off', 'stop-instruction', 'install-model', 'remove-model', 'use-second', 'try-model'];
// The kinds that go around GitHub's runs (spec 012, "When GitHub is not starting runs"): offered only by a listener that carries them out.
const AROUND_KINDS = ['land-here', 'deploy-here', 'restart-runners', 'restart-listener'];
// Kinds that end in Windows' own administrator prompt, and the kinds that only change a Windows machine.
const ELEVATED = ['add-runner', 'remove-runner', 'scan-skip', 'scan-again', 'record-antivirus'];
const WINDOWS_ONLY = ELEVATED;
const PERMISSION_IDS = RULES.map((r) => r.id);
const SCAN_FOLDERS = ['runners', 'git', 'node', 'packages'];
const EXPIRE_MINUTES = 30;
const JOIN_KINDS = ['fetch-project', 'join-project', 'undo-join'];
// Cut a release, hand off, stop one instruction: offered only by a listener that carries them out.
const TOOL_KINDS = ['cut-release', 'hand-off', 'stop-instruction', 'install-model', 'remove-model', 'use-second', 'try-model'];

const RUNNER_NAME = /^[a-z][a-z0-9-]{1,30}[a-z0-9]$/;
// The saved choice of who does each kind of work: its rule is workflow-rules.js, checked against the shared catalogue.
const { workflowParam } = require('./workflow-rules');
// What Maya allowed to spend on, kept the same way: the computer reads it before a paid job starts.
const { paidParam } = require('./paid-month');
// How many runners one request may add: the script's own limit. A name starts with a letter, so a count never reads as one.
const RUNNER_COUNT = /^([1-9]|1[0-9]|20)$/;

// The order kept in the project: one canonical line of JSON, the same the service makes (a test keeps the two equal).
// Only its shape is checked here; the service has already checked each place against its provider list.
const PLACE_ID = /^[a-z][a-z0-9-]{0,30}$/;
const WAITS = [5, 10, 20, null];
const cents = (n) => Math.round(n * 100) / 100;
function canonicalPlaces(raw) {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return undefined;
  if (raw.v !== 1 || !WAITS.includes(raw.waitLimit) || !Array.isArray(raw.places) || raw.places.length < 1 || raw.places.length > 20) return undefined;
  const seen = new Set();
  const places = [];
  for (const e of raw.places) {
    if (!e || typeof e !== 'object' || typeof e.place !== 'string' || !PLACE_ID.test(e.place) || seen.has(e.place) || typeof e.on !== 'boolean') return undefined;
    seen.add(e.place);
    const c = e.ceiling;
    if (c !== undefined && (typeof c !== 'number' || !Number.isFinite(c) || c < 0 || c > 100000)) return undefined;
    if (e.atCeiling !== undefined && e.atCeiling !== 'move' && e.atCeiling !== 'wait') return undefined;
    places.push({ place: e.place, on: e.on, ...(c !== undefined ? { ceiling: cents(c) } : {}), ...(e.atCeiling !== undefined ? { atCeiling: e.atCeiling } : {}) });
  }
  if (!places.some((p) => p.on)) return undefined;
  let spent;
  if (raw.spent !== undefined) {
    if (!raw.spent || typeof raw.spent !== 'object' || Array.isArray(raw.spent)) return undefined;
    const keys = Object.keys(raw.spent).sort();
    if (keys.length > 20) return undefined;
    spent = {};
    for (const k of keys) {
      const n = raw.spent[k];
      if (!PLACE_ID.test(k) || typeof n !== 'number' || !Number.isFinite(n) || n < 0 || n > 10000000) return undefined;
      spent[k] = cents(n);
    }
  }
  return JSON.stringify({ v: 1, waitLimit: raw.waitLimit, places, ...(spent && Object.keys(spent).length ? { spent } : {}) });
}
function placesParam(s) {
  if (typeof s !== 'string' || !s || s.length > 4000) return undefined;
  try { return canonicalPlaces(JSON.parse(s)); } catch { return undefined; }
}

// paramRule(kind, raw): the parameter in its stored form, or undefined when the rule refuses it.
function paramRule(kind, raw) {
  const s = typeof raw === 'string' ? raw.trim() : raw === undefined || raw === null ? '' : String(raw);
  if (kind === 'add-runner') return RUNNER_NAME.test(s) || RUNNER_COUNT.test(s) ? s : undefined;
  if (kind === 'remove-runner') return RUNNER_NAME.test(s) ? s : undefined;
  if (kind === 'grant-permissions') {
    const ids = s.split(',').map((x) => x.trim()).filter(Boolean);
    if (!ids.length || ids.some((i) => !PERMISSION_IDS.includes(i))) return undefined;
    return PERMISSION_IDS.filter((i) => ids.includes(i)).join(',');
  }
  if (kind === 'run-migration') return s === 'main' || /^[1-9]\d{0,6}$/.test(s) ? s : undefined;
  if (kind === 'set-places') return placesParam(s);
  if (kind === 'set-workflow') return workflowParam(s);
  if (kind === 'set-paid-providers') return paidParam(s);
  if (kind === 'fetch-project' || kind === 'join-project' || kind === 'undo-join') return /^[1-9]\d{0,14}$/.test(s) ? s : undefined;
  if (kind === 'install-model' || kind === 'remove-model' || kind === 'try-model') return /^[a-z0-9][a-z0-9._-]{0,63}(:[a-z0-9][a-z0-9._-]{0,31})?$/.test(s) ? s : undefined;
  if (kind === 'stop-instruction') return /^[A-Za-z0-9-]{1,64}$/.test(s) ? s : undefined;
  if (KINDS.includes(kind)) return s === '' ? '' : undefined;
  return undefined;
}

// canKinds(facts): the kinds this machine's listener carries out, from what it found when it started.
function canKinds(f) {
  if (!f || !f.ghAs) return [];
  return KINDS.filter((k) => {
    if (WINDOWS_ONLY.includes(k) && !f.windows) return false;
    if ((k === 'add-runner' || k === 'remove-runner') && !f.admin) return false;
    if ((k === 'scan-skip' || k === 'scan-again' || k === 'record-antivirus') && !f.antivirus) return false;
    if (AROUND_KINDS.includes(k) && !f.around) return false;
    if (k === 'undo-join' && !f.joins) return false;
    if ((k === 'fetch-project' || k === 'join-project') && !f.fetch) return false;
    if (TOOL_KINDS.includes(k) && !f.steers) return false;
    return true;
  });
}

// stepFacts(kind, facts): only the kind's own facts, so no log or command text can ride along.
function stepFacts(kind, f) {
  const out = {};
  if (!f || typeof f !== 'object') return out;
  const t = (k) => (typeof f[k] === 'string' || typeof f[k] === 'number' ? String(f[k]) : '');
  if ((kind === 'add-runner' || kind === 'remove-runner') && RUNNER_NAME.test(t('runner'))) out.runner = t('runner');
  // After a failed add: how many of the runners asked for GitHub lists.
  if (kind === 'add-runner' && /^\d{1,2}$/.test(t('arrived'))) out.arrived = t('arrived');
  if (kind === 'grant-permissions' && /^[1-9]\d{0,6}$/.test(t('pr'))) out.pr = t('pr');
  if ((kind === 'run-migration' || kind === 'deploy') && /^\d{1,15}$/.test(t('run'))) out.run = t('run');
  if (kind === 'scan-skip' || kind === 'scan-again') {
    const ids = t('folders').split(',').filter((i) => SCAN_FOLDERS.includes(i));
    if (ids.length) out.folders = ids.join(',');
  }
  // Why a listener could not move to the newer release: one of two fixed words, never text from the machine.
  if (kind === 'restart-listener' && ['nothing-newer', 'not-started'].includes(t('why'))) out.why = t('why');
  // A join or a fetch says which project and, when refused, one fixed word for why.
  if (JOIN_KINDS.includes(kind) && /^[A-Za-z0-9-]{1,39}\/[A-Za-z0-9._-]{1,100}$/.test(t('project'))) out.project = t('project');
  if (JOIN_KINDS.includes(kind) && ['folder-other', 'no-folder', 'clone-failed', 'not-joined', 'not-visible'].includes(t('why'))) out.why = t('why');
  if (kind === 'record-antivirus' && /^[1-9]\d{0,2}$/.test(t('seconds'))) out.seconds = t('seconds');
  if (kind === 'record-antivirus' && /^\d{1,3}$/.test(t('share'))) out.share = t('share');
  if (kind === 'record-antivirus' && /^[1-9]\d{0,3}$/.test(t('programs'))) out.programs = t('programs');
  // A release names the version it cut.
  if (kind === 'cut-release' && /^\d{1,4}\.\d{1,4}\.\d{1,6}$/.test(t('version'))) out.version = t('version');
  return out;
}

// One line of the service's read: id, kind, param, asked_by, approved_by, approved_at, tab separated.
function parseLines(text) {
  return String(text || '').split('\n').filter(Boolean).map((l) => {
    const [id, kind, param = '', askedBy = '', approvedBy = '', approvedAt = ''] = l.split('\t');
    return { id, kind, param, askedBy, approvedBy, approvedAt };
  });
}

// refusal(req, { ghAs, can, now }): why this request must not run, as an outcome word, or null.
function refusal(req, { ghAs, can, now = Date.now() }) {
  if (!/^[A-Za-z0-9-]{1,64}$/.test(req.id || '')) return 'refused';
  if (!KINDS.includes(req.kind) || !can.includes(req.kind)) return 'refused';
  if (paramRule(req.kind, req.param) !== req.param) return 'refused';
  if (!req.approvedBy || !req.approvedAt) return 'refused';
  const t = Date.parse(req.approvedAt);
  if (Number.isNaN(t) || now - t >= EXPIRE_MINUTES * 60000 || t - now > 5 * 60000) return 'refused';
  if (!ghAs || req.approvedBy.toLowerCase() !== ghAs.toLowerCase()) return 'refused-person';
  return null;
}

module.exports = { canonicalPlaces, workflowParam, KINDS, AROUND_KINDS, ELEVATED, WINDOWS_ONLY, PERMISSION_IDS, SCAN_FOLDERS, EXPIRE_MINUTES, paramRule, canKinds, stepFacts, parseLines, refusal };
