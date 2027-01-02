'use strict';
// The keys page's two steps that leave this computer (specs/049-secrets-once): "set at the hosting service" and
// "set for the checks". Each hands a value to the host's or GitHub's own tool on standard input, never on a command
// line. Nothing a tool prints is shown or kept. The tools are the ones installed on this computer, never a copy in
// the project, and the places are this project's own: its folder and its repository.

const fs = require('fs');
const path = require('path');
const { execFileSync } = require('./child');
const { remoteRepo } = require('./connect');
const { hostOf } = require('./deploy-key');

const HOSTS = { vercel: { label: 'Vercel', tool: 'vercel', keyEnv: 'VERCEL_TOKEN' }, cloudflare: { label: 'Cloudflare', tool: 'wrangler', keyEnv: 'CLOUDFLARE_API_TOKEN' } };
const TOOL_MS = 2 * 60 * 1000;

const inside = (root, p) => { const r = path.relative(root, p); return r === '' || (!r.startsWith('..') && !path.isAbsolute(r)); };
const real = (p) => { try { return fs.realpathSync(p); } catch { return path.resolve(p); } };

/** The full path of an installed tool, from PATH, leaving out anything inside the project's folder. */
function findTool(name, root, env = process.env) {
  const ends = process.platform === 'win32' ? ['.exe', '.cmd', '.bat'] : [''];
  for (const dir of String(env.PATH || env.Path || '').split(path.delimiter)) {
    if (!dir || !path.isAbsolute(dir)) continue;
    for (const end of ends) {
      const file = path.join(dir, name + end);
      try { if (!fs.statSync(file).isFile()) continue; } catch { continue; }
      if (!inside(real(root), real(file)) && !inside(path.resolve(root), file)) return file;
    }
  }
  return undefined;
}

/**
 * Runs an installed tool. `args` are fixed words and names already checked, never a value; a value goes in `input`.
 * Returns { ok, text }: text only when `read` asks for it, which no run with a value does.
 */
function runTool(file, args, { cwd, input, env, read } = {}) {
  const shell = /\.(cmd|bat)$/i.test(file);
  const options = { cwd, input, env: { ...env, NoDefaultCurrentDirectoryInExePath: '1' }, encoding: 'utf8', timeout: TOOL_MS, stdio: ['pipe', read ? 'pipe' : 'ignore', read ? 'pipe' : 'ignore'] };
  try {
    const text = shell ? execFileSync([`"${file}"`, ...args].join(' '), { ...options, shell: true }) : execFileSync(file, args, options);
    return { ok: true, text: String(text || '') };
  } catch (e) {
    return { ok: false, text: read ? `${e.stdout || ''}${e.stderr || ''}` : '' };
  }
}

/** The environment the tools get: the builder's own, without anything that would aim them at another project. */
function toolEnv(env = process.env) {
  const out = { ...env };
  for (const k of ['VERCEL_ORG_ID', 'VERCEL_PROJECT_ID', 'GH_REPO', 'CLOUDFLARE_ENV']) delete out[k];
  return out;
}

/** The folders a Cloudflare project deploys from: deploy.json's workers, else the root; each one inside the project. */
function workerFolders(root) {
  let listed;
  try { listed = JSON.parse(fs.readFileSync(path.join(root, '.claude', 'deploy.json'), 'utf8')).workers; } catch { /* the root */ }
  const folders = Array.isArray(listed) && listed.length ? listed : ['.'];
  const found = folders.filter((f) => typeof f === 'string' && inside(root, path.resolve(root, f))).map((f) => path.resolve(root, f));
  const configured = (dir) => ['wrangler.toml', 'wrangler.json', 'wrangler.jsonc'].some((n) => fs.existsSync(path.join(dir, n)));
  return found.length === folders.length && found.every(configured) ? found : undefined;
}

/**
 * What the steps asked for need, checked before anything is changed. Returns { problem } in plain words, or
 * { host, checks, needsHostKey }.
 */
function prepare(root, uses, { env = process.env, run = runTool, find = findTool } = {}) {
  const ready = { needsHostKey: false };
  if (uses.has('host')) {
    const target = hostOf(root);
    const h = HOSTS[target];
    if (!h) return { problem: "This project's hosting service is not one this page can set yet (Vercel and Cloudflare are)." };
    const file = find(h.tool, root, env);
    if (!file) return { problem: `${h.label}'s own tool (${h.tool}) is not installed on this computer, so this page cannot set a value there.` };
    let folders = [root];
    if (target === 'vercel' && !fs.existsSync(path.join(root, '.vercel', 'project.json'))) return { problem: 'This project folder is not linked to a Vercel project yet, so there is nowhere to set the value. Ask your agent to link it.' };
    if (target === 'cloudflare') folders = workerFolders(root);
    if (!folders) return { problem: 'No Cloudflare worker settings were found in this project, so there is nowhere to set the value.' };
    // Vercel signed out would otherwise start a sign-in of its own and wait on it.
    const who = run(file, target === 'vercel' ? ['whoami', '--non-interactive'] : ['whoami'], { cwd: folders[0], env: toolEnv(env), read: true });
    ready.needsHostKey = !who.ok || /not authenticated|not logged in/i.test(who.text);
    ready.host = { target, ...h, file, folders };
  }
  if (uses.has('checks')) {
    const repo = remoteRepo(root);
    if (!repo || !/^[A-Za-z0-9_.-]+\/[A-Za-z0-9_.-]+$/.test(repo)) return { problem: 'This project has no GitHub repository to set a secret on.' };
    const file = find('gh', root, env);
    if (!file) return { problem: "GitHub's own tool (gh) is not installed on this computer, so this page cannot set a secret for the checks." };
    if (!run(file, ['auth', 'status'], { cwd: root, env: toolEnv(env) }).ok) return { problem: "GitHub's tool is not signed in on this computer, so this page cannot set a secret for the checks. Ask your agent to help you sign in, then open this page again." };
    ready.checks = { repo, file };
  }
  return ready;
}

/** Sets one name at the hosting service. The hosting key, where one was pasted, reaches only this tool, unsaved. */
function setAtHost(ready, name, value, { env = process.env, run = runTool, hostKey } = {}) {
  const h = ready.host;
  const its = toolEnv(env);
  if (hostKey) its[h.keyEnv] = hostKey;
  const args = h.target === 'vercel' ? ['env', 'add', name, 'production', '--force', '--yes'] : ['secret', 'put', name];
  return h.folders.every((cwd) => run(h.file, args, { cwd, input: value, env: its }).ok);
}

/** Sets one name as a secret on this project's repository, with the builder's own sign-in. */
function setForChecks(ready, root, name, value, { env = process.env, run = runTool } = {}) {
  return run(ready.checks.file, ['secret', 'set', name, '--repo', ready.checks.repo], { cwd: root, input: value, env: toolEnv(env) }).ok;
}

module.exports = { HOSTS, findTool, runTool, toolEnv, workerFolders, prepare, setAtHost, setForChecks };
