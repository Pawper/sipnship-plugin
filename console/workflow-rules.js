'use strict';
// The saved choice of who does each kind of work, as it is kept in the project (spec 039-agentic-workflows, #4277):
// one canonical line of JSON, the same the service makes (a test keeps the two equal, on the same fixtures). What may
// be kept is checked against the one list of models Settings offers, workflow-catalogue.json, a copy of core's
// WORKFLOW_CATALOGUE that a test holds equal; no model name is written here. The drive reads the line back through
// driveChoices, which names only what a Claude choice lets it set.

const CATALOGUE = require('./workflow-catalogue.json');
const { PAID } = require('./paid-month.js');

const PARAM_CAP = 3000;
const CHOICE_KEYS = ['harness', 'provider', 'model', 'effort', 'thinking'];
const isObject = (x) => !!x && typeof x === 'object' && !Array.isArray(x);
const find = (c) => CATALOGUE.models.find((m) => m.harness === c.harness && m.provider === c.provider && m.model === c.model);

function choiceOk(c) {
  if (!isObject(c) || Object.keys(c).some((k) => !CHOICE_KEYS.includes(k))) return false;
  if (typeof c.harness !== 'string' || typeof c.provider !== 'string' || typeof c.model !== 'string') return false;
  if (c.effort !== undefined && typeof c.effort !== 'string') return false;
  if (c.thinking !== undefined && typeof c.thinking !== 'boolean') return false;
  if (!CATALOGUE.harnesses.includes(c.harness)) return false;
  const m = find(c);
  if (!m) return false;
  if (c.effort !== undefined && !m.efforts.includes(c.effort)) return false;
  if (c.thinking !== undefined && m.thinking === 'none') return false;
  return true;
}

const sameChoice = (a, b) => a.harness === b.harness && a.provider === b.provider && a.model === b.model && a.effort === b.effort && a.thinking === b.thinking;

// A kind's whole list in the order it is tried: the first two places, then those after them (spec 044), up to four.
const LIST_MAX = 4;
const PLACES = ['first', 'second', 'third', 'fourth'];
const listOf = (k) => [k.first, k.second, ...(k.then || [])];
const settingOf = ([first, second, ...then]) => ({ first, second, ...(then.length ? { then } : {}) });

function out(c) {
  const o = { harness: c.harness, provider: c.provider, model: c.model };
  if (c.effort !== undefined) o.effort = c.effort;
  if (c.thinking !== undefined) o.thinking = c.thinking;
  return o;
}

// The whole workflow in its one canonical line, or undefined when it is not exactly that shape or not one SipNShip can run.
function workflowParam(s) {
  if (typeof s !== 'string' || !s || s.length > PARAM_CAP) return undefined;
  let o;
  try { o = JSON.parse(s); } catch { return undefined; }
  if (!isObject(o) || o.v !== 1 || !isObject(o.kinds) || Object.keys(o).some((k) => k !== 'v' && k !== 'kinds')) return undefined;
  const kinds = {};
  for (const kind of CATALOGUE.kinds) {
    const k = o.kinds[kind];
    if (!isObject(k) || Object.keys(k).some((n) => n !== 'first' && n !== 'second' && n !== 'then')) return undefined;
    if (k.then !== undefined && (!Array.isArray(k.then) || !k.then.length)) return undefined;
    const list = listOf(k);
    if (list.length > LIST_MAX || !list.every(choiceOk) || list.some((c, i) => list.slice(0, i).some((b) => sameChoice(b, c)))) return undefined;
    if (kind === 'large-change' && list.some((c) => c.harness === 'hermes')) return undefined;
    kinds[kind] = settingOf(list.map(out));
  }
  if (Object.keys(o.kinds).some((k) => !CATALOGUE.kinds.includes(k))) return undefined;
  return JSON.stringify({ v: 1, kinds });
}

// What the drive can act on: the first Claude choice of a kind, in the list's order, as its model and effort.
function claudeFor(kinds, kind) {
  return listOf(kinds[kind]).find((c) => c.harness === 'claude');
}

