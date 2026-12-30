'use strict';
// Prints one line per case for the "the drive chooses who takes a round" block. No model, no network, no real run of
// Claude or Hermes: the words are Claude Code's own, as the desktop app showed them, and the saved workflow is the
// shared fixture. The headless `claude -p` output for a limit was not seen, so only a failed run is read, line by line.

const fs = require('fs');
const path = require('path');
const { outOfUsage } = require('../console/usage-words.js');
const { turnFor, machineReading } = require('../console/workflow-rules.js');

const say = (name, ok, got) => process.stdout.write(`${name}=${ok ? 'ok' : JSON.stringify(got)}\n`);
const NOW = Date.parse('2026-12-08T20:00:00Z'); // noon in Los Angeles
const HOUR = 3600000;

// What Claude Code wrote when the account was out of usage (the desktop app's real texts), and what it must not read.
const texts = {
  weekly: "You've hit your weekly limit · resets 10pm (America/Los_Angeles)",
  weeklyDated: "You've hit your weekly limit · resets Dec 9, 10pm (America/Los_Angeles) · out of usage credits",
  monthly: "You've hit your monthly spend limit · raise it at https://claude.ai/settings/usage?from=cc_cli_limit_message · your weekly limit resets 10pm (America/Los_Angeles)",
  monthlyDated: "You've hit your monthly spend limit · your weekly limit resets Dec 9, 10pm (America/Los_Angeles)",
  credits: "You're out of usage credits. Switch to another model, or manage usage credits at https://claude.ai/settings/usage?from=cc_cli_limit_message, to continue.",
  ran: 'API Error: Usage credits ran out before the response was finished.',
  session: "You've hit your session limit · resets 3pm (America/Los_Angeles)",
};
const fail = (text) => outOfUsage(`Working on the herb bed...\n${text}\n`, 1, NOW);
const at = (iso) => Date.parse(iso);

let r = fail(texts.weekly);
say('weekly', r && r.resetAt === at('2026-12-09T06:00:00Z') && r.retryAt === NOW + HOUR, r);
r = fail(texts.weeklyDated);
say('weekly-dated', r && r.resetAt === at('2026-12-10T06:00:00Z') && r.retryAt === NOW + HOUR, r);
r = fail(texts.monthly);
say('monthly', r && r.resetAt === at('2026-12-09T06:00:00Z'), r);
r = fail(texts.monthlyDated);
say('monthly-dated', r && r.resetAt === at('2026-12-10T06:00:00Z'), r);
r = fail(texts.credits);
say('credits', r && r.resetAt === null && r.retryAt === NOW + HOUR, r);
r = fail(texts.ran);
say('ran-out', r && r.resetAt === null && r.retryAt === NOW + HOUR, r);
r = fail(texts.session);
say('session', r && r.resetAt === at('2026-12-08T23:00:00Z'), r);
r = outOfUsage(`${texts.weekly.replace('10pm', 'Dec 30, 10pm')}\n`, 1, NOW);
say('too-far', r && r.resetAt === null && r.retryAt === NOW + HOUR, r);
r = outOfUsage("You've hit your weekly limit · resets 10pm (Mars/Olympus)\n", 1, NOW);
say('bad-zone', r && r.resetAt === null && r.retryAt === NOW + HOUR, r);
r = outOfUsage("You've hit your weekly limit · resets 10am (America/Los_Angeles)\n", 1, NOW);
say('next-day', r && r.resetAt === at('2026-12-09T18:00:00Z'), r);

say('not-failed', outOfUsage(texts.weekly, 0, NOW) === null, 0);
say('too-many', outOfUsage('API Error: 429 Too many requests. Please slow down.', 1, NOW) === null, 0);
say('overloaded', outOfUsage('API Error: 529 Overloaded', 1, NOW) === null, 0);
say('only-prose', outOfUsage(`The docs say "${texts.weekly}" when Claude runs out, so I added a note to the herb bed task.`, 1, NOW) === null, 0);
say('quoted-mid-line', outOfUsage(`I read: ${texts.credits}\n`, 1, NOW) === null, 0);
say('empty', outOfUsage('', 1, NOW) === null && outOfUsage(undefined, 1, NOW) === null, 0);
say('signed-out-is-not', outOfUsage('Invalid API key · Please run /login', 1, NOW) === null, 0);

// The program-start reading that the session brief already makes: slow is 30 ms or more and over twice the quiet one.
say('busy', machineReading(45, 20) === 'busy' && machineReading(50, 20) === 'busy', 0);
say('free', machineReading(25, 10) === 'free' && machineReading(40, 25) === 'free' && machineReading(30, 15) === 'free', 0);
say('unreadable', machineReading(31, '') === 'unknown' && machineReading('', 10) === 'unknown' && machineReading(undefined, undefined) === 'unknown' && machineReading('abc', 10) === 'unknown', 0);

