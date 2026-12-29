'use strict';
// This computer's graphics card, memory and local models, sent to SipNShip so the machines reading can say what
// fits (specs/045-local-models). No model is asked: the card's own tool (nvidia-smi), the operating system, and
// the local model server on this computer's own address. Only figures and model names are sent, as their own
// call, when they change and at most once a minute. A computer with no local model server sends nothing.

const fs = require('fs');
const os = require('os');
const path = require('path');
const { execFile } = require('child_process');
const tokens = require('./tokens');

const EVERY_MS = 60 * 1000;
const GB = 1024 ** 3;
// The drive looks again well within this, so an older note is from a drive that stopped, and is not sent.
const WAITING_FRESH_MS = 30 * 60 * 1000;
const SERVER = 'http://127.0.0.1:11434';
const LOCAL = new Set(['127.0.0.1', 'localhost', '[::1]', '0.0.0.0']);

const half = (n) => Math.round(n * 2) / 2;
const tenth = (n) => Math.round(n * 10) / 10;

/** The model server's address: OLLAMA_HOST only when it names this computer, otherwise the usual one. */
function serverAddress(env = process.env) {
  const said = String(env.OLLAMA_HOST || '').trim();
  if (!said) return SERVER;
  try {
    const u = new URL(said.includes('://') ? said : `http://${said}`);
    if (!LOCAL.has(u.hostname)) return SERVER;
    return `http://${u.hostname === '0.0.0.0' ? '127.0.0.1' : u.hostname}:${u.port || 11434}`;
  } catch { return SERVER; }
}

function cardTool() {
  return new Promise((resolve) => {
    execFile('nvidia-smi', ['--query-gpu=name,memory.total,memory.used,utilization.gpu', '--format=csv,noheader,nounits'], { timeout: 2000, windowsHide: true }, (err, out) => resolve(err ? '' : String(out)));
  });
}

/** The first card nvidia-smi lists (memory in MiB), or undefined when it says nothing usable. */
function readCard(text) {
  const f = String(text || '').split('\n')[0].split(',').map((s) => s.trim());
  const total = Number(f[1]);
  const used = Number(f[2]);
  if (f.length < 4 || !f[0] || !(total > 0) || !(used >= 0)) return undefined;
  const busy = Number(f[3]);
  return { name: f[0], totalGb: tenth(total / 1024), usedGb: half(used / 1024), ...(Number.isFinite(busy) ? { busyPercent: Math.round(busy / 10) * 10 } : {}) };
}

/** The share of the processor in use between two counts of its time; undefined without a usable earlier one. */
function busyShare(before, now) {
  if (!before || !(now.at - before.at >= 30 * 1000) || now.at - before.at > 5 * 60 * 1000) return undefined;
  const total = now.total - before.total;
  return total > 0 ? Math.max(0, Math.min(100, Math.round((1 - (now.idle - before.idle) / total) * 10) * 10)) : undefined;
}

function processorTimes(cpus, at) {
  let idle = 0;
  let total = 0;
  for (const c of cpus) {
    idle += c.times.idle;
    total += Object.values(c.times).reduce((a, b) => a + b, 0);
  }
  return { at, idle, total };
}

async function ask(fetchFn, url) {
  try {
    const res = await fetchFn(url, { signal: AbortSignal.timeout(1000) });
    if (!res.ok) return undefined;
    const body = await res.json();
    return Array.isArray(body && body.models) ? body.models : undefined;
  } catch { return undefined; }
}

/** The installed models with what each loaded one takes; undefined when no local model server answers. */
async function readModels(fetchFn, address) {
  const installed = await ask(fetchFn, `${address}/api/tags`);
  if (!installed) return undefined;
  const loaded = (await ask(fetchFn, `${address}/api/ps`)) || [];
  return installed.slice(0, 50).flatMap((m) => {
    const name = m && (m.name || m.model);
    if (!name) return [];
    const on = loaded.find((l) => l && (l.name || l.model) === name);
    return [{ name: String(name), ...(m.digest ? { digest: String(m.digest) } : {}), ...(on && on.size > 0 ? { takesGb: tenth(on.size / GB), onCardGb: tenth((on.size_vram || 0) / GB) } : {}) }];
  });
}

/** The saved trial results (the trial script's record), or none. */
function recordOf(env) {
  try { return (JSON.parse(fs.readFileSync(path.join(tokens.home(env), 'models.json'), 'utf8')) || {}).models || {}; } catch { return {}; }
}

/**
 * A model's trial, as the report carries it: only pass or fail for each run and what it took. It holds only while the
 * model's file is the one tried (its digest) and, where both are known, the context it is served with; otherwise the
 * model reads "Not tried here yet" again.
 */
