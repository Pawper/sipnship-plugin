#!/usr/bin/env node
// A job of a workflow, run here as GitHub would run it for a pull request, so
// a run the runner line starts by dispatch (scripts/ci/dispatched-run.sh, on
// one machine) carries the same jobs, with the same steps, as the change's
// own run on a push would have (spec 009, "How GitHub runs only what we
// send"). It reads the workflow itself, so a project's own app job, build and
// screens are run as that project wrote them, never as a copy kept here.
//
//   node job-run.mjs run WORKFLOW JOB   runs the job's steps in order, in the
//       current folder: each step's "if", env, working-directory, shell, id
//       and outputs as GitHub reads them. A "uses" step is taken only when
//       it is the checkout (the run already stands on the change) or the
//       upload of images; any other "uses" step, a matrix or a container is
//       something this run cannot do, and the job is not run. With
//       JOB_OUTPUTS set, the job's own outputs go there, one NAME=VALUE a line.
//       Exit 0 every step passed, 1 one failed, 2 it could not be run here.
//   node job-run.mjs parts WORKFLOW     the jobs a pull request's own run of
//       this change holds: "needed ID" for each whose "if" holds (checks,
//       tests and the others; classify, "CI passed" and the dispatched job
//       are the run itself and never listed), and "known ID" for each job
//       a dispatch may name. Exit 2 when a needed job reads another job's
//       results this run cannot stand in for, or an "if" cannot be read.
//   node job-run.mjs eval EXPRESSION    prints its value (for tests).
//   node job-run.mjs shell SHELL [OS]   prints the shell a step with that shell runs in on OS (for tests).
//
// The change: JOB_PR, JOB_SHA (the merge), JOB_HEAD_REF, JOB_BASE_REF,
// JOB_LABELS (comma separated), JOB_PR_BODY (the pull request's text); what classify said: JOB_CLASSES, JOB_FULL,
// JOB_PARTS. JOB_SECRETS and JOB_VARS: the repository's secrets and
// variables as JSON; a step sees a secret only where its workflow names it,
// and the switch of the runner line reads as off, since the run carried is
// the one with the switch off. JOB_SHELL, when set, is every run step's shell
// (tests). Never fails on input it cannot read: it says so and exits 2. How
// it reads the workflow and its expressions is in job-run-read.mjs beside it.
import { readFileSync, writeFileSync, existsSync, mkdtempSync, rmSync } from 'node:fs';
import { Cannot, parseYaml, evaluate, interp, holds, str, truthy, lower, prop, FROM_ENV } from './job-run-read.mjs';
import { spawnSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { join, resolve, delimiter } from 'node:path';

// ---- the change, as the pull request's own run sees it.
function json(s) { if (!s) return {}; try { const v = JSON.parse(s); return v && typeof v === 'object' ? v : {}; } catch { return {}; } }
export function context(env = process.env) {
  const pr = env.JOB_PR ? Number(env.JOB_PR) : null;
  const labels = (env.JOB_LABELS || '').split(',').map((x) => x.trim()).filter(Boolean).map((name) => ({ name }));
  const repo = env.GH_REPO || env.GITHUB_REPOSITORY || '';
  const github = {
    event_name: 'pull_request', sha: env.JOB_SHA || '', head_ref: env.JOB_HEAD_REF || '', base_ref: env.JOB_BASE_REF || '',
    ref: pr ? `refs/pull/${pr}/merge` : '', repository: repo, repository_owner: repo.split('/')[0] || '',
    token: env.GH_TOKEN || env.GITHUB_TOKEN || '', server_url: env.GITHUB_SERVER_URL || 'https://github.com',
    run_id: env.GITHUB_RUN_ID || '', run_attempt: env.GITHUB_RUN_ATTEMPT || '1', workspace: process.cwd(), job: env.GITHUB_JOB || '',
    event: { number: pr, pull_request: { number: pr, labels, body: env.JOB_PR_BODY || '', head: { ref: env.JOB_HEAD_REF || '' }, base: { ref: env.JOB_BASE_REF || '' } }, repository: { default_branch: env.JOB_BASE_REF || '' } },
  };
  const vars = json(env.JOB_VARS);
  for (const k of Object.keys(vars)) if (lower(k) === 'ci_line') vars[k] = '';
  const secrets = json(env.JOB_SECRETS);
  if (prop(secrets, 'GITHUB_TOKEN') === null) secrets.GITHUB_TOKEN = github.token;
  secrets[FROM_ENV] = true;
  const classify = { result: 'success', outputs: { classes: env.JOB_CLASSES || '', full: env.JOB_FULL || '', parts: env.JOB_PARTS || '', win_parts: env.JOB_PARTS || '', linux_parts: '[]' } };
  return {
    github, vars, secrets, inputs: {}, steps: {}, env: {}, job: { status: 'success' }, status: 'success', root: process.cwd(),
    needs: { classify, checks: { result: 'success', outputs: {} } },
    runner: { temp: env.RUNNER_TEMP || tmpdir(), os: env.RUNNER_OS || '', arch: env.RUNNER_ARCH || '', name: env.RUNNER_NAME || '', environment: env.RUNNER_ENVIRONMENT || 'self-hosted' },
  };
}

// The jobs that are the dispatched run itself, never one of its parts.
const OWN = ['classify', 'ci-passed', 'dispatched'];
export function parts(wf, ctx) {
  const out = [];
  for (const [id, job] of Object.entries(wf.jobs || {})) {
    if (OWN.includes(id) || !job || typeof job !== 'object') continue;
    const need = holds(job.if, { ...ctx, steps: {} });
    const ownRun = job.if === undefined || /github\.event_name\s*==\s*'pull_request'/.test(str(job.if));
    if (need) {
      const reads = [].concat(job.needs || []).filter((n) => !['classify', 'checks', 'gate'].includes(n));
      if (reads.length && id !== 'tests' && id !== 'checks') throw new Cannot(`the "${id}" job waits on ${reads.join(', ')}, which a dispatched run cannot stand in for`);
      out.push(`needed ${id}`);
    }
    if ((need || ownRun) && id !== 'checks' && id !== 'tests') out.push(`known ${id}`);
  }
  return out;
}

// resolveShell SHELL CTX: the shell a step runs in. A job may write its shell as an expression (the quick checks and the
// app build choose a Linux machine's by what classify said), which is read here as on GitHub; a Windows path to bash on a
// machine that is not Windows is that machine's own bash, so a part placed on a Linux machine runs as the change's own
// Linux run does (spec 009, "The line uses every kind of machine").
export function resolveShell(shell, ctx, platform = process.platform) {
  let s = String(shell);
  if (s.includes('${{')) s = String(interp(s, ctx));
  s = s.trim();
  if (platform !== 'win32' && /^[A-Za-z]:[\\/]/.test(s)) s = s.replace(/^\S+/, 'bash');
  return s;
}

function shellCommand(shell, file) {
  const s = String(shell).trim();
  if (s === 'bash') return ['bash', ['--noprofile', '--norc', '-eo', 'pipefail', file]];
  if (s === 'sh') return ['sh', ['-e', file]];
  const words = s.split(/\s+/);
  if (!/(^|[\\/])(bash|sh)(\.exe)?$/i.test(words[0]) || !s.includes('{0}')) throw new Cannot(`the shell "${s}" is not one this run uses`);
  return [words[0], words.slice(1).map((w) => w.replace('{0}', file))];
}
function readPairs(file) {
  const out = {};
  if (!existsSync(file)) return out;
  const ls = readFileSync(file, 'utf8').replace(/\r/g, '').split('\n');
  for (let i = 0; i < ls.length; i++) {
    const h = /^([^=<]+)<<(.+)$/.exec(ls[i]);
    if (h) { const body = []; i++; while (i < ls.length && ls[i] !== h[2]) body.push(ls[i++]); out[h[1]] = body.join('\n'); continue; }
    const e = ls[i].indexOf('=');
    if (e > 0) out[ls[i].slice(0, e)] = ls[i].slice(e + 1);
  }
  return out;
}
const say = (s) => process.stderr.write(`job-run: ${s}\n`);
const ALLOWED_USES = /^actions\/(checkout|upload-artifact)@/;

export function runJob(wf, id, ctx) {
  const job = wf.jobs && wf.jobs[id];
  if (!job || typeof job !== 'object') throw new Cannot(`the workflow has no "${id}" job`);
  for (const k of ['strategy', 'container', 'services', 'uses']) if (job[k] !== undefined) throw new Cannot(`the "${id}" job has a ${k}, which this run does not take`);
  if (!Array.isArray(job.steps)) throw new Cannot(`the "${id}" job has no steps`);
  const shellDefault = job.defaults?.run?.shell ?? wf.defaults?.run?.shell ?? 'bash';
  const wdDefault = job.defaults?.run?.['working-directory'] ?? wf.defaults?.run?.['working-directory'];
  // A step starts from what the job's own machine gives it: none of this run's
  // settings for the change, its secrets or the sign-in it reports with; a
  // step that names one gets it from its workflow, as on GitHub.
  const env = { ...process.env };
  for (const k of Object.keys(env)) if (k.startsWith('JOB_') || ['SECRETS_JSON', 'VARS_JSON', 'GH_TOKEN', 'GH_REPO'].includes(k)) delete env[k];
  const pathKey = Object.keys(env).find((k) => lower(k) === 'path') || 'PATH';
  for (const map of [wf.env, job.env]) for (const [k, v] of Object.entries(map || {})) ctx.env[k] = env[k] = str(interp(str(v), ctx));
  const tmp = mkdtempSync(join(ctx.runner.temp || tmpdir(), 'job-run-'));
  try {
  ctx.status = 'success';
  job.steps.forEach((step, n) => {
    const name = step.name ? str(interp(str(step.name), ctx)) : step.uses || str(step.run).split('\n')[0];
    const mark = (outcome, conclusion, outputs = {}) => { if (step.id) ctx.steps[step.id] = { outcome, conclusion, outputs }; };
    if (!holds(step.if, ctx)) { mark('skipped', 'skipped'); say(`${name}: skipped`); return; }
    if (step.uses !== undefined) {
      if (!ALLOWED_USES.test(str(step.uses))) throw new Cannot(`the step "${name}" uses ${step.uses}, which this run cannot take`);
      mark('success', 'success'); say(`${name}: left to the run itself`); return;
    }
    if (step.run === undefined) throw new Cannot(`the step "${name}" has nothing to run`);
    const stepEnv = {};
    for (const [k, v] of Object.entries(step.env || {})) stepEnv[k] = str(interp(str(v), ctx));
    const sctx = { ...ctx, env: { ...ctx.env, ...stepEnv } };
    const file = join(tmp, `step-${n}.sh`), out = join(tmp, `out-${n}`), envf = join(tmp, `env-${n}`), pathf = join(tmp, `path-${n}`);
    writeFileSync(file, str(interp(str(step.run), sctx)));
    for (const f of [out, envf, pathf]) writeFileSync(f, '');
    const [prog, args] = shellCommand(resolveShell(process.env.JOB_SHELL || step.shell || shellDefault, sctx), file);
    const wd = step['working-directory'] ?? wdDefault;
    const cwd = wd ? resolve(ctx.root, str(interp(str(wd), sctx))) : ctx.root;
    process.stdout.write(`::group::${name}\n`);
    const r = spawnSync(prog, args, { cwd, env: { ...env, ...stepEnv, GITHUB_OUTPUT: out, GITHUB_ENV: envf, GITHUB_PATH: pathf }, stdio: 'inherit' });
    process.stdout.write('::endgroup::\n');
    const ok = r.status === 0;
    for (const [k, v] of Object.entries(readPairs(envf))) ctx.env[k] = env[k] = v;
    const added = readFileSync(pathf, 'utf8').replace(/\r/g, '').split('\n').filter(Boolean);
    if (added.length) env[pathKey] = [...added.reverse(), env[pathKey]].join(delimiter);
    const coe = truthy(typeof step['continue-on-error'] === 'string' ? interp(step['continue-on-error'], sctx) : step['continue-on-error']);
    mark(ok ? 'success' : 'failure', ok || coe ? 'success' : 'failure', readPairs(out));
    if (!ok && !coe) ctx.status = 'failure';
    say(`${name}: ${ok ? 'passed' : coe ? 'failed, and the job goes on' : r.error ? `could not start (${r.error.message})` : 'failed'}`);
  });
  } finally {
    // The folder is this run's own: gone when the job ends, whether it passed or not.
    rmSync(tmp, { recursive: true, force: true });
  }
  if (process.env.JOB_OUTPUTS) {
    const lines = Object.entries(job.outputs || {}).map(([k, v]) => `${k}=${str(interp(str(v), ctx)).replace(/\n/g, ' ')}`);
    writeFileSync(process.env.JOB_OUTPUTS, lines.join('\n') + (lines.length ? '\n' : ''));
  }
  return ctx.status === 'success' ? 0 : 1;
}

function main(argv) {
  const [cmd, a, b] = argv;
  try {
    if (cmd === 'shell') { process.stdout.write(resolveShell(a, context(), b || process.platform) + '\n'); return 0; }
    if (cmd === 'eval') { process.stdout.write(str(evaluate(a, context())) + '\n'); return 0; }
    if (!a || !existsSync(a)) { say(`no workflow at ${a || '(none named)'}`); return 2; }
    const wf = parseYaml(readFileSync(a, 'utf8'));
    if (cmd === 'parts') { const ps = parts(wf, context()); if (ps.length) process.stdout.write(ps.join('\n') + '\n'); return 0; }
    if (cmd === 'run' && b) return runJob(wf, b, context());
    say('usage: node job-run.mjs run WORKFLOW JOB | parts WORKFLOW | eval EXPRESSION');
    return 2;
  } catch (e) {
    if (e instanceof Cannot) { say(`${e.message}.`); return 2; }
    say(`could not be read: ${e && e.message ? e.message : e}`);
    return 2;
  }
}
process.exitCode = main(process.argv.slice(2));
