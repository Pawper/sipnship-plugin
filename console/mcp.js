#!/usr/bin/env node
'use strict';
// The SipNShip tools as an MCP server, over stdio, so an agent reaches them
// with no manual step: the plugin's .mcp.json starts this file when the plugin
// is on. One JSON message per line in, one per line out.
//
// The server itself is the one in packages/mcp, built into
// mcp-server.generated.js by scripts/mcp/generate.mjs (one implementation, Node
// alone to run it). This file only brings what the plugin knows: the token this
// machine holds for the repository (never printed), the service address, a
// timeout on every read, and the current folder's repository when a call names
// none.

const tokens = require('./tokens');
const { base } = require('./brief-send');
const { remoteRepo } = require('./connect');
const server = require('./mcp-server.generated');
const waiting = require('./feedback-waiting');

const TOOLS = server.TOOLS;
const TOOL = TOOLS[0];
const timed = (u, i) => fetch(u, { ...i, signal: AbortSignal.timeout(15000) });

function context({ env = process.env, fetchFn = timed } = {}) {
  return {
    fetchFn,
    base: base(env),
    keepFeedback: (repo, feedback) => waiting.keep(repo, feedback, env),
    tokenFor: (repo) => {
      const entry = tokens.find(repo, env);
      return entry && entry.token;
    },
  };
}

async function handle(m, ctx = {}) {
  if (m && m.method === 'tools/call' && m.params && m.params.arguments && !String(m.params.arguments.repo || '').trim()) {
    const here = remoteRepo(ctx.cwd || process.cwd());
    if (here) m = { ...m, params: { ...m.params, arguments: { ...m.params.arguments, repo: here } } };
  }
  const c = context(ctx);
  const reply = await server.handle(m, c);
  // Feedback kept from an earlier try goes out once a tool is used again; never in the way of the answer.
  if (m && m.method === 'tools/call') sendWaiting(c, ctx).catch(() => {});
  return reply;
}

/** Sends what is kept, with the tokens this computer holds now. */
function sendWaiting(c, ctx = {}) {
  return waiting.send({ fetchFn: c.fetchFn, base: c.base, tokenFor: c.tokenFor, env: ctx.env || process.env });
}

function serve(input, output, ctx = {}) {
  const c = context(ctx);
  // A new session is the other moment kept feedback goes out.
  sendWaiting(c, ctx).catch(() => {});
  return server.serve(input, output, c);
}

module.exports = { handle, serve, TOOL, TOOLS };

if (require.main === module) serve(process.stdin, process.stdout).catch(() => { process.exitCode = 1; });
