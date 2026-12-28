'use strict';
/**
 * The machine's half of allowing a changed copy without a passkey (spec 012,
 * "The administrator prompt"): the listener hears the phone's ask on its read
 * of open requests, shows its own window, then Windows asks, and only a helper
 * running as administrator can sign with the machine key. The key is made at
 * an administrator prompt the builder already answers, never at this one, so a
 * copy cannot make itself a key and use it at once. Windows only.
 */
const fs = require('fs');
const path = require('path');

const SCRIPT = path.join(__dirname, '..', 'scripts', 'machine', 'exemption-key.ps1');
const PROMPT_WAIT_MS = 10 * 60000;

const folder = (env) => (env.ProgramData ? path.join(env.ProgramData, 'sipnship-machine-key') : undefined);

function readLine(file) {
  try { return fs.readFileSync(file, 'utf8').trim(); } catch { return ''; }
}

/** The public half of this machine's key, or '' when none was made. */
const publicKey = (env) => (folder(env) ? readLine(path.join(folder(env), 'machine-key.pub')) : '');

const encode = (value) => Buffer.from(JSON.stringify(value), 'utf8').toString('base64');

/** The listener's administrator runs, each making the key first while there is none: no second prompt. */
function withKey(elevated, { env = process.env, platform = process.platform } = {}) {
  return (file, args, timeoutMs) => {
    if (platform !== 'win32' || !folder(env) || publicKey(env)) return elevated(file, args, timeoutMs);
    return elevated(SCRIPT, ['-Action', 'wrap', '-Payload', encode({ file, args })], timeoutMs);
  };
}

/** What the service sent, or undefined unless every part has its own shape. */
function readAsk(header) {
  try {
    const a = JSON.parse(Buffer.from(header, 'base64url').toString('utf8'));
    const ok = typeof a.machine === 'string' && a.machine.length > 0 && a.machine.length <= 80 && !/[\u0000-\u001f\u007f]/.test(a.machine)
      && /^[0-9a-f]{64}$/.test(a.fingerprint) && /^[A-Za-z0-9_-]{16,128}$/.test(a.nonce) && Number.isFinite(Date.parse(a.until));
    return ok ? { machine: a.machine, fingerprint: a.fingerprint, until: a.until, nonce: a.nonce } : undefined;
  } catch { return undefined; }
}

const sentenceFor = (until) => `SipNShip: you asked from your phone to run a copy of the plugin on this machine that was not published, until ${new Date(until).toLocaleString('en-US', { month: 'short', day: 'numeric', hour: 'numeric', minute: '2-digit' })}. If you did not ask, say No. If you say Yes, Windows will ask once more.`;

// Sent once per process and asked once per ask; a No is not asked again.
const sent = new Set();
const answered = new Set();

async function send(url, token, body) {
  const res = await fetch(url, { method: 'POST', headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json' }, body: JSON.stringify(body), signal: AbortSignal.timeout(15000) });
  await res.text();
  return res.status;
}

/** Tells the service this machine's public half; a refusal or an unreached service is tried again next time. */
async function register(entry, url, env) {
  const key = publicKey(env);
  const id = `${url}\n${entry.token}\n${key}`;
  if (!key || sent.has(id)) return;
  try { if ((await send(`${url}/exemption-key`, entry.token, { publicKey: key })) === 200) sent.add(id); } catch { /* next time */ }
}

/** One ask, from the window to the signed answer. Returns what became of it. */
async function answer(entry, ask, url, { env, say, elevated, askWindow = require('./ask-window').askWindow, current = () => require('./plugin-versions').fingerprintOf(path.join(__dirname, '..')) }) {
  if (answered.has(ask.nonce)) return 'already';
  answered.add(ask.nonce);
  if (!publicKey(env)) return 'no-key';
  if (current() !== ask.fingerprint) { say('The files of the plugin changed after you asked, so nothing was asked here. Ask again from your phone.'); return 'changed-since'; }
  if (!askWindow({ machine: ask.machine, env, sentence: sentenceFor(ask.until), title: `SipNShip: allow a changed copy on ${ask.machine}?` })) return 'no';
  // The copy only an administrator can change does the signing; this one only when there is none.
  const kept = path.join(folder(env), 'exemption-key.ps1');
  const file = path.join(folder(env), 'signature.txt');
  const before = readLine(file);
  const code = elevated(fs.existsSync(kept) ? kept : SCRIPT, ['-Action', 'sign', '-Payload', encode(ask)], PROMPT_WAIT_MS);
  const signature = readLine(file);
  if (code !== 0 || !signature || signature === before) return 'not-signed';
  const status = await send(`${url}/exemption`, entry.token, { nonce: ask.nonce, signature }).catch(() => 0);
  say(status === 200 ? 'Allowed: SipNShip accepted the answer from this machine.' : 'SipNShip did not accept the answer, so nothing was allowed. Ask again from your phone.');
  return status === 200 ? 'allowed' : 'refused';
}

/** After a read of the open requests: send the public half, and answer an ask it carried. */
async function heard(entry, read, io) {
  const url = `${require('./brief-send').base(io.env)}/v1/repos/${entry.repoId}/machine`;
  await register(entry, url, io.env);
  const ask = read.ask && readAsk(read.ask);
  return ask ? answer(entry, ask, url, io) : undefined;
}

/**
 * A changed copy's listener that did not start stays only to hear an ask and the exemption it makes: it carries out
 * nothing. Returns when the exemption ends, or undefined when the listener is turned off or cannot be allowed here.
 */
async function waitForAllow({ env, say, sleep, pollMs, entries, stillOn, standing, platform = process.platform, ...io }) {
  if (platform !== 'win32' || !publicKey(env)) return undefined;
  say('It carries out nothing, and waits only for you to allow this copy from your phone.');
  const base = require('./brief-send').base(env);
  while (stillOn()) {
    for (const entry of entries()) {
      try {
        const res = await fetch(`${base}/v1/repos/${entry.repoId}/machine/requests/open`, { headers: { authorization: `Bearer ${entry.token}` }, signal: AbortSignal.timeout(15000) });
        await res.text();
        if (res.status === 200) await heard(entry, { ask: res.headers.get('x-sipnship-exemption-ask') }, { ...io, env, say });
      } catch { /* not reached: nothing is allowed */ }
    }
    const until = await standing();
    if (until) return until;
    await sleep(pollMs);
  }
  return undefined;
}

module.exports = { SCRIPT, publicKey, withKey, readAsk, heard, waitForAllow };
