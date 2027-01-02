'use strict';
// sipnship keys --request FILE
//
// The one page where a builder pastes a password or key, on their own computer (specs/049-secrets-once). The request
// file names what is needed, where each goes, and never holds a value. The page shows a box for each name that shows
// nothing typed; "Do these steps" does the fixed steps it lists: set at the hosting service and set for the checks
// (keys-steps.js), and "save for this computer": the named value in the project's own .env, refused while git would
// save that file with the code. A value is held in this process only while the steps run: it is never printed,
// logged, put on a command line or sent to SipNShip.

const crypto = require('crypto');
const fs = require('fs');
const http = require('http');
const path = require('path');
const { execFileSync, spawn } = require('./child');
const steps = require('./keys-steps');

const NAME = /^[A-Z][A-Z0-9_]{0,63}$/;
const MOST_VALUES = 10;
const VALUE_MAX = 4000;
const BODY_MAX = 50000;
const WAIT_MS = 15 * 60 * 1000;
// Where a value can go, in the order the steps are done: the ones that can be refused first, saving here last.
const PLACES = {
  host: { step: 'Set at the hosting service', happens: 'Set at your hosting service.', done: 'Set at the hosting service' },
  checks: { step: 'Set for the checks', happens: "Set as a secret for your project's checks on GitHub.", done: 'Set for the checks' },
  computer: { step: 'Save for this computer', happens: "Saved in this project's private settings file on this computer.", done: 'Saved on this computer' },
};
const usesOf = (v) => v.use || ['computer'];
const HOST_KEY = '__hosting_key';
const NOT_IGNORED = "Git would save this project's .env file with the code, so nothing was saved. Ask your agent to add .env to .gitignore, then open this page again.";

const defaultOpen = (url) => {
  const [cmd, args] = process.platform === 'win32' ? ['cmd', ['/c', 'start', '', url]] : process.platform === 'darwin' ? ['open', [url]] : ['xdg-open', [url]];
  try { spawn(cmd, args, { stdio: 'ignore', detached: true }).unref(); } catch { /* the address is printed too */ }
};

const only = (o, keys) => !!o && typeof o === 'object' && !Array.isArray(o) && Object.keys(o).every((k) => keys.includes(k));
const line = (v, max) => typeof v === 'string' && v.trim() !== '' && v.length <= max && !/[\r\n]/.test(v);

/**
 * The request as read from its file: the change's title and, for each value, its name, what it is, and where to find
 * it. Anything else in it is refused, so a request cannot carry a value or a step of its own. Returns { request } or
 * { problem }.
 */
function readRequest(text) {
  let r;
  try { r = JSON.parse(text); } catch { return { problem: 'The request is not readable JSON.' }; }
  if (!only(r, ['change', 'values']) || !line(r.change, 160)) return { problem: 'A request holds "change" (the title) and "values", and nothing else.' };
  if (!Array.isArray(r.values) || !r.values.length || r.values.length > MOST_VALUES) return { problem: `A request names between 1 and ${MOST_VALUES} values.` };
  const seen = new Set();
  for (const v of r.values) {
    if (!only(v, ['name', 'what', 'where', 'find', 'use'])) return { problem: 'Each value holds "name", "what", "where", "find" and "use", and never the value itself.' };
    if (v.use !== undefined && !(Array.isArray(v.use) && v.use.length && new Set(v.use).size === v.use.length && v.use.every((u) => Object.prototype.hasOwnProperty.call(PLACES, u)))) return { problem: '"use" lists where the value goes: "computer", "host", "checks".' };
    if (typeof v.name !== 'string' || !NAME.test(v.name) || seen.has(v.name)) return { problem: 'Each name is different, in capital letters, digits and underscores, such as DATABASE_URL.' };
    seen.add(v.name);
    if (!line(v.what, 300)) return { problem: `Say what ${v.name} is, in "what".` };
    if (v.find !== undefined && !line(v.find, 300)) return { problem: `"find" for ${v.name} is one short line.` };
    if (v.where !== undefined && !(line(v.where, 500) && v.where.startsWith('https://'))) return { problem: `"where" for ${v.name} is an https link.` };
  }
  return { request: r };
}

/** Whether git leaves the project's .env out of what it saves. A file already saved, or no git project, is not left out. */
function envLeftOut(root) {
  try { execFileSync('git', ['-C', root, 'check-ignore', '-q', '.env'], { stdio: 'ignore' }); return true; } catch { return false; }
}

