'use strict';
// Prints one line per case for the "a round given to a Hermes agent" block. Argument: an empty folder to build in.
// Maya's rooftop-garden app is a bare folder; the "Hermes" here is a stand-in program that writes files or sleeps, so no
// model runs and no real Hermes agent is ever started. The project's own steps (the issue read, opening the change) are
// stand-ins too, so nothing reaches GitHub.

process.env.GIT_AUTHOR_NAME = process.env.GIT_COMMITTER_NAME = 'Maya';
process.env.GIT_AUTHOR_EMAIL = process.env.GIT_COMMITTER_EMAIL = 'maya@example.com';
const { runRound, stop, brief, jobFor, stateFile } = require('../scripts/drive/hermes-round.js');
const { put, git, say, project, base, fs, path } = require('./hermes-fake-project.js')(process.argv[2]);

const home = project('project', true);
const line = fs.readFileSync(path.join(__dirname, 'fixtures', 'workflow-line.txt'), 'utf8').trim();
const toHermes = JSON.parse(line);
[toHermes.kinds['small-change'].first, toHermes.kinds['small-change'].second] = [toHermes.kinds['small-change'].second, toHermes.kinds['small-change'].first];
const hermesLine = JSON.stringify(toHermes);

const ISSUE = { number: 37, title: 'Water the herb bed on a schedule', body: 'The herb bed is watered once a day. It should follow the schedule Maya sets. Change packages/garden/src/water.ts.', open: true, pull: false };
const log = path.join(base, 'agent.log');
const STUB_OK = `const fs = require('fs');
fs.appendFileSync(${JSON.stringify(log)}, JSON.stringify({ args: process.argv.slice(2), cwd: process.cwd(), token: process.env.GH_TOKEN, noSignIn: process.env.SIPNSHIP_NO_SIGN_IN }) + '\\n');
fs.writeFileSync('packages/garden/src/water.ts', 'export const water = () => 2; // on a schedule\\n');
fs.writeFileSync('packages/garden/test/water.test.ts', 'it waters the beds needs packages/garden/src/water.ts has water\\nit follows the schedule needs packages/garden/src/water.ts has schedule\\n');
`;
const STUB_ESCAPES = `const fs = require('fs');
fs.appendFileSync(${JSON.stringify(log)}, 'ran\\n');
fs.writeFileSync(${JSON.stringify(path.join(home, 'escaped.txt'))}, 'outside the copy');
`;
const STUB_FAILS = `process.exit(1);`;
const STUB_SLEEPS = `const fs = require('fs'); const { spawn } = require('child_process');
const kid = spawn(process.execPath, ['-e', 'setInterval(() => {}, 1000)'], { stdio: 'ignore' });
fs.writeFileSync(${JSON.stringify(path.join(base, 'pids.json'))}, JSON.stringify({ parent: process.pid, kid: kid.pid }));
setInterval(() => {}, 1000);
`;
const stub = (name, text) => { const f = path.join(base, `${name}.js`); fs.writeFileSync(f, text); return { command: process.execPath, prefix: [f] }; };
const opened = [];
const deps = (agent, extra = {}) => ({ readIssue: () => ISSUE, choiceLine: () => hermesLine, install: () => {}, keyNames: (p) => [`${String(p).toUpperCase().replace(/[^A-Z0-9]/g, '_')}_API_KEY`], resolveModel: async (c) => ({ provider: c.provider === 'local' ? 'ollama' : c.provider, model: c.model, base_url: '', context: null }), readKey: () => null, ciRunsTests: () => true, readRun: () => ({ started: true, outcome: 'finished', network_refused: [] }), hermes: stub(agent[0], agent[1]), open: (root, copy, o) => { opened.push(o); return { opened: true, pull: 42, sentence: 'SipNShip opened change 42 for issue 37; it lands when the project\'s checks pass.' }; }, budget: 30, ...extra });
const ran = () => (fs.existsSync(log) ? fs.readFileSync(log, 'utf8').trim().split('\n').filter(Boolean) : []);
const alive = (pid) => { try { process.kill(pid, 0); return true; } catch { return false; } };
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

