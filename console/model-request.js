'use strict';
// The presses of the Local models part (specs/045-local-models): download one model or remove one, on the builder's
// press for that model and only to the local model server on this computer's own address; and send the job waiting
// for room to its second choice. The model's name was checked by request-rules; no output from the server is passed on.

const fs = require('fs');
const os = require('os');
const path = require('path');
const { execFile } = require('child_process');
const tokens = require('./tokens');
const { serverAddress, askSecond } = require('./local-models');

const PULL_WAIT_MS = 30 * 60 * 1000;
const REMOVE_WAIT_MS = 60 * 1000;

async function call(ctx, method, route, model, ms) {
  const fetchFn = ctx.fetch || fetch;
  try {
    const res = await fetchFn(`${serverAddress(ctx.env || process.env)}${route}`, {
      method,
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify(method === 'POST' ? { model, stream: false } : { model }),
      signal: AbortSignal.timeout(ms),
    });
    return res.ok;
  } catch { return false; }
}

async function installModel(ctx, model) {
  await ctx.step('running');
  return { outcome: (await call(ctx, 'POST', '/api/pull', model, PULL_WAIT_MS)) ? 'done' : 'failed', facts: {} };
}

async function removeModel(ctx, model) {
  await ctx.step('running');
  return { outcome: (await call(ctx, 'DELETE', '/api/delete', model, REMOVE_WAIT_MS)) ? 'done' : 'failed', facts: {} };
}

/** Failed when no job is waiting for room here any more, so a later job keeps its own five minutes. */
async function useSecondChoice(ctx) {
  await ctx.step('running');
  return { outcome: askSecond(ctx.root, ctx.now ? ctx.now() : Date.now()) ? 'done' : 'failed', facts: {} };
}

const TRIAL_WAIT_MS = 2 * 60 * 60 * 1000;
const trialScript = path.join(__dirname, '..', 'scripts', 'drive', 'model-trial.sh');
const trialAgent = path.join(__dirname, '..', 'scripts', 'drive', 'model-trial-agent.js');
const slash = (p) => p.replace(/\\/g, '/');

/** Runs the trial script to its end, never throwing; what it printed is not passed on. */
function runTrial(args, env) {
  return new Promise((resolve) => {
    execFile('sh', args, { env, timeout: TRIAL_WAIT_MS, windowsHide: true, maxBuffer: 1024 * 1024 }, (error) => resolve(!error || typeof error.code === 'number'));
  });
}

/**
 * "Try it" and "Try again": the three jobs, with and without thinking, three runs each, on the model named, in empty folders with
 * no GitHub sign-in (model-trial.sh). Never while the computer is busy. Done when the trial left its result for the model, whatever
 * the runs said (a model that fails a job is a result); failed when it did not run or left nothing.
 */
async function tryModel(ctx, model) {
  await ctx.step('running');
  const env = ctx.env || process.env;
  const now = ctx.now ? ctx.now() : Date.now();
  const busy = ctx.busy ? await ctx.busy() : await busyNow(env);
  if (busy) return { outcome: 'failed', facts: {} };
  const file = path.join(tokens.home(env), 'models.json');
  const args = [slash(trialScript), '--jobs', '--save', slash(file), '--run', `node "${slash(trialAgent)}"`, model];
  const ran = await (ctx.runTrial || runTrial)(args, { ...env, SIPNSHIP_TRIAL_HOME: os.homedir() });
  return { outcome: ran && triedSince(file, model, now) ? 'done' : 'failed', facts: {} };
}

/** Whether the trial saved a result for this model since the press. */
function triedSince(file, model, since) {
  try { const saved = ((JSON.parse(fs.readFileSync(file, 'utf8')) || {}).models || {})[model]; return Boolean(saved && saved.at >= since); } catch { return false; }
}

/** Why the computer cannot be given a trial now, by the same rule as a local job; empty when it can. */
async function busyNow(env) {
  const local = require('./local-models');
  const rules = require('./workflow-rules');
  const r = await local.read({ env });
  if (!r) return 'no local model server';
  return rules.localBusy({ card: r.card && { otherWorking: rules.cardWorkedByAnother(r) }, cores: r.cores, freeSystemGb: r.freeSystemGb, processorBusyPercent: r.processorBusyPercent });
}

module.exports = { installModel, removeModel, useSecondChoice, tryModel, triedSince };