function trialOf(saved, now) {
  if (!saved || !Array.isArray(saved.jobs) || !saved.jobs.length) return undefined;
  const { takesGb, onCardGb, helperSystemGb } = saved;
  if (![takesGb, onCardGb, helperSystemGb].every((n) => typeof n === 'number' && n >= 0)) return undefined;
  if (saved.digest && now.digest !== saved.digest) return undefined;
  if (saved.context && now.context && now.context !== saved.context) return undefined;
  const jobs = saved.jobs.filter((j) => j && typeof j.job === 'string' && typeof j.thinking === 'boolean' && Array.isArray(j.runs)).map((j) => ({ job: j.job, thinking: j.thinking, runs: j.runs.filter((r) => typeof r === 'boolean').slice(-3) }));
  return jobs.length ? { takesGb, onCardGb, helperSystemGb, jobs } : undefined;
}

/** The job this project's drive holds for room ({ title, why }), from its note; none when there is no fresh one. */
function waitingOf(root, now) {
  if (!root) return undefined;
  try {
    const w = JSON.parse(fs.readFileSync(path.join(root, '.scratch', 'drive', 'local-waiting.json'), 'utf8'));
    return w && w.title && w.why && now - w.at < WAITING_FRESH_MS ? { title: String(w.title), why: String(w.why) } : undefined;
  } catch { return undefined; }
}

const secondFile = (root) => path.join(root, '.scratch', 'drive', 'local-second-now.json');

/** The builder's "Use the second choice now": noted for the drive's next look, only while a job is waiting here. */
function askSecond(root, now) {
  if (!waitingOf(root, now)) return false;
  try { fs.writeFileSync(secondFile(root), JSON.stringify({ at: now })); return true; } catch { return false; }
}

/** Whether that press is still to be answered. Reading it takes it, so it moves one wait and no later one. */
function takeSecond(root, now) {
  try {
    const { at } = JSON.parse(fs.readFileSync(secondFile(root), 'utf8'));
    fs.unlinkSync(secondFile(root));
    return now - at < WAITING_FRESH_MS;
  } catch { return false; }
}

/** The report to send, or undefined when this computer runs no local model server. */
async function read({ env = process.env, fetchFn = (u, i) => fetch(u, i), tool = cardTool, system = os, platform = process.platform, arch = process.arch, busy, root, now = Date.now() } = {}) {
  const found = await readModels(fetchFn, serverAddress(env));
  if (!found) return undefined;
  const record = recordOf(env);
  const models = found.map(({ digest, ...m }) => {
    const trial = trialOf(record[m.name], { digest });
    return trial ? { ...m, trial } : m;
  });
  const cpus = system.cpus();
  const total = system.totalmem() / GB;
  const free = system.freemem() / GB;
  // Where the card and the processor share one memory, that memory is the card.
  const card = platform === 'darwin' && arch === 'arm64' ? { name: cpus[0] ? cpus[0].model : 'Shared memory', totalGb: tenth(total), usedGb: half(total - free) } : readCard(await tool());
  const waiting = waitingOf(root, now);
  return { ...(waiting ? { waiting } : {}), ...(card ? { card } : {}), cores: cpus.length, freeSystemGb: half(free), ...(busy === undefined ? {} : { processorBusyPercent: busy }), models };
}

function stateFile(env, repoId) {
  return path.join(tokens.home(env), 'local-models', `${repoId}.json`);
}
function recall(env, repoId) {
  try { return JSON.parse(fs.readFileSync(stateFile(env, repoId), 'utf8')) || {}; } catch { return {}; }
}
function remember(env, repoId, state) {
  try {
    fs.mkdirSync(path.dirname(stateFile(env, repoId)), { recursive: true });
    fs.writeFileSync(stateFile(env, repoId), JSON.stringify(state));
  } catch { /* never stops the session */ }
}

/**
 * Read and send for one repository (by its id or owner/name): nothing without a token, within a minute of the
 * last look, or when nothing changed. Answers what happened and never throws.
 */
async function report({ env = process.env, repo, repoId, root, fetchFn = (u, i) => fetch(u, i), now = Date.now(), tool, system = os, platform, arch } = {}) {
  try {
    const entry = tokens.find(String(repoId || repo || ''), env);
    if (!entry || !tokens.looksLikeToken(entry.token)) return 'not connected';
    const state = recall(env, entry.repoId);
    if (state.at && now - state.at < EVERY_MS && now >= state.at) return 'too soon';
    const times = processorTimes(system.cpus(), now);
    // The minute is claimed before the slow reads, so two callers never send at once.
    remember(env, entry.repoId, { ...state, at: now, times });
    const body = await read({ env, fetchFn, tool, system, platform, arch, root, now, busy: busyShare(state.times, times) });
    if (!body) return 'no local model server';
    const text = JSON.stringify(body);
    if (text === state.sent) return 'unchanged';
    const res = await fetchFn(`${require('./brief-send').base(env)}/v1/repos/${entry.repoId}/local-models`, { method: 'POST', headers: { 'content-type': 'application/json', authorization: `Bearer ${entry.token}` }, body: text, signal: AbortSignal.timeout(3000) });
    if (!res || !res.ok) return 'not taken';
    remember(env, entry.repoId, { at: now, times, sent: text });
    return 'sent';
  } catch { return 'failed'; }
}

module.exports = { report, read, askSecond, takeSecond, readCard, serverAddress, busyShare, EVERY_MS };
