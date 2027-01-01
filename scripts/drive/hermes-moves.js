'use strict';
// When a Hermes turn moves a job along its row's list (specs/044-model-providers, rules 2 and 3), used by hermes-turn.js:
// a hosted provider that refused for its limit is left alone for a while, and a job the local model failed goes on.

const fs = require('fs');
const path = require('path');
const { workflowParam, listOf } = require('../../console/workflow-rules.js');
const { HOUR } = require('../../console/usage-words.js');
const paidMonth = require('../../console/paid-month.js');

const scratch = (root, name) => path.join(root, '.scratch', 'drive', name);
const readJson = (file) => { try { return JSON.parse(fs.readFileSync(file, 'utf8')); } catch { return null; } };
const writeJson = (file, value) => { fs.mkdirSync(path.dirname(file), { recursive: true }); fs.writeFileSync(file, JSON.stringify(value)); };

/**
 * A hosted provider that refused a job for its limit is not asked again until the time it gave, an hour at most, and an hour
 * when it gave none (spec 044, rule 2 and "Switching back").
 */
const limitsFile = (root) => scratch(root, 'provider-limits.json');
const heldUntil = (root, provider, now) => { const at = (readJson(limitsFile(root)) || {})[provider]; return typeof at === 'number' && at > now && at <= now + HOUR ? at : 0; };
function holdLimit(root, provider, resetsAt, now) {
  const until = typeof resetsAt === 'number' && resetsAt > now ? Math.min(resetsAt, now + HOUR) : now + HOUR;
  writeJson(limitsFile(root), { ...(readJson(limitsFile(root)) || {}), [provider]: until });
  return until;
}
const providerName = (provider) => paidMonth.PAID[provider] || 'The provider';

/**
 * Whether the choice that ran is the local model with an entry after it that could take the job: a Claude one, or a Hermes one
 * that is not off, over its limit or held. With none, the job stays as a failed or unready local job always has.
 */
function hasNext(line, kind, choice, paidWhy) {
  const canon = workflowParam(line);
  if (!canon || choice.provider !== 'local') return false;
  const list = listOf(JSON.parse(canon).kinds[kind]);
  const at = list.findIndex((c) => c.provider === 'local');
  return at >= 0 && list.slice(at + 1).some((c) => c.harness === 'claude' || !paidWhy(c));
}

module.exports = { heldUntil, holdLimit, providerName, hasNext };