function driveChoices(line) {
  const canon = workflowParam(line);
  if (!canon) return undefined;
  const kinds = JSON.parse(canon).kinds;
  const round = claudeFor(kinds, 'coordinate');
  const dispatch = claudeFor(kinds, 'small-change');
  return { round: round ? round.model : '', roundEffort: (round && round.effort) || '', dispatch: dispatch ? dispatch.model : '', dispatchEffort: (dispatch && dispatch.effort) || '' };
}

// The first choice for a kind of work when it is Hermes, else undefined: the only case a Hermes round is started.
function hermesChoice(line, kind) {
  const canon = workflowParam(line);
  const k = canon && JSON.parse(canon).kinds[kind];
  return k && k.first.harness === 'hermes' ? k.first : undefined;
}

// The saved choice of a kind of work, anywhere on its list, that is a Hermes agent and is the very choice given; else
// undefined. A round started for a choice the saved workflow does not name is refused.
function hermesNamed(line, kind, given) {
  const canon = workflowParam(line);
  const k = canon && JSON.parse(canon).kinds[kind];
  if (!k || !given) return undefined;
  return listOf(k).find((c) => c.harness === 'hermes' && c.provider === given.provider && c.model === given.model && c.effort === given.effort && c.thinking === given.thinking);
}

// Maya's "Send to" on one issue (spec 037) is kept as a label on the issue, `send:claude` or `send:hermes`: only someone
// who can change the project can set it, and nothing in an issue's words can.
const SEND_PREFIX = 'send:';

/** The agent an issue was sent to, or undefined when it was sent to none, to one SipNShip cannot run, or to two. */
function sentTo(labels) {
  const to = (labels || []).map((l) => String(l).trim().toLowerCase()).filter((l) => l.startsWith(SEND_PREFIX)).map((l) => l.slice(SEND_PREFIX.length));
  return to.length === 1 && CATALOGUE.harnesses.includes(to[0]) ? to[0] : undefined;
}

// Core's recommended setup (a test keeps them equal), read only for an issue Maya sent on a project that saved nothing.
const claude = (model, effort, thinking) => ({ harness: 'claude', provider: 'anthropic', model, effort, thinking });
const LOCAL = { harness: 'hermes', provider: 'local', model: 'local' };
const USUAL = {
  coordinate: { first: LOCAL, second: claude('haiku', 'low', false) },
  'small-change': { first: claude('haiku', 'medium', true), second: claude('sonnet', 'medium', true) },
  'large-change': { first: claude('opus', 'high', true), second: claude('sonnet', 'high', true) },
  review: { first: claude('sonnet', 'medium', true), second: claude('opus', 'medium', true) },
  summarise: { first: claude('haiku', 'low', false), second: LOCAL },
};

/**
 * The workflow line one sent issue runs with: the agent it was sent to takes the first choice of its kind, and the choice
 * that was first takes over (or the second stays, when it is another one). The agent's choice is Maya's own for this kind,
 * then the recommended one, then its first model not billed by use; a paid choice she has not allowed is passed over. The
 * line is left as it is when that agent is already first, or has no choice for this kind.
 */
function sentLine(line, kind, harness, paidWhy = () => '') {
  const canon = workflowParam(line);
  const kinds = canon ? JSON.parse(canon).kinds : JSON.parse(JSON.stringify(USUAL));
  const setting = kinds[kind];
  if (!setting || setting.first.harness === harness) return line;
  const own = [...listOf(setting), USUAL[kind].first, USUAL[kind].second];
  const plain = CATALOGUE.models.filter((m) => !Object.prototype.hasOwnProperty.call(PAID, m.provider)).map((m) => ({ harness: m.harness, provider: m.provider, model: m.model }));
  const first = [...own, ...plain].find((c) => c.harness === harness && !paidWhy(c));
  if (!first) return line;
  const taken = setting.second.harness === first.harness && setting.second.model === first.model;
  const then = (setting.then || []).filter((c) => !(c.harness === first.harness && c.model === first.model));
  kinds[kind] = { first, second: taken ? setting.first : setting.second, ...(then.length ? { then } : {}) };
  return workflowParam(JSON.stringify({ v: 1, kinds })) || line;
}