// Who takes a round, from the saved workflow. First, or second with the reason; a project that saved nothing gets none.
const line = fs.readFileSync(path.join(__dirname, 'fixtures', 'workflow-line.txt'), 'utf8').trim();
const edit = (fn) => { const o = JSON.parse(line); fn(o.kinds); return JSON.stringify(o); };
const free = { outOfUsage: false, machine: 'free' };

say('nothing-saved', turnFor('', 'small-change', free) === null && turnFor(undefined, 'small-change', free) === null && turnFor('not json', 'small-change', free) === null, 0);
say('unknown-kind', turnFor(line, 'gardening', free) === null, 0);

// The whole table: the first and second choice, each Claude (C), a local Hermes (L) or a hosted Hermes (H), Claude out of
// usage or not, the computer free, busy or unreadable. One row a case. The rule: ask each choice in order whether it can
// work now; Claude works on a busy computer, a Hermes agent needs the busyness readable, a local one needs the computer
// free; a busy computer sends Claude's work to the second choice only when the second can take it; a choice that cannot
// work is never returned, and when neither can, the answer is none with both reasons.
const KIND = {
  C1: { harness: 'claude', provider: 'anthropic', model: 'haiku', effort: 'medium', thinking: true },
  C2: { harness: 'claude', provider: 'anthropic', model: 'sonnet', effort: 'high', thinking: true },
  L: { harness: 'hermes', provider: 'local', model: 'local' },
  H: { harness: 'hermes', provider: 'nebius', model: 'glm-5.3' },
};
const lineOf = (first, second) => edit((k) => { k['small-change'].first = first; k['small-change'].second = second; });
const MACHINE = { f: 'free', b: 'busy', u: 'unknown' };
const TABLE = `
C>C n f first | C>C n b second | C>C n u first | C>C y f none | C>C y b none | C>C y u none
C>L n f first | C>L n b first  | C>L n u first | C>L y f second | C>L y b none | C>L y u none
C>H n f first | C>H n b second | C>H n u first | C>H y f second | C>H y b second | C>H y u none
L>C n f first | L>C n b second | L>C n u second | L>C y f first | L>C y b none | L>C y u none
L>H n f first | L>H n b second | L>H n u none | L>H y f first | L>H y b second | L>H y u none
H>C n f first | H>C n b first | H>C n u second | H>C y f first | H>C y b first | H>C y u none
H>L n f first | H>L n b first | H>L n u none | H>L y f first | H>L y b first | H>L y u none`;
const rows = TABLE.split(/\||\n/).map((s) => s.trim().split(/\s+/)).filter((p) => p.length === 4);
const bad = [];
for (const [pair, out, m, want] of rows) {
  const [a, b] = pair.split('>');
  const first = a === 'C' ? KIND.C1 : KIND[a];
  const second = b === 'C' ? (a === 'C' ? KIND.C2 : KIND.C1) : KIND[b];
  const t = turnFor(lineOf(first, second), 'small-change', { outOfUsage: out === 'y', machine: MACHINE[m] });
  const works = (c) => (c.harness === 'claude' ? out !== 'y' : m !== 'u' && !(m === 'b' && c.provider === 'local'));
  const sound = t && t.who === want
    && (want === 'none' ? t.choice === undefined && t.hermes === false : t.choice.model === (want === 'first' ? first : second).model && works(t.choice) && t.hermes === (t.choice.harness === 'hermes'))
    && (want === 'none' ? [first, second].every((c) => works(c) || t.why.includes(c.harness === 'claude' ? 'out of usage' : m === 'u' ? 'could not be read' : 'busy')) : true);
  if (!sound) bad.push(`${pair} ${out} ${m} wanted ${want} got ${JSON.stringify(t)}`);
}
say('table-rows', rows.length === 42, rows.length);
say('table', bad.length === 0, bad);
say('table-never-returns-a-choice-that-cannot-work', rows.length === 42 && !bad.some((b) => /got/.test(b)), bad);

// The three cases that were wrong in the first version.
r = turnFor(lineOf(KIND.C1, KIND.L), 'small-change', { outOfUsage: false, machine: 'busy' });
say('claude-keeps-it-on-a-busy-computer', r && r.who === 'first' && r.hermes === false, r);
r = turnFor(lineOf(KIND.L, KIND.C1), 'small-change', { outOfUsage: true, machine: 'busy' });
say('both-cannot-says-both', r && r.who === 'none' && /busy/.test(r.why) && /out of usage/.test(r.why), r);
r = turnFor(lineOf(KIND.H, KIND.C1), 'small-change', { outOfUsage: false, machine: 'unknown' });
say('claude-takes-it-when-unread', r && r.who === 'second' && r.hermes === false, r);

