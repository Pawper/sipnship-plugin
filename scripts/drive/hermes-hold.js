'use strict';
// A Hermes job that ends with the project's git settings different from before leaves them changed. Git runs the commands those
// settings name, so the next job's first `git status` would run what the first left. This keeps what the project's settings were
// and what they became, in the rounds' own lasting folder (never the project, never the job's copy, never a temporary folder a
// reboot empties), and says no Hermes job starts there, and no git runs there, while a setting the job added or changed still has
// the value the job left.
//
// Everything here is plain reads of the settings files (no git command at all) and one note of our own. The settings are never
// written, put back or edited by SipNShip.
//
// What is held, and what lets go. The hold is by what the job changed, not by the whole file: ordinary git in the project writes
// its config all the time (a push with -u or a new branch adds branch.NAME.remote, a remote or a worktree adds its lines), and that
// is not the job's change. Each setting, attributes line or hook the job ADDED or CHANGED is a fact "this still has the value the
// job left". The hold stays while any one of those still holds, and lets go when every one is gone or different: put back by hand,
// or changed on purpose after the set-aside. What the job REMOVED is kept in the record and said, but does not hold by itself: a
// removed setting cannot run a command, and holding for a setting nobody is able to see would never end. The hold is keyed by the
// repository's common git folder, so it is found from any worktree of the same repository.

const crypto = require('crypto');
const fs = require('fs');
const path = require('path');
const { gitDirs, sha } = require('./hermes-guard.js');

/** The rounds' lasting folder (SIPNSHIP_HERMES_ROUNDS_HOME names another, as for the rest of the round's state). */
const holdsFolder = () => path.join(require('../../console/hermes-install.js').roundsRoot(), 'holds');

const holdFile = (root) => {
  const g = gitDirs(root);
  let key = path.resolve(g.common || root);
  try { key = fs.realpathSync.native(key); } catch { /* as given */ }
  return path.join(holdsFolder(), `${crypto.createHash('sha1').update(key).digest('hex').slice(0, 16)}.json`);
};

/** The files git reads its commands from, for the project's repository: their text (hooks: their hash), by plain reads. */
function settingsOf(root) {
  const g = gitDirs(root);
  const out = {};
  if (!g.dir) return out;
  const read = (label, f) => { try { out[label] = fs.readFileSync(f, 'utf8'); } catch { /* not there */ } };
  read('config', path.join(g.common, 'config'));
  read('config.worktree', path.join(g.dir, 'config.worktree'));
  read('attributes', path.join(g.common, 'info', 'attributes'));
  try { for (const n of fs.readdirSync(path.join(g.common, 'hooks')).sort()) out[`hook:${n}`] = sha(path.join(g.common, 'hooks', n)); } catch { /* none */ }
  return out;
}

