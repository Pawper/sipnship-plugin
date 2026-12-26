'use strict';
// The saved choice of who does each kind of work, as it is kept in the project (spec 039-agentic-workflows, #4277):
// one canonical line of JSON, the same the service makes (a test keeps the two equal, on the same fixtures). What may
// be kept is checked against the one list of models Settings offers, workflow-catalogue.json, a copy of core's
// WORKFLOW_CATALOGUE that a test holds equal; no model name is written here. The drive reads the line back through
// driveChoices, which names only what a Claude choice lets it set.

const CATALOGUE = require('./workflow-catalogue.json');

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
    if (!isObject(k) || Object.keys(k).some((n) => n !== 'first' && n !== 'second')) return undefined;
    if (!choiceOk(k.first) || !choiceOk(k.second) || sameChoice(k.first, k.second)) return undefined;
    if (kind === 'large-change' && (k.first.harness === 'hermes' || k.second.harness === 'hermes')) return undefined;
    kinds[kind] = { first: out(k.first), second: out(k.second) };
  }
  if (Object.keys(o.kinds).some((k) => !CATALOGUE.kinds.includes(k))) return undefined;
  return JSON.stringify({ v: 1, kinds });
}

// What the drive can act on: the first Claude choice of a kind, first before second, as its model and effort.
function claudeFor(kinds, kind) {
  const k = kinds[kind];
  return [k.first, k.second].find((c) => c.harness === 'claude');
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

// The saved choice of a kind of work, first or second, that is a Hermes agent and is the very choice given; else
// undefined. A round started for a choice the saved workflow does not name is refused.
function hermesNamed(line, kind, given) {
  const canon = workflowParam(line);
  const k = canon && JSON.parse(canon).kinds[kind];
  if (!k || !given) return undefined;
  return [k.first, k.second].find((c) => c.harness === 'hermes' && c.provider === given.provider && c.model === given.model && c.effort === given.effort && c.thinking === given.thinking);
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

/**
 * Who takes a round of this kind of work, from the saved workflow: { who: 'first' | 'second' | 'none', choice, hermes,
 * why }, or null when the project saved nothing (a recommended setup counts for nothing: a hosted model costs money, so
 * starting one is the builder's choice). `hermes` says the choice is a Hermes agent. The second takes the work when
 * Claude is out of usage or the computer is busy. A busy computer matters for a local model, which it would slow and be
 * slowed by; a hosted one does not wait for it, because the model work is elsewhere and a busy computer is the very
 * reason the second choice exists. A computer whose busyness cannot be read starts no Hermes agent at all.
 */
function turnFor(line, kind, { outOfUsage = false, machine = 'unknown', paidWhy = () => '' } = {}) {
  const canon = workflowParam(line);
  const k = canon && JSON.parse(canon).kinds[kind];
  if (!k) return null;
  // Each choice is asked "can it work now, and if not why"; the first that can gets the job, so a choice that cannot work
  // is never returned. Claude works on a busy computer; a Hermes agent needs the busyness to be readable, and a local
  // one needs the computer free, since the model runs on it.
  const can = (c) => {
    if (c.harness === 'claude') return outOfUsage ? 'Claude is out of usage' : '';
    // A paid provider takes a job only when Maya allowed it and this month's spending leaves room under her limit.
    const paid = paidWhy(c);
    if (paid) return paid;
    if (machine !== 'free' && machine !== 'busy') return 'how busy this computer is could not be read, so no Hermes agent was started';
    return machine === 'busy' && c.provider === 'local' ? 'this computer is busy and the model runs on it, so the job waits' : '';
  };
  const answer = (who, why) => ({ who, choice: k[who], hermes: k[who].harness === 'hermes', why });
  const blocked = { first: can(k.first), second: can(k.second) };
  // A busy computer sends Claude's work to the second choice, but only when the second can take it.
  if (!blocked.first && !blocked.second && k.first.harness === 'claude' && machine === 'busy') return answer('second', 'this computer is busy');
  if (!blocked.first) return answer('first', 'first choice');
  if (!blocked.second) return answer('second', blocked.first);
  return { who: 'none', choice: undefined, hermes: false, why: `${blocked.first}; ${blocked.second}` };
}

module.exports = { workflowParam, driveChoices, hermesChoice, hermesNamed, turnFor, machineReading };