const envFile = (root) => path.join(root, '.env');
const readEnv = (root) => { try { return fs.readFileSync(envFile(root), 'utf8'); } catch (e) { if (e.code === 'ENOENT') return ''; throw e; } };
const lineOf = (name) => new RegExp(`^\\s*(?:export\\s+)?${name}\\s*=\\s*(.*)$`);

/** The names the project's .env already gives a value. Only the names leave this function. */
function savedNames(root, names) {
  const lines = readEnv(root).split(/\r?\n/);
  return names.filter((n) => lines.some((l) => { const m = lineOf(n).exec(l); return !!m && !['', '""', "''"].includes(m[1].trim()); }));
}

/** The saved value of a name, only where its line reads back exactly as this page writes one; else undefined. */
function savedValue(root, name) {
  const held = readEnv(root).split(/\r?\n/).map((l) => lineOf(name).exec(l)).filter(Boolean).pop();
  if (!held) return undefined;
  const raw = held[1].trim();
  const value = /^'[^']*'$|^"[^"\\$`]*"$/.test(raw) ? raw.slice(1, -1) : raw;
  return value && quoted(value) === raw ? value : undefined;
}

/** The value as a settings file holds it, or undefined when it cannot be held there safely. */
function quoted(value) {
  if (/[\r\n\0]/.test(value)) return undefined;
  if (/^[A-Za-z0-9_\-./:@%+=,~]+$/.test(value)) return value;
  if (!value.includes("'")) return `'${value}'`;
  return /["\\$`]/.test(value) ? undefined : `"${value}"`;
}

/**
 * Saves each name's value in the project's .env, replacing that name's line and keeping every other line as it was.
 * Returns what went wrong in plain words, or undefined. Nothing is written unless all of it can be.
 */
function saveForThisComputer(root, values) {
  if (!envLeftOut(root)) return NOT_IGNORED;
  try {
    if (fs.existsSync(envFile(root)) && fs.lstatSync(envFile(root)).isSymbolicLink()) return "This project's .env is a link to another file, so nothing was saved.";
    const text = readEnv(root);
    const eol = text.includes('\r\n') ? '\r\n' : '\n';
    const lines = text === '' ? [] : text.replace(/\r?\n$/, '').split(/\r?\n/);
    for (const [name, value] of Object.entries(values)) {
      const held = quoted(value);
      if (held === undefined) return `The value for ${name} has characters a settings file cannot hold, so nothing was saved.`;
      const at = lines.findIndex((l) => lineOf(name).test(l));
      if (at >= 0) {
        const was = lineOf(name).exec(lines[at])[1].trim();
        // A value that runs over several lines is not cut in half.
        if (/^["']/.test(was) && was.indexOf(was[0], 1) < 0) return `${name} is written over several lines in .env, so nothing was saved. Remove it there, then open this page again.`;
      }
      for (let i = lines.length - 1; i > at && at >= 0; i--) if (lineOf(name).test(lines[i])) lines.splice(i, 1);
      if (at >= 0) lines[at] = `${name}=${held}`;
      else lines.push(`${name}=${held}`);
    }
    fs.writeFileSync(envFile(root), lines.join(eol) + eol, { mode: 0o600 });
  } catch {
    return "This project's .env file could not be written, so nothing was saved.";
  }
  return undefined;
}

const esc = (s) => String(s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const BUTTON = 'font:inherit;padding:.6rem 1.2rem';

function page(title, body) {
  return `<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>${esc(title)}</title><body style="font:16px/1.5 system-ui,sans-serif;max-width:34rem;margin:3rem auto;padding:0 16px">${body}</body>`;
}

function keysPage(request, saved, action, ready) {
  const boxes = request.values.map((v) => {
    const has = saved.includes(v.name);
    const where = v.where ? `<a href="${esc(v.where)}" target="_blank" rel="noopener noreferrer">Open the page it is on</a>. ` : '';
    return `<fieldset style="border:0;padding:0;margin:1.5rem 0"><label><strong>${esc(v.name)}</strong><br>${esc(v.what)}<br>${where}${v.find ? esc(v.find) : ''}
<input type="password" name="${esc(v.name)}" autocomplete="off"${has ? '' : ' required'} placeholder="${has ? 'Already saved on this computer. Paste only to change it.' : 'Paste it here'}" style="font:inherit;padding:.5rem;width:100%;box-sizing:border-box"></label></fieldset>`;
  }).join('\n');
  const asked = Object.keys(PLACES).filter((p) => request.values.some((v) => usesOf(v).includes(p)));
  const hostKey = ready.needsHostKey ? `<fieldset style="border:0;padding:0;margin:1.5rem 0"><label><strong>Your ${esc(ready.host.label)} key</strong><br>${esc(ready.host.label)}'s tool is not signed in on this computer. This key signs it in for these steps only, and is not kept.
<input type="password" name="${HOST_KEY}" autocomplete="off" required placeholder="Paste it here" style="font:inherit;padding:.5rem;width:100%;box-sizing:border-box"></label></fieldset>` : '';
  const list = asked.map((p) => `<li>${esc(PLACES[p].step)}: ${esc(request.values.filter((v) => usesOf(v).includes(p)).map((v) => v.name).join(', '))}</li>`).join('');
  const lead = asked.length === 1 && asked[0] === 'computer' ? 'These stay on this computer. SipNShip does not receive them' : 'These go only to the places listed below. SipNShip does not receive them';
  return page(`Add your keys for ${request.change}`, `<h1>Add your keys for ${esc(request.change)}</h1>
<p>${lead}, and what you type here is not shown to your agent.${asked.includes('computer') ? ' A value saved on this computer is in a file that other programs on it can open.' : ''}</p>
<form id="f">${boxes}${hostKey}
<p>What happens when you press the button:</p><ol>${list}</ol>
<p><button type="submit" style="${BUTTON}">Do these steps</button> <button type="button" id="later" style="${BUTTON}">Not now</button></p>
</form>
<script>
const send = async (body) => {
  for (const b of f.querySelectorAll('button')) b.disabled = true;
  const res = await fetch(${JSON.stringify(action)}, { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(body) });
  document.body.innerHTML = await res.text();
};
f.addEventListener('submit', (e) => {
  e.preventDefault();
  const values = {};
  for (const i of f.querySelectorAll('input')) { values[i.name] = i.value; i.value = ''; }
  send({ values });
});
later.addEventListener('click', () => send({ later: true }));
</script>`);
}

/**
 * Does the steps the request lists. Returns { lines } of what was done and, where a step failed, { wrong } naming it
 * and what was left undone. A value is held only in the arguments here; no tool's output is read.
 */
function doSteps(root, request, typed, held, ready, tools) {
  const lines = [];
  const namesFor = (p) => request.values.filter((v) => usesOf(v).includes(p)).map((v) => v.name);
  const asked = Object.keys(PLACES).filter((p) => namesFor(p).length);
  for (const [i, place] of asked.entries()) {
    const set = [];
    let why = '';
    if (place === 'computer') {
      const save = Object.fromEntries(namesFor(place).filter((n) => n in typed).map((n) => [n, typed[n]]));
      why = (Object.keys(save).length && saveForThisComputer(root, save)) || '';
      if (!why) set.push(...namesFor(place));
    } else {
      for (const n of namesFor(place)) {
        const ok = place === 'host' ? steps.setAtHost(ready, n, held[n], tools) : steps.setForChecks(ready, root, n, held[n], tools);
        if (!ok) { why = `${place === 'host' ? `${ready.host.label}'s tool` : "GitHub's tool"} would not set ${n}. Check the value and that you are signed in to an account that can change this project, then open this page again.`; break; }
        set.push(n);
      }
    }
    if (set.length) lines.push(`${PLACES[place].done}: ${set.join(', ')}.`);
    if (why) {
      const left = asked.slice(i + 1).map((p) => PLACES[p].step.toLowerCase());
      return { lines, wrong: `Not finished: ${why}${left.length ? ` Not done: ${left.join(', ')}.` : ''}` };
    }
  }
  return { lines };
}

/**
 * Opens the page and waits for its one press. The address holds a word made for this run, and only this computer's
 * own page is answered. Resolves to the exit code: 0 done, 1 not saved, 2 nothing entered or no usable request.
 */
async function keys({ request: file, root, out = process.stdout, cwd = process.cwd(), open = defaultOpen, timeoutMs = WAIT_MS, onListening, env = process.env, run, find } = {}) {
  if (!file) { out.write('Name the request: sipnship keys --request FILE\n'); return 2; }
  let text;
  try { text = fs.readFileSync(path.resolve(cwd, file), 'utf8'); } catch { out.write('The request file could not be read.\n'); return 2; }
  const { request, problem } = readRequest(text);
  if (problem) { out.write(`${problem}\n`); return 2; }
  const dir = root || require('./wake').mainRoot(cwd);
  const uses = new Set(request.values.flatMap(usesOf));
  if (uses.has('computer') && !envLeftOut(dir)) { out.write(`${NOT_IGNORED}\n`); return 1; }
  const tools = { env, ...(run && { run }), ...(find && { find }) };
  const ready = steps.prepare(dir, uses, tools);
  if (ready.problem) { out.write(`${ready.problem} Nothing was changed.\n`); return 1; }
  const names = request.values.map((v) => v.name);
  const action = `/${crypto.randomBytes(16).toString('hex')}`;

  let finish;
  const done = new Promise((r) => { finish = r; });
  let pressed = false;
  let port;
  const server = http.createServer(async (req, res) => {
    const send = (status, html, result) => {
      res.writeHead(status, { 'content-type': 'text/html; charset=utf-8', 'cache-control': 'no-store', 'referrer-policy': 'no-referrer', 'x-frame-options': 'DENY', connection: 'close' });
      res.end(html, () => { if (result) finish(result); });
    };
    const own = `127.0.0.1:${port}`;
    if (req.headers.host !== own || req.url !== action || (req.headers.origin && req.headers.origin !== `http://${own}`)) return send(404, page('Not here', '<p>Nothing here.</p>'));
    if (req.method === 'GET') return send(200, keysPage(request, savedNames(dir, names), action, ready));
    if (req.method !== 'POST' || req.headers['content-type'] !== 'application/json' || pressed) return send(404, page('Not here', '<p>Nothing here.</p>'));
    let body = '';
    let got;
    try {
      req.setEncoding('utf8');
      for await (const chunk of req) { body += chunk; if (body.length > BODY_MAX) throw new Error('too long'); }
      got = JSON.parse(body);
    } catch { return send(400, '<p>That could not be read. Nothing was saved.</p>'); }
    if (got && got.later === true) { pressed = true; return send(200, '<p>Nothing was saved. You can close this page.</p>', { code: 2, say: 'Not now: nothing was saved.' }); }
    const values = {};
    for (const name of names) {
      const v = got && got.values && typeof got.values[name] === 'string' ? got.values[name].trim() : '';
      if (v.length > VALUE_MAX) return send(400, `<p>The value for ${esc(name)} is too long. Nothing was saved.</p>`);
      if (v) values[name] = v;
    }
    const hostKey = ready.needsHostKey && got && got.values && typeof got.values[HOST_KEY] === 'string' ? got.values[HOST_KEY].trim() : '';
    const held = {};
    for (const v of request.values) {
      if (v.name in values) held[v.name] = values[v.name];
      else if (usesOf(v).some((u) => u !== 'computer')) held[v.name] = savedValue(dir, v.name);
    }
    const missing = request.values.filter((v) => !held[v.name] && !(usesOf(v).join() === 'computer' && savedNames(dir, names).includes(v.name))).map((v) => v.name);
    if (ready.needsHostKey && !hostKey) missing.push(`your ${ready.host.label} key`);
    pressed = true;
    if (missing.length || hostKey.length > VALUE_MAX) {
      const say = missing.length ? `Nothing was entered for ${missing.join(', ')}. Nothing was changed.` : 'That hosting key is too long. Nothing was changed.';
      return send(200, `<p>${esc(say)}</p>`, { code: 2, say });
    }
    const done = doSteps(dir, request, values, held, ready, { ...tools, hostKey });
    const lines = done.lines.map((l) => `<li>${esc(l)}</li>`).join('');
    const say = [...done.lines, ...(done.wrong ? [done.wrong] : [])].join(' ');
    return send(200, done.wrong ? `${lines ? `<p>Done:</p><ul>${lines}</ul>` : ''}<p>${esc(done.wrong)}</p>` : `<h1>Done</h1><ul>${lines}</ul><p>You can close this page. The values are not shown again.</p>`, { code: done.wrong ? 1 : 0, say });
  });
  await new Promise((r) => server.listen(0, '127.0.0.1', r));
  port = server.address().port;
  const url = `http://127.0.0.1:${port}${action}`;
  if (onListening) onListening(url);
  out.write(`A page is opening on this computer to take your keys: ${url}\n`);
  open(url);
  const timer = setTimeout(() => finish({ code: 2, say: 'Nothing came back in fifteen minutes, so nothing was saved. Run the command again when you are ready.' }), timeoutMs);
  const result = await done;
  clearTimeout(timer);
  server.close();
  if (server.closeAllConnections) server.closeAllConnections();
  out.write(`${result.say}\n`);
  return result.code;
}

module.exports = { keys, readRequest, saveForThisComputer, savedNames, quoted };