/** The setting names in a git config text, each with its value: [section "sub"] and key lines, read as text. */
function keysOf(text) {
  const out = {};
  let section = '';
  for (const raw of String(text || '').split(/\r?\n/)) {
    const s = raw.match(/^\s*\[([^\s\]"]+)(?:\s+"([^"]*)")?\s*\]/);
    if (s) { section = s[2] === undefined ? s[1].toLowerCase() : `${s[1].toLowerCase()}.${s[2]}`; continue; }
    const k = raw.match(/^\s*([A-Za-z][\w-]*)\s*(?:=\s*(.*))?$/);
    if (k && section) out[`${section}.${k[1].toLowerCase()}`] = (k[2] || '').trim();
  }
  return out;
}

const linesOf = (text) => new Set(String(text || '').split(/\r?\n/).map((l) => l.trim()).filter(Boolean));

/** The remotes a config text names: [remote "NAME"] sections. */
const remotesOf = (text) => new Set(Object.keys(keysOf(text)).map((k) => (k.match(/^remote\.(.+)\.[^.]+$/) || [])[1]).filter(Boolean));

/**
 * Lines ordinary git writes by itself (a push with -u, a tracking branch) that cannot run a command: branch.NAME.remote naming "." or a
 * remote the config already had, and branch.NAME.merge naming a branch (refs/heads/...). They are kept in the record and never said or
 * held. Anything else, including a branch.NAME.remote that is a URL or a remote the config did not have, is held as any other setting.
 */
function harmlessLine(key, value, wasText) {
  if (/^branch\..+\.remote$/.test(key)) return value === '.' || remotesOf(wasText).has(value);
  if (/^branch\..+\.merge$/.test(key)) return /^refs\/heads\//.test(value);
  return false;
}

/** What a job changed: { added: facts for what it added or changed (these hold), removed: names of what it took away, harmless: lines of git's own (kept, not said) }. */
function changesOf(was, became) {
  const added = [];
  const removed = [];
  const harmless = [];
  for (const label of new Set([...Object.keys(was), ...Object.keys(became)])) {
    if (was[label] === became[label]) continue;
    if (label === 'config' || label === 'config.worktree') {
      const a = keysOf(was[label]);
      const b = keysOf(became[label]);
      for (const k of new Set([...Object.keys(a), ...Object.keys(b)])) {
        if (a[k] === b[k]) continue;
        if (b[k] === undefined) removed.push(`${k} was removed`);
        else if (label === 'config' && harmlessLine(k, b[k], was.config)) harmless.push(`${k} = ${b[k]}`);
        else added.push({ label, id: k, value: b[k], words: `${k} was ${a[k] === undefined ? 'added' : 'changed'}` });
      }
    } else if (label === 'attributes') {
      const a = linesOf(was[label]);
      const b = linesOf(became[label]);
      for (const l of b) if (!a.has(l)) added.push({ label, id: l, value: '', words: 'a line was added to the project\'s attributes file' });
      for (const l of a) if (!b.has(l)) removed.push('a line was removed from the project\'s attributes file');
    } else {
      const name = label.slice(5);
      if (became[label] === undefined) removed.push(`the ${name} hook was removed`);
      else added.push({ label, id: name, value: became[label], words: `the ${name} hook was ${was[label] === undefined ? 'added' : 'changed'}` });
    }
  }
  return { added, removed, harmless };
}

/** Does the project's settings, as they are now, still have what the job left for this one fact? */
function stillHas(current, f) {
  if (f.label === 'config' || f.label === 'config.worktree') return keysOf(current[f.label])[f.id] === f.value;
  if (f.label === 'attributes') return linesOf(current.attributes).has(f.id);
  return current[f.label] === f.value;
}

/**
 * A job ended with the project's settings different: keep what they were, what they became and the facts that hold. Returns
 * { held: true } when a hold was written, { held: false } when the job added or changed nothing (or changed only its own copy),
 * and { held: true, failed } when it had to be written and could not be, which the caller says plainly.
 */
function record(root, was, became) {
  const { added, removed, harmless } = changesOf(was, became);
  if (!added.length) return { held: false };
  const file = holdFile(root);
  try {
    fs.mkdirSync(path.dirname(file), { recursive: true });
    fs.writeFileSync(file, JSON.stringify({ root: path.resolve(root), at: new Date().toISOString(), was, became, facts: added, removed, harmless, said: false }));
  } catch (e) { return { held: true, failed: e.code || 'the note could not be written' }; }
  return { held: true };
}

/**
 * Does the project's own settings still hold what a set-aside job left? { holding: false } when there is no hold, or every setting
 * the job added or changed is gone or different: the hold is then moved aside (never deleted) and rounds go on by themselves.
 * { holding: true, sentence, first }: `first` once only, and only for a caller that says it (`say`); that call marks it said.
 */
function check(root, { say = false } = {}) {
  const file = holdFile(root);
  let held;
  try { held = JSON.parse(fs.readFileSync(file, 'utf8')); } catch { return { holding: false }; }
  if (!held || !Array.isArray(held.facts)) return { holding: false };
  const now = settingsOf(root);
  const still = held.facts.filter((f) => stillHas(now, f));
  if (!still.length) {
    try { fs.renameSync(file, `${file}.cleared-${Date.now()}`); } catch { /* left; read as cleared next time too */ }
    return { holding: false };
  }
  const first = !held.said;
  if (first && say) { try { fs.writeFileSync(file, JSON.stringify({ ...held, said: true })); } catch { /* said again next look */ } }
  const what = still.map((f) => f.words).slice(0, 6);
  const sentence = `Git's own settings in this project changed while a Hermes job ran (${what.join('; ')}), so that job was set aside and no Hermes job will start here, and no git command will be run here by it, until you have looked. Nothing was changed back for you. Hermes goes on by itself once ${still.length === 1 ? 'that setting is' : 'those settings are'} removed or changed.`;
  return { holding: true, first, sentence, changes: what };
}

module.exports = { holdFile, holdsFolder, settingsOf, changesOf, record, check };
