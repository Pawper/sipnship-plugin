'use strict';
// A paid provider's spending this month, counted on this computer from what its jobs reported (spec 044-model-providers,
// build step 1; #6292), and the one question asked before a paid job starts: does the month's spending plus the most one
// job may cost fit under the limit Maya set. Only that provider stops; Claude and local jobs carry on. The rule is the same
// as core's `mayUse` (a test holds the two equal on the same cases); nothing here sends a prompt, code or key anywhere.

const fs = require('fs');
const path = require('path');
const USUAL = require('./workflow-recommended.json').kinds;

const PAID = { nebius: 'Nebius', openrouter: 'OpenRouter' };
const MOST_ONE_JOB = 1;
const has = (o, k) => Object.prototype.hasOwnProperty.call(o, k);

/** The month a moment falls in on this computer, as 2026-12. */
const monthOf = (ms) => { const d = new Date(ms); return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}`; };

/** What Maya allowed, read from the one line of JSON the project keeps: { v: 1, paid: { nebius: { monthlyLimit: 20 } } }; undefined when it is not that. */
function readAllowed(line) {
  if (typeof line !== 'string' || !line || line.length > 2000) return undefined;
  let o;
  try { o = JSON.parse(line); } catch { return undefined; }
  if (!o || o.v !== 1 || !o.paid || typeof o.paid !== 'object' || Array.isArray(o.paid)) return undefined;
  const out = {};
  for (const [name, v] of Object.entries(o.paid)) {
    if (!has(PAID, name) || !v || typeof v !== 'object' || typeof v.monthlyLimit !== 'number') continue;
    out[name] = { monthlyLimit: v.monthlyLimit };
  }
  return out;
}

/** Every paid job's cost, by month and provider, kept in one small file. */
const readLedger = (file) => { try { const o = JSON.parse(fs.readFileSync(file, 'utf8')); return o && typeof o === 'object' && !Array.isArray(o) ? o : {}; } catch { return {}; } };

function spentThisMonth(file, provider, now) {
  const month = readLedger(file)[monthOf(now)];
  const n = month && has(month, provider) ? month[provider] : 0;
  return typeof n === 'number' && Number.isFinite(n) && n > 0 ? n : 0;
}

/** Adds one paid job's cost to the month; a job whose cost is not known counts as the most one job may cost. Local and Claude jobs add nothing. */
function recordSpend(file, provider, cost, now) {
  if (!has(PAID, provider)) return 0;
  const add = typeof cost === 'number' && Number.isFinite(cost) && cost >= 0 ? cost : MOST_ONE_JOB;
  const key = monthOf(now);
  const month = { ...(readLedger(file)[key] || {}) };
  month[provider] = Math.round(((typeof month[provider] === 'number' ? month[provider] : 0) + add) * 1e6) / 1e6;
  fs.mkdirSync(path.dirname(file), { recursive: true });
  fs.writeFileSync(file, JSON.stringify({ [key]: month }));
  return month[provider];
}

/** '' when this provider may take a job now, else the plain reason. Not paid: always allowed. */
function paidWhy(provider, allowed, spent) {
  if (!has(PAID, provider)) return '';
  const name = PAID[provider];
  const limit = has(allowed, provider) ? allowed[provider].monthlyLimit : undefined;
  if (typeof limit !== 'number' || !Number.isFinite(limit) || limit <= 0) return `${name} is not allowed yet`;
  if (!(spent + MOST_ONE_JOB <= limit)) return `this month's ${name} limit is reached`;
  return '';
}

const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);

/**
 * A saved copy as it reads with nothing allowed: a paid choice is skipped, the next one moves up, and the recommended setup,
 * which holds no paid model, fills what is left (core's `allowedWorkflow`, which a test holds equal). Undefined when the
 * line names no paid model, or is not a saved copy, so there is nothing to rewrite.
 */
function unpaidLine(line) {
  // Read here, not at the top: workflow-rules reads PAID from this file, so a top-level read would be a circle.
  const { workflowParam } = require('./workflow-rules.js');
  const canon = workflowParam(line);
  if (!canon) return undefined;
  const ok = (c) => !has(PAID, c.provider);
  const kinds = {};
  for (const [kind, k] of Object.entries(JSON.parse(canon).kinds)) {
    const left = [k.first, k.second, USUAL[kind].first, USUAL[kind].second].filter(ok);
    const first = left[0];
    const second = left.find((c) => !same(c, first));
    kinds[kind] = ok(k.first) && ok(k.second) ? k : first && second ? { first, second } : USUAL[kind];
  }
  const clean = JSON.stringify({ v: 1, kinds });
  return clean === canon ? undefined : clean;
}

const MOST_LIMIT = 10000;

/**
 * The line a request may carry, in the one canonical form the service makes (core's paidLine, which a test holds equal):
 * `{"v":1,"paid":{"nebius":{"monthlyLimit":20}}}`, providers in name order, each limit from the most one job may cost up to
 * the most that can be typed. An empty `paid` is a line too: nothing allowed. Anything else is undefined.
 */
function paidParam(line) {
  if (typeof line !== 'string' || !line || line.length > 2000) return undefined;
  let o;
  try { o = JSON.parse(line); } catch { return undefined; }
  if (!o || typeof o !== 'object' || Array.isArray(o) || o.v !== 1 || Object.keys(o).some((k) => k !== 'v' && k !== 'paid')) return undefined;
  if (!o.paid || typeof o.paid !== 'object' || Array.isArray(o.paid)) return undefined;
  const paid = {};
  for (const name of Object.keys(PAID).sort()) {
    if (!has(o.paid, name)) continue;
    const v = o.paid[name];
    if (!v || typeof v !== 'object' || Object.keys(v).some((k) => k !== 'monthlyLimit')) return undefined;
    if (typeof v.monthlyLimit !== 'number' || !(v.monthlyLimit >= MOST_ONE_JOB && v.monthlyLimit <= MOST_LIMIT)) return undefined;
    paid[name] = { monthlyLimit: v.monthlyLimit };
  }
  if (Object.keys(o.paid).some((k) => !has(paid, k))) return undefined;
  return JSON.stringify({ v: 1, paid });
}

module.exports = { PAID, MOST_ONE_JOB, monthOf, readAllowed, paidParam, spentThisMonth, recordSpend, paidWhy, unpaidLine };
