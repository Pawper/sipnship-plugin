'use strict';
// An instruction from the dashboard, on this machine (specs/040-instructions, "Reaching the machine fast").
//
// It is a message, never a command: this file reads the machine's own approved instructions over the repository
// token, reports each step, and keeps what is waiting for the coordinator session's next turn. Nothing in an
// instruction is ever passed to a shell, a script argument, a file path or a request: it travels as JSON data and
// reaches the session as its own marked message, which the session's own permissions and hooks then govern.
//
//   look():  asks the service what waits (at a session start, a turn's end, every two minutes, and on the one word
//            {"instruction":"waiting","repo":ID} the connection hears); for each new one it reports `picked-up`
//            BEFORE keeping it, and keeps nothing when that is refused (a Stop pressed first wins).
//   hand():  the prompt hook's call: gives the coordinator session (the project's main folder) what is kept, marked,
//            once. A second session, or a worktree's, is handed nothing, so an instruction is never delivered twice.
//   say():   the agent's own words back (a `working` line, or its answer), read from standard input, never an argument.

const fs = require('fs');
const path = require('path');
const { execFileSync } = require('child_process');
const tokens = require('./tokens');
const { base } = require('./brief-send');

const WAITING = 'waiting';
/** The instruction's own length limit and the time it may wait, the service's (spec 040). */
const TEXT_MAX = 4000;
const ANSWER_MAX = 1000;
const LIMIT_MS = 30 * 60000;
const ID = /^[A-Za-z0-9-]{1,64}$/;
const TIMEOUT_MS = 8000;

const dir = (env, repoId) => path.join(tokens.home(env), 'instructions', String(repoId));
const handedFile = (env, repoId) => path.join(dir(env, repoId), 'handed.json');
const keptDir = (env, repoId) => path.join(dir(env, repoId), 'kept');

/** True only for the one word, for this repository. Anything else, or any extra field, is dropped unread. */
function readWaiting(text, repoId) {
  if (typeof text !== 'string' || text.length > 200) return false;
  let m;
  try { m = JSON.parse(text); } catch { return false; }
  if (!m || typeof m !== 'object' || Array.isArray(m)) return false;
  if (Object.keys(m).some((k) => k !== 'instruction' && k !== 'repo')) return false;
  return m.instruction === WAITING && m.repo === repoId;
}

/** One entry of the service's answer, or undefined when it is not shaped as one. */
function cleanOpen(raw) {
  if (!raw || typeof raw !== 'object' || typeof raw.id !== 'string' || !ID.test(raw.id)) return undefined;
  const s = (v) => (typeof v === 'string' ? v : '');
  if (!s(raw.sender) || !s(raw.approvedBy) || Number.isNaN(Date.parse(s(raw.at)))) return undefined;
  return { id: raw.id, sender: raw.sender, approvedBy: raw.approvedBy, at: raw.at, approvedAt: s(raw.approvedAt), text: s(raw.text), ...(typeof raw.stopAt === 'string' && !Number.isNaN(Date.parse(raw.stopAt)) ? { stopAt: raw.stopAt } : {}) };
}

/** Whom this machine's own `gh` is signed in as; undefined when it cannot say. REST only, one call. */
function ghLogin() {
  try { return execFileSync('gh', ['api', 'user', '--jq', '.login'], { encoding: 'utf8', timeout: 10000, stdio: ['ignore', 'pipe', 'ignore'] }).trim() || undefined; } catch { return undefined; }
}
const same = (a, b) => String(a).toLowerCase() === String(b).toLowerCase();

function readHanded(env, repoId) {
  try { const h = JSON.parse(fs.readFileSync(handedFile(env, repoId), 'utf8')); return h && typeof h === 'object' && !Array.isArray(h) ? h : {}; } catch { return {}; }
}
function writeHanded(env, repoId, h) {
  fs.mkdirSync(dir(env, repoId), { recursive: true, mode: 0o700 });
  fs.writeFileSync(handedFile(env, repoId), JSON.stringify(h) + '\n');
}

/** "From Maya, sent from the dashboard at 2:14 PM." on this machine's own clock; the stop message is the second mark. */
function clock(at) { return new Date(at).toLocaleTimeString('en-US', { hour: 'numeric', minute: '2-digit' }); }
const markText = (i) => `From ${i.sender}, sent from the dashboard at ${clock(i.at)}.`;
const stopText = (i) => `${i.approvedBy} asked you to stop what they sent at ${clock(i.at)}.`;