/**
 * The program-start reading the session brief already makes, read into one word: 'busy' when a start now takes 30 ms or
 * more and over twice the machine's own quiet start, 'free' when both are numbers and it does not, and 'unknown' when
 * either cannot be read (no quiet reading yet, or a reading that is not a number).
 */
function machineReading(nowMs, quietMs) {
  const num = (x) => (typeof x === 'number' ? x : /^\d+$/.test(String(x ?? '')) ? Number(x) : NaN);
  const n = num(nowMs);
  const q = num(quietMs);
  if (!Number.isFinite(n) || !Number.isFinite(q)) return 'unknown';
  return n >= 30 && n > 2 * q ? 'busy' : 'free';
}

// Local limits (specs/045-local-models), the same rule as packages/core/src/local-models.ts busyLine: why a local job cannot
// start now, or '' when it can, and how long it waits before the second choice takes it.
const WAIT_BEFORE_SECOND_MS = 5 * 60 * 1000;
const SYSTEM_SPARE_GB = 4;
const PROCESSOR_BUSY_PERCENT = 90;
const CARD_MARGIN_GB = 0.5;
const OTHER_WORKING_PERCENT = 80;
const checksAre = (n) => `${n} ${n === 1 ? 'check is' : 'checks are'}`;
const roomFor = (cores) => Math.max(1, Math.floor(cores / 2));

/**
 * Local helpers at once, the same rule as core's helpersAtOnce, from the machine's own report (console/local-models.js):
 * the smallest of what the loaded models that fit can answer, the build room less the checks building, and what free
 * system memory holds. Undefined when the card could not be read: no answer, not zero.
 */
function localHelpers(report, checks) {
  const card = report && report.card;
  if (!card) return undefined;
  const models = report.models || [];
  const held = Math.max(0, card.usedGb - models.reduce((s, m) => s + (m.onCardGb || 0), 0));
  const room = Math.max(0, Math.round((card.totalGb - held - CARD_MARGIN_GB) * 100) / 100);
  // A loaded model counts only when its trial measured it to sit whole on the card; one not tried here is given no work.
  const fits = models.filter((m) => m.takesGb !== undefined && m.trial && m.trial.takesGb <= room && m.trial.onCardGb >= m.trial.takesGb);
  const byModels = fits.reduce((s, m) => s + Math.max(1, m.trial.helpersMeasured || 1), 0);
  const helperGb = Math.max(0, ...models.map((m) => (m.trial && m.trial.helperSystemGb) || 0));
  const bySystem = helperGb > 0 ? Math.floor((report.freeSystemGb - SYSTEM_SPARE_GB) / helperGb) : 0;
  return Math.max(0, Math.min(byModels, roomFor(report.cores || 1) - (Number(checks) || 0), bySystem));
}

/** Another program is working the card: it is busy while no local model is loaded that could be the one working it. */
const cardWorkedByAnother = (report) => Boolean(report.card) && !(report.models || []).some((m) => m.takesGb !== undefined) && (report.card.busyPercent || 0) >= OTHER_WORKING_PERCENT;

/** From this computer's reading ({ card, cores, checksBuilding, freeSystemGb, processorBusyPercent, helpersAtOnce, helpersWorking }). */
function localBusy(r) {
  if (!r) return '';
  if (r.card && r.card.otherWorking) return 'Another program is using the graphics card.';
  const checks = Number(r.checksBuilding) || 0;
  if (checks > 0 && roomFor(r.cores || 1) - checks <= 0) return `Waiting for room: ${checksAre(checks)} building on this computer.`;
  if (r.freeSystemGb < SYSTEM_SPARE_GB || r.processorBusyPercent > PROCESSOR_BUSY_PERCENT) return 'This computer is busy.';
  if (typeof r.helpersAtOnce === 'number' && r.helpersWorking > 0 && r.helpersWorking >= r.helpersAtOnce) return 'Waiting for room: a local helper is already working.';
  return '';
}

