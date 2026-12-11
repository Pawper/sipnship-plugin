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

module.exports = { workflowParam, driveChoices, hermesChoice };