// Credits can be bought mid-week, so Claude is asked again within the hour; a reset sooner than that is the time.
r = outOfUsage("You've hit your session limit · resets 12:30pm (America/Los_Angeles)\n", 1, NOW);
say('reset-sooner-than-an-hour', r && r.resetAt === at('2026-12-08T20:30:00Z') && r.retryAt === r.resetAt, r);

// A local first choice keeps to this computer's limits: it waits for room, and goes to the second choice after five minutes.
const { localBusy, WAIT_BEFORE_SECOND_MS } = require('../console/workflow-rules.js');
const WAITS = 'Waiting for room: 3 checks are building on this computer.';
r = turnFor(lineOf(KIND.L, KIND.C1), 'small-change', { machine: 'free', local: { busy: WAITS, waitedMs: 60000 } });
say('local-job-waits-for-room', r && r.who === 'none' && r.waiting === true && r.why === WAITS, r);
r = turnFor(lineOf(KIND.L, KIND.C1), 'small-change', { machine: 'free', local: { busy: WAITS, waitedMs: WAIT_BEFORE_SECOND_MS } });
say('local-job-goes-to-second-after-five-minutes', r && r.who === 'second' && r.hermes === false, r);
r = turnFor(lineOf(KIND.L, KIND.C1), 'small-change', { machine: 'free', local: { busy: '', waitedMs: 0 } });
say('local-job-starts-when-room', r && r.who === 'first' && r.hermes === true, r);
const reading = { cores: 8, freeSystemGb: 16, processorBusyPercent: 10, checksBuilding: 0, helpersAtOnce: 1, helpersWorking: 0 };
say('limit-checks', localBusy({ ...reading, checksBuilding: 4 }) === 'Waiting for room: 4 checks are building on this computer.'
  && localBusy({ ...reading, checksBuilding: 1 }) === ''
  && localBusy({ ...reading, helpersWorking: 1 }) === 'Waiting for room: a local helper is already working.'
  && localBusy({ ...reading, freeSystemGb: 2 }) === 'This computer is busy.'
  && localBusy({ ...reading, card: { otherWorking: true } }) === 'Another program is using the graphics card.'
  && localBusy(reading) === '', 0);

// Claude's weekly usage, read from the rate_limit_event line of a run already made (spec 044, step 2).
const { weeklyUsage, pastUsageLine } = require('../console/usage-words.js');
const RESET = NOW + 3 * 24 * HOUR;
const event = (info) => JSON.stringify({ type: 'rate_limit_event', rate_limit_info: info });
const seen = event({ status: 'allowed_warning', resetsAt: Math.floor(RESET / 1000), rateLimitType: 'seven_day', utilization: 0.8, isUsingOverage: false });
const out = `{"type":"system"}\n${seen}\n{"type":"result"}\n`;
const got = weeklyUsage(out, NOW);
say('weekly-usage-read', got && got.fraction === 0.8 && got.resetAt === Math.floor(RESET / 1000) * 1000 && got.status === 'allowed_warning', got);
say('weekly-usage-flat-line', weeklyUsage(JSON.stringify({ type: 'rate_limit_event', rateLimitType: 'seven_day', utilization: 0.5 }), NOW).fraction === 0.5, 0);
say('weekly-usage-none-is-null', weeklyUsage('{"type":"result"}\nhello', NOW) === null && weeklyUsage('', NOW) === null
  && weeklyUsage(event({ rateLimitType: 'seven_day' }), NOW) === null && weeklyUsage('{ rate_limit_event', NOW) === null, 0);
say('weekly-usage-only-the-week', weeklyUsage(event({ rateLimitType: 'five_hour', utilization: 0.9 }), NOW) === null, 0);
say('weekly-usage-bad-reset-dropped', weeklyUsage(event({ rateLimitType: 'seven_day', utilization: 0.9, resetsAt: 1 }), NOW).resetAt === null, 0);
say('weekly-usage-past-line', pastUsageLine(got, 0.75, NOW).past === true && pastUsageLine(got, 0.75, NOW).until === got.resetAt && pastUsageLine(got, 0.85, NOW).past === false, 0);
say('weekly-usage-off-or-unread-does-nothing', pastUsageLine(got, undefined, NOW).past === false && pastUsageLine(null, 0.75, NOW).past === false && pastUsageLine(got, 0.5, NOW).past === false, 0);
say('weekly-usage-returns-after-reset', pastUsageLine(got, 0.75, RESET + 1).past === false, 0);
