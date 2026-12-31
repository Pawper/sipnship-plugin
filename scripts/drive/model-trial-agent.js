'use strict';
// The agent a model trial starts (specs/045-local-models, "A trial for each job"): model-trial.sh runs this in its empty folder
// and gives it the prompt on its input and the model in SIPNSHIP_TRIAL_MODEL (and whether thinking is on in
// SIPNSHIP_TRIAL_THINKING). It starts one Hermes agent on that prompt, with the four file tools only and no sign-in of any kind, on
// the machine's own model server, and prints what the agent finally said. SipNShip judges the answer and the files; this judges nothing.
// Exit 0 when the agent answered, 1 when it did not (the trial counts that run as failed).

const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawnSync } = require('../../console/child');

const MAX_STEPS = 20;
const BUDGET_SECONDS = 270; // under model-trial.sh's own 300-second limit
// The one file a trial's code job may change; the fence lets a write go to it and its tests, and nowhere else.
const WRITABLE = ['garden.js'];

/** What the agent is told: the trial's prompt, as it was given, after the one line that says what it can do. */
const briefOf = (prompt) => `You are working in this folder. You can read, search, write and patch files here, and nothing else.\n\n${prompt}\n`;

/** The job file the runner reads: the folder is the empty one the trial made, the model is the one named, and nothing else is chosen. */
function jobOf({ folder, copy, resolved, thinking, names = WRITABLE, steps = MAX_STEPS, budget = BUDGET_SECONDS, root }) {
  const round = require('./hermes-round.js');
  const briefFile = path.join(folder, 'brief.md');
  const record = path.join(folder, 'record.jsonl');
  const result = path.join(folder, 'result.json');
  return { briefFile, record, result, job: round.jobFor({ briefFile, copy, names, resolved, key: null, record, result, maxTurns: steps, budget, thinking, root }) };
}

/** What the runner wrote, as { answered, final }: answered only when it finished its turn. */
function answerOf(resultFile) {
  try {
    const run = JSON.parse(fs.readFileSync(resultFile, 'utf8'));
    return { answered: run.started !== false && run.outcome === 'finished', final: String(run.final || ''), why: String(run.why || '') };
  } catch { return { answered: false, final: '', why: 'the runner left no answer' }; }
}

async function main(env = process.env, prompt = fs.readFileSync(0, 'utf8'), d = {}) {
  // The trial gives this program a home of its own; Hermes's folders are the machine's, so they are read from the real one.
  if (env.SIPNSHIP_TRIAL_HOME) { process.env.HOME = env.SIPNSHIP_TRIAL_HOME; process.env.USERPROFILE = env.SIPNSHIP_TRIAL_HOME; }
  const model = env.SIPNSHIP_TRIAL_MODEL;
  if (!model) { process.stderr.write('no model was named\n'); return 2; }
  const round = require('./hermes-round.js');
  const profile = require('../../console/hermes-profile.js');
  const installer = require('../../console/hermes-install.js');
  const resolved = await (d.resolveModel || ((c) => profile.resolveModel(c)))({ provider: 'local', model });
  (d.install || ((r) => installer.install({ resolved: r })))(resolved);
  const copy = process.cwd();
  const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'sipnship-trial-'));
  try {
    const { briefFile, record, job } = jobOf({ folder, copy, resolved, thinking: env.SIPNSHIP_TRIAL_THINKING === 'on', root: installer.roundsRoot() });
    fs.writeFileSync(briefFile, briefOf(prompt));
    const jobFile = path.join(folder, 'job.json');
    fs.writeFileSync(jobFile, JSON.stringify(job));
    const py = round.hermesPython();
    const own = { HERMES_HOME: round.profileHome(), ...py.env(), PYTHONPATH: py.path, PYTHONDONTWRITEBYTECODE: '1', PYTHONUTF8: '1' };
    const runEnv = round.roundEnv(own, { provider: 'local' }, copy, job.names, null, record);
    const run = (d.spawn || spawnSync)(py.python, [path.join(__dirname, 'hermes-run.py'), jobFile], { cwd: copy, env: runEnv, stdio: 'ignore', windowsHide: true, timeout: (BUDGET_SECONDS + 20) * 1000 });
    if (run.error || run.signal) { try { round.killTree(run.pid); } catch { /* already gone */ } }
    const said = answerOf(job.result);
    if (!said.answered) { process.stderr.write(`${said.why || 'the agent did not answer'}\n`); return 1; }
    process.stdout.write(`${said.final}\n`);
    return 0;
  } finally { try { fs.rmSync(folder, { recursive: true, force: true }); } catch { /* left in the temporary folder */ } }
}

module.exports = { briefOf, jobOf, answerOf, main, WRITABLE };

if (require.main === module) main().then((code) => process.exit(code), (e) => { process.stderr.write(`${e && e.sentence ? e.sentence : 'the trial could not start'}\n`); process.exit(1); });
