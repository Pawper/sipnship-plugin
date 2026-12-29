'use strict';
// The presses of the Local models part (specs/045-local-models): download one model or remove one, on the builder's
// press for that model and only to the local model server on this computer's own address; and send the job waiting
// for room to its second choice. The model's name was checked by request-rules; no output from the server is passed on.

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

module.exports = { installModel, removeModel, useSecondChoice };