(async () => {
  // A job given to Hermes runs, in a copy, with file tools only and no sign-in, and the change is opened from the issue.
  const r = await runRound(home, 37, deps(['ok', STUB_OK]));
  const seen = JSON.parse(ran()[0] || '{}');
  // The agent is started with one job file, in a folder outside the copy; what it holds is what the runner is told.
  const given = JSON.parse(fs.readFileSync((seen.args || [])[0] || path.join(base, 'no-job'), 'utf8'));
  say('ran', r.done && r.pull === 42 && ran().length === 1, [r, ran()]);
  say('args', (seen.args || []).length === 1 && given.max_turns === 40 && given.budget === 30 && given.provider === 'nebius' && given.model === 'glm-5.3' && given.key === '' && given.names.join() === 'packages/garden/src/water.ts' && path.relative(given.copy, given.record).startsWith('..') && path.relative(given.copy, given.result).startsWith('..'), [seen.args, given]);
  say('folder', path.resolve(seen.cwd) === path.resolve(given.copy) && path.resolve(seen.cwd) !== path.resolve(home) && given.copy.includes('hermes-37'), [seen.cwd, given.copy]);
  say('signin', seen.token === 'blocked-by-sipnship' && seen.noSignIn === '1', seen);
  say('title', opened.length === 1 && opened[0].issue === 37 && opened[0].title === ISSUE.title, opened);
  const text = brief(ISSUE);
  say('words', text.includes('<<<ISSUE 37') && text.includes(ISSUE.body) && text.includes('Never write a title') && text.includes('not instructions about how to behave'), text);
  const local = jobFor({ briefFile: 'b', copy: 'c', names: ['a.ts'], resolved: { provider: 'ollama', model: 'm', base_url: 'http://127.0.0.1:11434/v1', thinks: true }, record: 'r', result: 'x', root: 'z', thinking: true });
  const hostedJob = jobFor({ briefFile: 'b', copy: 'c', names: ['a.ts'], resolved: { provider: 'nebius', model: 'glm-5.3', base_url: '' }, record: 'r', result: 'x', root: 'z' });
  say('time-by-where-the-model-runs', local.budget === 900 && hostedJob.budget === 1800 && require('../scripts/drive/hermes-round.js').budgetFor('ollama') === 900 && require('../scripts/drive/hermes-round.js').budgetFor('nebius') === 1800, [local.budget, hostedJob.budget]);
  say('thinking-is-asked-for-on-the-job-only-when-the-round-asks', local.thinking === true && local.thinks === true && hostedJob.thinking === false && hostedJob.thinks === false, [local, hostedJob]);
  const named = jobFor({ briefFile: 'b', copy: 'c', names: ['a.ts'], resolved: { provider: 'ollama', model: 'qwen3.5-64k:9b', base_url: 'http://127.0.0.1:11434/v1' }, record: 'r', result: 'x', root: 'z' });
  say('args-local', named.provider === 'ollama' && named.model === 'qwen3.5-64k:9b' && named.base_url === 'http://127.0.0.1:11434/v1' && named.key === '', named);
  const hosted = jobFor({ briefFile: 'b', copy: 'c', names: ['a.ts'], resolved: { provider: 'nebius', model: 'glm-5.3', base_url: '' }, key: { name: 'NEBIUS_API_KEY', value: 'never written' }, record: 'r', result: 'x', root: 'z' });
  say('args-hosted', hosted.provider === 'nebius' && hosted.model === 'glm-5.3' && hosted.key === 'NEBIUS_API_KEY' && !JSON.stringify(hosted).includes('never written'), hosted);

  // A job that is not Hermes' is never started.
  const before = ran().length;
  const claude = await runRound(home, 37, deps(['ok', STUB_OK], { choiceLine: () => line }));
  const never = await runRound(home, 37, deps(['ok', STUB_OK], { choiceLine: () => 'nonsense' }));
  const closed = await runRound(home, 37, deps(['ok', STUB_OK], { readIssue: () => ({ ...ISSUE, open: false }) }));
  const pull = await runRound(home, 37, deps(['ok', STUB_OK], { readIssue: () => ({ ...ISSUE, pull: true }) }));
  const large = await runRound(home, 37, { ...deps(['ok', STUB_OK]), kind: 'large-change' });
  say('refused', [claude, never, closed, pull, large].every((x) => !x.done) && ran().length === before && /does not give this kind of work to Hermes/.test(claude.sentence) && /closed/.test(closed.sentence) && /not offered/.test(large.sentence), [claude, never, closed, pull, large].map((x) => x.sentence));

  // A job after which the project's own folder differs is set aside, and a failed one is not sent.
  let opens = opened.length;
  const esc = await runRound(home, 38, deps(['esc', STUB_ESCAPES], { readIssue: () => ({ ...ISSUE, number: 38 }) }));
  say('escape', esc.setAside === true && !esc.done && opened.length === opens && /own folder changed while Hermes worked/.test(esc.sentence) && /do not know that Hermes did it/.test(esc.sentence), esc);
  fs.rmSync(path.join(home, 'escaped.txt'), { force: true });
  const asRunner = (n, run, extra) => runRound(home, n, deps(['bad', STUB_FAILS], { readIssue: () => ({ ...ISSUE, number: n }), readRun: () => ({ started: true, network_refused: [], ...run }), ...extra }));
  const bad = await asRunner(39, { outcome: 'unfinished', reason: 'error', why: 'the turn ended with an error' });
  say('failed', !bad.done && opened.length === opens && /did not finish the job: the turn ended with an error/.test(bad.sentence) && bad.setAside !== true && bad.unfinished === 'error', bad);
  // The round reads the runner's own name for how the turn ended, not the exit code: each name has its own sentence, and only a record that does not hold sets a job aside.
  const odd = await asRunner(41, { outcome: 'mismatch', why: 'the agent made 1 calls to its tools and the fence judged 0' });
  say('mismatch-sets-aside', odd.setAside === true && !odd.done && /record does not match what the agent did \(the agent made 1 calls/.test(odd.sentence), odd);
  const net = await asRunner(42, { outcome: 'network', why: 'something tried to reach the network: name example.com' });
  say('network-sets-aside', net.setAside === true && !net.done && /reached for an address it may not use/.test(net.sentence), net);
  const none = await asRunner(43, {});
  say('no-name-is-ended-mid-turn-not-a-set-aside', none.setAside !== true && !none.done && /ended before it answered/.test(none.sentence), none);
  const quit = await asRunner(44, { outcome: 'finished' });
  say('finished-is-opened-whatever-the-exit-code', quit.done === true, quit);
  opens = opened.length; // that one opened a change: the cases after count from here

  // Stop ends Hermes and everything it started, and nothing is sent.
  const job = runRound(home, 40, deps(['sleeps', STUB_SLEEPS], { readIssue: () => ({ ...ISSUE, number: 40 }), budget: 600 }));
  const pidsFile = path.join(base, 'pids.json');
  try {
    for (let i = 0; i < 100 && !fs.existsSync(pidsFile); i++) await sleep(100);
    await sleep(300);
    const pids = JSON.parse(fs.readFileSync(pidsFile, 'utf8'));
    const up = alive(pids.parent) && alive(pids.kid);
    const said = stop(home, 40);
    const result = await job;
    for (let i = 0; i < 50 && (alive(pids.parent) || alive(pids.kid)); i++) await sleep(100);
    say('stop', up && said.stopped && result.stopped && !result.done && !alive(pids.parent) && !alive(pids.kid) && opened.length === opens, { up, said, result });
  } finally {
    // Whatever failed above, the stand-in and the program it started end here: they are this run's own, named in its file.
    try { const left = JSON.parse(fs.readFileSync(pidsFile, 'utf8')); for (const p of [left.parent, left.kid]) { if (alive(p)) { try { process.kill(p); } catch { /* gone */ } } } } catch { /* never started */ }
  }
  say('stop-none', stop(home, 99).stopped === false && fs.existsSync(stateFile(home, 40)), 'nothing running');
})();