/**
 * Who takes a round of this kind of work, from the saved workflow: { who: 'first' | 'second' | 'third' | 'fourth' |
 * 'none', choice, hermes, why }, or null when the project saved nothing (a recommended setup counts for nothing: a hosted
 * model costs money, so starting one is the builder's choice). `hermes` says the choice is a Hermes agent. The list is read
 * from the top, and a later place takes the work when Claude is out of usage or the computer is busy. A busy computer
 * matters for a local model, which it would slow and be slowed by; a hosted one does not wait for it, because the model
 * work is elsewhere and a busy computer is the very reason a later place exists. A computer whose busyness cannot be read
 * starts no Hermes agent at all. `localFailed` says the local model already could not do this job (spec 044, rule 3).
 */
function turnFor(line, kind, { outOfUsage = false, machine = 'unknown', paidWhy = () => '', local, moveOff = '', localFailed = false } = {}) {
  const canon = workflowParam(line);
  const k = canon && JSON.parse(canon).kinds[kind];
  if (!k) return null;
  // Each choice is asked "can it work now, and if not why"; the first that can gets the job, so a choice that cannot work
  // is never returned. Claude works on a busy computer; a Hermes agent needs the busyness to be readable, and a local
  // one needs the computer free, since the model runs on it.
  const can = (c) => {
    if (c.harness === 'claude') return outOfUsage ? 'Claude is out of usage' : '';
    if (localFailed && c.provider === 'local') return 'the local model could not finish this job';
    // A paid provider takes a job only when Maya allowed it and this month's spending leaves room under her limit.
    const paid = paidWhy(c);
    if (paid) return paid;
    // A local job on a computer whose limits are read keeps to them: it waits for room, and goes to the next choice only after five minutes.
    if (local && c.provider === 'local') return local.busy || '';
    if (machine !== 'free' && machine !== 'busy') return 'how busy this computer is could not be read, so no Hermes agent was started';
    return machine === 'busy' && c.provider === 'local' ? 'this computer is busy and the model runs on it, so the job waits' : '';
  };
  const list = listOf(k);
  const answer = (i, why) => ({ who: PLACES[i], choice: list[i], hermes: list[i].harness === 'hermes', why });
  const blocked = list.map(can);
  const open = list.map((c, i) => i).filter((i) => !blocked[i]);
  // A busy computer sends Claude's work to a later choice, but only when one can take it.
  if (!blocked[0] && open.length > 1 && list[0].harness === 'claude' && machine === 'busy') return answer(open[1], 'this computer is busy');
  // The first choice is local and waiting for room: the job waits, nothing is retried, until five minutes have passed.
  if (local && local.busy && !localFailed && list[0].provider === 'local' && !(local.waitedMs >= WAIT_BEFORE_SECOND_MS)) return { who: 'none', choice: undefined, hermes: false, waiting: true, why: local.busy };
  // A switch rule (spec 044, rules 1 and 4) moves the job off Claude only when the row has Claude and another helper that
  // is not Claude and can take it now; a row that is Claude only, or whose other helpers cannot, stays where it was.
  if (moveOff && list.some((c) => c.harness === 'claude')) {
    const to = open.find((i) => list[i].harness !== 'claude');
    if (to !== undefined) return answer(to, moveOff);
  }
  if (open.length) return answer(open[0], open[0] === 0 ? 'first choice' : blocked[0]);
  return { who: 'none', choice: undefined, hermes: false, why: [...new Set(blocked)].join('; ') };
}

module.exports = { listOf, workflowParam, driveChoices, hermesChoice, hermesNamed, turnFor, machineReading, localBusy, localHelpers, cardWorkedByAnother, WAIT_BEFORE_SECOND_MS, sentTo, sentLine, SEND_PREFIX };
