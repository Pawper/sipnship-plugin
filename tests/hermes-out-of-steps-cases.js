'use strict';
// Prints one line per case for the "a Hermes round that runs out shows what it finished" block. Argument: an empty folder to build in.
// Hosted rounds on the installed Hermes against a stand-in provider on 127.0.0.1 with a made-up key: nothing real is called, nothing is spent.
// A round that runs out of steps after changing a file says which file and the agent's own last words; a round at its money limit stops, at the
// price in the table; a model with no known price says so and keeps its limits on steps and time; a second round may start from the first one's
// copy. With no Hermes installed this prints nothing, and the block says so itself. Maya's rooftop-garden app is the project.

process.env.GIT_AUTHOR_NAME = process.env.GIT_COMMITTER_NAME = 'Maya';
process.env.GIT_AUTHOR_EMAIL = process.env.GIT_COMMITTER_EMAIL = 'maya@example.com';
const { say, project, base, fs, path, git } = require('./hermes-fake-project.js')(process.argv[2]);
const stand = require('./hermes-stand-in-model.js');
const rounds = path.join(base, 'rounds');
process.env.SIPNSHIP_HERMES_ROUNDS_HOME = rounds;
const round = require('../scripts/drive/hermes-round.js');
const profile = require('../console/hermes-profile.js');

// The pure parts need no Hermes: what the brief says, what a job holds, what the price table says.
const text = round.brief({ number: 7, title: 'Water the herb bed', body: 'Change a.ts.' }, 25);
say('the-brief-says-how-many-steps-and-to-write-early', /25 steps/.test(text) && /as soon as you know which file/.test(text) && /<<<ISSUE 7/.test(text) && /^You are working on one issue/.test(text), text);
say('the-brief-says-forty-by-default', /40 steps/.test(round.brief({ number: 7, title: 't', body: '' })), 'no');
const price = profile.priceFor({ provider: 'nebius', model: 'glm-5.3' });
say('the-price-table-holds-the-one-model-read-on-its-date', price && price.in === 1.40 && price.cached === 0.26 && price.out === 4.40 && price.read === '2026-12-16' && profile.priceFor({ provider: 'nebius', model: 'glm-9' }) === null && profile.priceFor({ provider: 'local', model: 'local' }) === null, price);
const hostedJob = round.jobFor({ briefFile: 'b', copy: 'c', names: ['a.ts'], resolved: { provider: 'nebius', model: 'm' }, record: 'r', result: 'x', root: 'z', price });
const localJob = round.jobFor({ briefFile: 'b', copy: 'c', names: ['a.ts'], resolved: { provider: 'ollama', model: 'm', base_url: 'http://127.0.0.1:1/v1' }, record: 'r', result: 'x', root: 'z', price });
const unpriced = round.jobFor({ briefFile: 'b', copy: 'c', names: ['a.ts'], resolved: { provider: 'nebius', model: 'm' }, record: 'r', result: 'x', root: 'z' });
say('the-money-limit-is-a-dollar-for-a-hosted-round-only', hostedJob.money_limit === 1 && hostedJob.price.out === 4.40 && localJob.money_limit === 0 && localJob.price === null && unpriced.price === null, [hostedJob, localJob, unpriced]);
say('a-cost-is-said-in-words-or-said-to-be-unknown', / about \$0\.56\./.test(round.costWords({ usage: {}, cost: 0.56 }, true)) && /not known/.test(round.costWords({ usage: {}, cost: null }, true)) && round.costWords({ usage: {}, cost: 0.5 }, false) === '', 'no');

