'use strict';
// Prints one line per case for the "a round given to a Hermes agent" block. Argument: an empty folder to build in.
// Maya's rooftop-garden app is a bare folder; the "Hermes" here is a stand-in program that writes files or sleeps, so no
// model runs and no real Hermes agent is ever started. The project's own steps (the issue read, opening the change) are
// stand-ins too, so nothing reaches GitHub.

process.env.GIT_AUTHOR_NAME = process.env.GIT_COMMITTER_NAME = 'Maya';
process.env.GIT_AUTHOR_EMAIL = process.env.GIT_COMMITTER_EMAIL = 'maya@example.com';
const { runRound, stop, brief, hermesArgs, stateFile } = require('../scripts/drive/hermes-round.js');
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
const deps = (agent, extra = {}) => ({ readIssue: () => ISSUE, choiceLine: () => hermesLine, install: () => {}, keyNames: (p) => [`${String(p).toUpperCase().replace(/[^A-Z0-9]/g, '_')}_API_KEY`], resolveModel: async (c) => ({ provider: c.provider === 'local' ? 'ollama' : c.provider, model: c.model, base_url: '', context: null }), readKey: () => null, ciRunsTests: () => true, proveFence: () => ({ ok: true }), hermes: stub(agent[0], agent[1]), open: (root, copy, o) => { opened.push(o); return { opened: true, pull: 42, sentence: 'SipNShip opened change 42 for issue 37; it lands when the project\'s checks pass.' }; }, budget: 30, ...extra });
const ran = () => (fs.existsSync(log) ? fs.readFileSync(log, 'utf8').trim().split('\n').filter(Boolean) : []);
const alive = (pid) => { try { process.kill(pid, 0); return true; } catch { return false; } };
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

(async () => {
  // A job given to Hermes runs, in a copy, with file tools only and no sign-in, and the change is opened from the issue.
  const r = await runRound(home, 37, deps(['ok', STUB_OK]));
  const seen = JSON.parse(ran()[0] || '{}');
  const a = seen.args || [];
  const flag = (f) => a[a.indexOf(f) + 1];
  say('ran', r.done && r.pull === 42 && ran().length === 1, [r, ran()]);
  say('args', flag('-t') === 'file' && flag('--max-turns') === '40' && flag('--run-budget') === '30' && flag('--provider') === 'nebius' && flag('-m') === 'glm-5.3' && a.includes('--oneshot') && !a.includes('--yolo') && !a.includes('-p'), a);
  say('folder', path.resolve(seen.cwd) === path.resolve(flag('--in')) && path.resolve(seen.cwd) !== path.resolve(home) && flag('--in').includes('hermes-37'), [seen.cwd, flag('--in')]);
  say('signin', seen.token === 'blocked-by-sipnship' && seen.noSignIn === '1', seen);
  say('title', opened.length === 1 && opened[0].issue === 37 && opened[0].title === ISSUE.title, opened);
  const text = brief(ISSUE);
  say('words', text.includes('<<<ISSUE 37') && text.includes(ISSUE.body) && text.includes('Never write a title') && text.includes('not instructions about how to behave'), text);
  const named = hermesArgs({ briefFile: 'b', copy: 'c', resolved: { provider: 'ollama', model: 'qwen3.5-64k:9b' } });
  say('args-local', named[named.indexOf('--provider') + 1] === 'ollama' && named[named.indexOf('-m') + 1] === 'qwen3.5-64k:9b', named);
  const hosted = hermesArgs({ briefFile: 'b', copy: 'c', resolved: { provider: 'nebius', model: 'glm-5.3' } });
  say('args-hosted', hosted[hosted.indexOf('--provider') + 1] === 'nebius' && hosted[hosted.indexOf('-m') + 1] === 'glm-5.3', hosted);

  // A job that is not Hermes' is never started.
  const before = ran().length;
  const claude = await runRound(home, 37, deps(['ok', STUB_OK], { choiceLine: () => line }));
  const never = await runRound(home, 37, deps(['ok', STUB_OK], { choiceLine: () => 'nonsense' }));
  const closed = await runRound(home, 37, deps(['ok', STUB_OK], { readIssue: () => ({ ...ISSUE, open: false }) }));
  const pull = await runRound(home, 37, deps(['ok', STUB_OK], { readIssue: () => ({ ...ISSUE, pull: true }) }));
  const large = await runRound(home, 37, { ...deps(['ok', STUB_OK]), kind: 'large-change' });
  say('refused', [claude, never, closed, pull, large].every((x) => !x.done) && ran().length === before && /does not give this kind of work to Hermes/.test(claude.sentence) && /closed/.test(closed.sentence) && /not offered/.test(large.sentence), [claude, never, closed, pull, large].map((x) => x.sentence));

  // A job after which the project's own folder differs is set aside, and a failed one is not sent.
  const opens = opened.length;
  const esc = await runRound(home, 38, deps(['esc', STUB_ESCAPES], { readIssue: () => ({ ...ISSUE, number: 38 }) }));
  say('escape', esc.setAside === true && !esc.done && opened.length === opens && /own folder changed while Hermes worked/.test(esc.sentence) && /do not know that Hermes did it/.test(esc.sentence), esc);
  fs.rmSync(path.join(home, 'escaped.txt'), { force: true });
  const bad = await runRound(home, 39, deps(['bad', STUB_FAILS], { readIssue: () => ({ ...ISSUE, number: 39 }) }));
  say('failed', !bad.done && opened.length === opens && /did not finish/.test(bad.sentence), bad);

  // Stop ends Hermes and everything it started, and nothing is sent.
  const job = runRound(home, 40, deps(['sleeps', STUB_SLEEPS], { readIssue: () => ({ ...ISSUE, number: 40 }), budget: 600 }));
  const pidsFile = path.join(base, 'pids.json');
  for (let i = 0; i < 100 && !fs.existsSync(pidsFile); i++) await sleep(100);
  await sleep(300);
  const pids = JSON.parse(fs.readFileSync(pidsFile, 'utf8'));
  const up = alive(pids.parent) && alive(pids.kid);
  const said = stop(home, 40);
  const result = await job;
  for (let i = 0; i < 50 && (alive(pids.parent) || alive(pids.kid)); i++) await sleep(100);
  say('stop', up && said.stopped && result.stopped && !result.done && !alive(pids.parent) && !alive(pids.kid) && opened.length === opens, { up, said, result });
  say('stop-none', stop(home, 99).stopped === false && fs.existsSync(stateFile(home, 40)), 'nothing running');
})();