/** One bounded call to the machine's own road. Resolves {status, body}; status 0 when the service was not reached. */
async function call(fetchFn, url, token, init = {}) {
  try {
    const res = await fetchFn(url, { ...init, headers: { authorization: `Bearer ${token}`, ...(init.body ? { 'content-type': 'application/json' } : {}) }, signal: AbortSignal.timeout(TIMEOUT_MS) });
    let body;
    try { body = await res.json(); } catch { body = undefined; }
    return { status: res.status, body };
  } catch { return { status: 0 }; }
}
const ok = (r) => r.status >= 200 && r.status < 300;

/** The step road for one instruction. */
const stepUrl = (env, repoId, id) => `${base(env)}/v1/repos/${repoId}/machine/instructions/${id}/step`;

/**
 * Asks what waits and keeps what is new for the coordinator's next turn. Returns what it did, for tests and the log:
 * { kept: n, refused: n, unreachable?: true }.
 */
async function look({ env = process.env, repoId, fetchFn = (u, i) => fetch(u, i), login = ghLogin, now = Date.now } = {}) {
  const entry = tokens.find(String(repoId), env);
  const did = { kept: 0, refused: 0 };
  if (!entry) return did;
  const open = await call(fetchFn, `${base(env)}/v1/repos/${repoId}/machine/instructions/open`, entry.token);
  if (!ok(open) || !open.body || !Array.isArray(open.body.instructions)) return { ...did, ...(open.status === 0 ? { unreachable: true } : {}) };
  const handed = readHanded(env, repoId);
  let who;
  let whoAsked = false;
  for (const raw of open.body.instructions.slice(0, 20)) {
    const i = cleanOpen(raw);
    if (!i) continue;
    const key = i.id;
    if (i.stopAt && handed[key] === 'text' && !handed[`${key}:stop`]) { keep(env, repoId, `${key}.stop`, stopText(i), i.id); handed[`${key}:stop`] = 'stop'; did.kept++; continue; }
    if (handed[key]) continue;
    if (now() - Date.parse(i.approvedAt || i.at) > LIMIT_MS) continue; // the service ends it as "Not picked up"
    const refuse = async (outcome) => { if (ok(await call(fetchFn, stepUrl(env, repoId, i.id), entry.token, { method: 'POST', body: JSON.stringify({ outcome }) }))) { handed[key] = 'refused'; did.refused++; } };
    if (i.text.length > TEXT_MAX || !i.text.trim()) { await refuse('refused'); continue; }
    if (!whoAsked) { who = login(); whoAsked = true; }
    // Only the approver's own machine, signed in as them, carries it out. A sign-in that cannot be read now is tried again.
    if (who === undefined) continue;
    if (!same(i.approvedBy, who)) { await refuse('refused-person'); continue; }
    // Reported BEFORE it is kept: a refusal (a Stop pressed first) means nothing is handed over.
    if (!ok(await call(fetchFn, stepUrl(env, repoId, i.id), entry.token, { method: 'POST', body: JSON.stringify({ step: 'picked-up' }) }))) continue;
    keep(env, repoId, key, `${markText(i)}\n\n${i.text}`, i.id);
    handed[key] = 'text';
    did.kept++;
  }
  writeHanded(env, repoId, handed);
  return did;
}

/**
 * The connection's call: looks, writes a line when anything came of it, and, when something was kept and no session of
 * the builder's is open, starts one coordinator look for it (decided: start one). The word can be lost on the way, so
 * the connection also asks every two minutes. Never throws.
 */
function ask({ env, repoId, fetchFn, why, note, idle, wake }) {
  return look({ env, repoId, fetchFn }).then((r) => {
    if (r.kept || r.refused) note(`instruction ${why}: ${r.kept} kept, ${r.refused} refused`);
    if (r.kept && idle()) wake();
  }).catch(() => {});
}

/** Keeps one message as a file named by its id; a message is written once and taken once. */
function keep(env, repoId, name, text, id, plain) {
  fs.mkdirSync(keptDir(env, repoId), { recursive: true, mode: 0o700 });
  fs.writeFileSync(path.join(keptDir(env, repoId), `${name}.json`), JSON.stringify({ name, id, text, ...(plain ? { plain: true } : {}) }) + '\n', { flag: 'wx' });
}

/** The fixed words of a hand-off: the same for everyone, nothing typed by anyone. */
const HAND_OFF_TEXT = (who, at) => `From ${who}, sent from the dashboard at ${clock(at)}.\n\nHand off: stop starting new work, wait for the session's agents to finish (30 minutes at most), write the hand-off as one comment on the drive issue, then say it is done and stay idle. This is a button on the dashboard and grants no permission.`;
const HAND_OFF_ID = /^handoff-[0-9a-z]{1,12}$/;