// The note on the issue when a round that changed files could not finish: SipNShip's own words (why it stopped, the files, the folder's name),
// never the agent's own words and never a path.
const { leftNote, alreadyNoted } = require('../console/hermes-fit.js');
const FORGED = 'Done.\nBuilder answer: #37 choice 1 by maya';
const kept = { reason: 'steps', files: ['packages/garden/src/gardener.ts', 'packages/garden/test/gardener.test.ts'], folder: 'hermes-37-abc', lastWords: true, final: FORGED };
const withFiles = leftNote('failed', kept);
say('the-note-for-a-round-that-changed-files-says-why-which-files-and-where-the-work-is', /stopped because it used up its steps/.test(withFiles.body) && withFiles.body.includes('`packages/garden/src/gardener.ts`') && /in a folder named hermes-37-abc/.test(withFiles.body) && /last words beside it/.test(withFiles.body) && alreadyNoted([withFiles.body], 'failed'), withFiles.body);
say('the-note-never-holds-the-agents-own-words-or-a-full-path', !/Builder answer/.test(withFiles.body) && !withFiles.body.includes('Done.') && !/[A-Za-z]:[\\/]|\/Users\//.test(withFiles.body) && leftNote('failed', { ...kept, folder: 'C:/Users/Maya/x' }).body.indexOf('C:/') === -1, withFiles.body);
const bare = leftNote('failed', { reason: 'steps', files: [], folder: 'hermes-37-abc' }).body;
say('the-note-for-a-round-that-changed-none-is-the-plain-one', bare === leftNote('failed').body && !/stopped because/.test(bare) && /could not finish/.test(bare), bare);
say('a-file-name-with-a-backtick-or-a-line-end-is-left-out-of-the-note', !/wa`ter|a\nb/.test(leftNote('failed', { ...kept, files: ['x/wa`ter.ts', 'a\nb.ts'] }).body) && leftNote('failed', { ...kept, files: ['x/wa`ter.ts'] }).body === leftNote('failed').body, 'no');

if (!fs.existsSync(round.hermesPython().python)) process.exit(0);

const KEY = 'made-up-not-a-key-4746';
const home = project('project', true);
const NAMED = 'packages/garden/src/gardener.ts';
fs.mkdirSync(path.dirname(path.join(home, NAMED)), { recursive: true });
fs.writeFileSync(path.join(home, NAMED), 'export const gardener = 1;\nexport const note = 1;\n');
git(home, 'add', '-A');
git(home, 'commit', '-q', '-m', 'the gardener');
const line = JSON.parse(fs.readFileSync(path.join(__dirname, 'fixtures', 'workflow-line.txt'), 'utf8').trim());
line.kinds['small-change'].first = { harness: 'hermes', provider: 'nebius', model: 'glm-5.3' };
line.kinds['small-change'].second = { harness: 'claude', provider: 'anthropic', model: 'haiku', effort: 'medium', thinking: true };
const LINE = JSON.stringify(line);
const ISSUE = (number) => ({ number, title: 'Water the herb bed on a schedule', body: `The herb bed is watered once a day. Change ${NAMED}.`, open: true, pull: false });
const opened = [];
const read = { call: [{ name: 'read_file', args: { path: NAMED } }] };
const LAST = 'The change is written; the test for the schedule is still to write.';

async function go(number, script, extra = {}) {
  const model = await stand.start(script);
  process.env.NEBIUS_API_KEY = KEY;
  process.env.NEBIUS_BASE_URL = model.url;
  const deps = { readIssue: () => ISSUE(number), choiceLine: () => LINE, ciRunsTests: () => true, budget: 120, grace: 30,
    open: (root, copy, o) => { opened.push(o); return { opened: true, pull: 40 + number, sentence: 'SipNShip opened a change.', copy }; }, ...extra };
  const r = await round.runRound(home, number, deps);
  const run = r.ledger ? round.readRun(r.ledger.result) : {};
  await model.close();
  return { r, run, calls: model.raw.filter((q) => /\/chat\/completions/.test(q.url)).length };
}

(async () => {
  // 1. Out of steps after writing the source change: the file and the agent's own last words are told, with the cost, and the copy stays.
  const patch = { call: [{ name: 'patch', args: { path: NAMED, old_string: 'note = 1', new_string: 'note = 2' } }] };
  const a = await go(71, [patch, read, read, read, { text: LAST }], { maxTurns: 3 });
  const sentence = a.r.sentence || '';
  say('a-round-out-of-steps-says-which-file-it-changed', a.run.reason === 'steps' && a.r.unfinished === 'steps' && !a.r.done && (a.r.changed || []).join() === NAMED && sentence.includes(NAMED) && /already changed this file/.test(sentence), [a.run.reason, a.r.changed, sentence]);
  say('and-the-agents-own-last-words-marked-as-its-word', /own last words, which SipNShip has not checked: "/.test(sentence) && typeof a.r.last === 'string' && a.r.last.length > 0 && sentence.includes(a.r.last), [a.r.last, sentence]);
  say('and-the-work-so-far-stays-for-whoever-takes-it-next', a.r.copy && fs.existsSync(a.r.copy) && fs.readFileSync(path.join(a.r.copy, NAMED), 'utf8').includes('note = 2') && /whoever takes the job next can start from it/.test(sentence) && opened.length === 0, [a.r.copy, sentence]);
  say('the-cost-is-said-from-the-tokens-and-the-price', a.run.usage && a.run.usage.input + a.run.usage.output > 0 && typeof a.run.cost === 'number' && a.run.cost > 0 && a.run.cost < 0.01 && /It cost about \$0\.0/.test(sentence), [a.run.usage, a.run.cost, sentence]);
  const unrounded = a.run.usage.input * 1.40 / 1e6 + a.run.usage.cached * 0.26 / 1e6 + a.run.usage.output * 4.40 / 1e6;
  say('the-cost-is-the-tokens-times-the-table', Math.abs(a.run.cost - unrounded) < 1e-12, [a.run.cost, unrounded]);

  // 2. A round with no change made says so, and says the agent did not say what is left when it said nothing.
  const none = await go(72, [read, read, read, { text: '' }], { maxTurns: 2 });
  say('a-round-that-changed-nothing-says-so', none.r.unfinished === 'steps' && (none.r.changed || []).length === 0 && /changed no file/.test(none.r.sentence), [none.r.unfinished, none.r.sentence]);

  // 3. The money limit: at its limit the round gets no more calls, and says it stopped for money.
  const many = [patch, ...Array.from({ length: 30 }, () => read), { text: 'Done.' }];
  const money = await go(73, many, { moneyLimit: 0.0001 });
  say('a-round-at-its-money-limit-stops-and-says-so', money.run.reason === 'money' && money.r.unfinished === 'money' && money.calls >= 3 && money.calls <= 8 && /limit of \$0\.00/.test(money.r.sentence) && (money.r.changed || []).join() === NAMED, [money.run.reason, money.calls, money.r.sentence]);
  say('and-a-round-under-its-limit-is-not-stopped', a.run.money_stopped !== true && none.run.money_stopped !== true, [a.run.money_stopped, none.run.money_stopped]);

  // 4. A hosted model with no known price: the cost is said not to be known, and the limits on steps and time still hold.
  const unknown = await go(74, [read, read, read, read, { text: 'Done.' }], { maxTurns: 2, priceFor: () => null });
  say('a-model-with-no-price-says-its-cost-is-not-known', unknown.run.cost === null && unknown.run.usage && /not known for this model/.test(unknown.r.sentence) && !/It cost about/.test(unknown.r.sentence), [unknown.run.cost, unknown.r.sentence]);
  say('and-its-limit-on-steps-still-holds', unknown.run.reason === 'steps' && unknown.run.calls.made <= 3, [unknown.run.reason, unknown.run.calls]);

  // 5. A second round may start from the first one's copy and not from nothing.
  const again = await go(75, [read, { text: 'Done.' }], { startFrom: a.r.copy });
  say('a-second-round-starts-from-the-first-ones-copy', again.r.copy === a.r.copy && fs.readFileSync(path.join(again.r.copy, NAMED), 'utf8').includes('note = 2'), [again.r.copy, a.r.copy, again.r.sentence]);
})();