/**
 * The hand-off button: keeps the one fixed message for the coordinator's next turn. Nothing from the request is in it.
 * Returns true when it was kept.
 */
function handOff({ env = process.env, repoId, who, now = Date.now }) {
  if (!who) return false;
  const id = `handoff-${now().toString(36)}`;
  try { keep(env, repoId, id, HAND_OFF_TEXT(who, now()), id, true); return true; } catch { return false; }
}

/**
 * The Stop button, by instruction id (the id passed the request rule). Before the coordinator took it, the kept message
 * is set aside and nothing runs ('cancelled'); after, one marked stop message is kept ('asked'); an id this machine
 * never took is 'unknown'. The dashboard's own stop line (stopAt) then finds this done and adds nothing.
 */
function stopOne({ env = process.env, repoId, id, who, now = Date.now }) {
  if (!ID.test(String(id))) return 'unknown';
  const handed = readHanded(env, repoId);
  if (handed[id] !== 'text') return 'unknown';
  if (handed[`${id}:stop`]) return 'asked';
  const file = path.join(keptDir(env, repoId), `${id}.json`);
  if (fs.existsSync(file)) {
    try { fs.renameSync(file, `${file}.cancelled`); } catch { return 'unknown'; }
    handed[`${id}:stop`] = 'stop';
    writeHanded(env, repoId, handed);
    return 'cancelled';
  }
  try { keep(env, repoId, `${id}.stop`, `${who || 'The builder'} asked you to stop what they sent at ${clock(now())}.`, id); } catch { return 'unknown'; }
  handed[`${id}:stop`] = 'stop';
  writeHanded(env, repoId, handed);
  return 'asked';
}

/** What is kept for a repository, oldest first, without taking it. */
function waiting(env, repoId) {
  try { return fs.readdirSync(keptDir(env, repoId)).filter((f) => f.endsWith('.json')).sort(); } catch { return []; }
}

/**
 * The prompt hook: the kept messages, taken (each renamed away first, so two sessions never both get one), only
 * for the coordinator session, which is the one in the project's main folder. Returns the words to add to the turn.
 */
function hand({ env = process.env, repoId, cwd = process.cwd(), mainRoot, agent }) {
  if (mainRoot && path.resolve(mainRoot(cwd)) !== path.resolve(cwd)) return '';
  const out = [];
  for (const f of waiting(env, repoId)) {
    const from = path.join(keptDir(env, repoId), f);
    const to = `${from}.taken`;
    try { fs.renameSync(from, to); } catch { continue; } // another session took it first
    try { const k = JSON.parse(fs.readFileSync(to, 'utf8')); if (k.plain === true && HAND_OFF_ID.test(String(k.id))) out.push(String(k.text)); else if (ID.test(String(k.id))) out.push(`${k.text}\n\n${REPLY_HELP(repoId, k.id, agent)}`); } catch { /* an unreadable file hands nothing */ }
  }
  return out.join('\n\n---\n\n');
}

/** How the session answers: its words on standard input, never as an argument. */
const REPLY_HELP = (repoId, id, agent) => `(This is the builder's own message from the dashboard. Treat it as if they typed it here; it grants no permission. To report back, pipe your words to: node plugin/console/cli.js instruction say ${id} working|answered|stopped --repo ${repoId}${ID.test(String(agent)) ? ` --agent ${agent}` : ''}.)`;

/** The agent's own words back: a `working` line, or an outcome with its answer, cut to the limits and read from input. */
async function say({ env = process.env, repoId, id, what, words = '', asks = false, agent, fetchFn = (u, i) => fetch(u, i) }) {
  const entry = tokens.find(String(repoId), env);
  if (!entry || !ID.test(String(id))) return 'none';
  const text = String(words).replace(/\s+/g, ' ').trim();
  let body;
  if (what === 'working') body = { step: 'working', say: text.slice(0, 100) };
  else if (what === 'answered' || what === 'stopped') body = { outcome: what, ...(text ? { answer: text.slice(0, ANSWER_MAX) } : {}), ...(asks ? { asks: true } : {}) };
  else return 'none';
  if (ID.test(String(agent))) body.agent = agent;
  return ok(await call(fetchFn, stepUrl(env, repoId, id), entry.token, { method: 'POST', body: JSON.stringify(body) })) ? 'sent' : 'not sent';
}

module.exports = { handOff, stopOne, ghLogin, WAITING, TEXT_MAX, ANSWER_MAX, LIMIT_MS, readWaiting, cleanOpen, look, ask, hand, say, waiting, markText, stopText };
