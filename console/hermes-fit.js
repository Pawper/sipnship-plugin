'use strict';
// Which one approved issue a Hermes agent could take (specs/039-agentic-workflows, #4201). Software, never a model:
// the issue's words are data, read only by the fixed rules below. A job is fit when the issue is open, ready and
// approved, says in its Touches line which files it changes, names at most three ordinary source or test files (never a
// folder, never an area), and has nothing in it about signing in, money, deleting or what agents may do. When one is
// left for Claude, the reason is said in plain words, once per issue and reason. Nothing here reads or writes GitHub.

const MAX_FILES = 3;
const CODE = /\.(js|mjs|cjs|ts|tsx|jsx|css|html|py)$/i;
const OUTSIDE = /(^|\/)(\.github|\.claude|\.git|node_modules|hooks|migrations?)(\/|$)|^scripts\/ci\/|(^|\/)(package(-lock)?\.json|pnpm-lock\.yaml)$/i;
const SENSITIVE_PATH = /sign-?in|sign-?up|login|auth|token|secret|credential|password|billing|stripe|payment|permission|guard|delet/i;

// Words in an issue that make it more than a small change. Each is a plain reason a builder would give themselves.
const SENSITIVE_WORDS = [
  [/sign[- ]?in|sign[- ]?out|sign[- ]?up|log[- ]?in|pass ?words?|credentials?|oauth|\btokens?\b|\bsecrets?\b|api keys?/i, 'signing in'],
  [/billing|stripe|payments?|invoices?|refunds?|pricing|\bprices?\b|\bmoney\b|subscriptions?|\bcharg(e|es|ed|ing)\b|\$\d/i, 'money'],
  [/\bdelet(e|es|ed|ing|ion)\b|\bpurg(e|es|ed|ing)\b|\bwip(e|es|ed|ing)\b|\bdrop (the )?tables?\b/i, 'deleting'],
  [/permissions?|allow-?lists?|\bhooks?\b|guardrails?|agents? (may|can|are allowed|is allowed|should be allowed)|what (an |the )?agents?\b/i, 'what agents may do'],
];

const SAY = {
  'not-approved': 'It is not part of an approved round.',
  'not-ready': 'It is not ready.',
  closed: 'It is closed.',
  change: 'It is a change, not an issue.',
  'no-files': 'It does not say which files it changes, so the size of the job cannot be known.',
  folder: 'It names a folder or an area, not the files it changes, so the size of the job cannot be known.',
  'too-many': `It changes more than three files.`,
  'not-ordinary-file': 'It touches a file that is not an ordinary source or test file.',
  sensitive: 'It is about signing in, money, deleting or what agents may do.',
  'set-aside': "A Hermes agent worked on it twice, but the project's own folder changed while it worked, so SipNShip could not be sure the work was only the agent's and set it aside both times.",
  'not-started': 'A Hermes agent could not be started for it twice, so it is left for Claude.',
  failed: 'A Hermes agent tried it and could not finish, so it will not be tried again until the words change.',
  'local-failed': 'The local model on your computer could not finish this one, so it goes to the next helper on the list. The next job tries the local model again.',
};

/** The files named by the first Touches line near the top of the body, or null when there is none. */
function touchedFiles(body) {
  const lines = String(body || '').split(/\r?\n/).slice(0, 12);
  const line = lines.find((l) => /^\s*touches:/i.test(l));
  if (line === undefined) return null;
  return line.replace(/^\s*touches:/i, '').split(/[\s,]+/).map((t) => t.replace(/^`+|`+$/g, '')).filter(Boolean);
}

// A file that steers tools, though it ends in .ts or .js: any *.config.* and any dotfile (.eslintrc.js).
const STEERS_TOOLS = /^\.|\.config\./i;

/** "state:ready", "state: Ready" and "ready" are one State, read the way the core reads a State (stateNames). */
function isReady(labels) {
  return (labels || []).some((l) => String(typeof l === 'string' ? l : l && l.name).trim().toLowerCase().replace(/^state:\s*/, '').replace(/[\s_]+/g, '-') === 'ready');
}

const unfit = (reason, note) => ({ fit: false, reason, say: SAY[reason], note });

/** One issue against the rule. `approved` is the list of issue numbers the drive's approval gives. */
function fitJob(issue, { approved = [] } = {}) {
  if (!issue || issue.pull) return unfit('change', false);
  if (!issue.open) return unfit('closed', false);
  if (!isReady(issue.labels)) return unfit('not-ready', false);
  if (!approved.includes(issue.number)) return unfit('not-approved', false);
  const files = touchedFiles(issue.body);
  if (!files || !files.length) return unfit('no-files', true);
  // A name with no file ending is a folder or an area: it is never opened up into the files under it.
  if (files.some((f) => /[\\/]$/.test(f) || !/\.[A-Za-z0-9]+$/.test(f.split('/').pop()))) return unfit('folder', true);
  if (files.length > MAX_FILES) return unfit('too-many', true);
  if (files.some((f) => /^([A-Za-z]:|\/)/.test(f) || f.split(/[\\/]/).includes('..') || !CODE.test(f) || OUTSIDE.test(f.replace(/\\/g, '/')) || STEERS_TOOLS.test(f.split(/[\\/]/).pop()))) return unfit('not-ordinary-file', true);
  if (files.some((f) => SENSITIVE_PATH.test(f))) return unfit('sensitive', true);
  const text = `${issue.title || ''}\n${issue.body || ''}`;
  if (SENSITIVE_WORDS.some(([re]) => re.test(text))) return unfit('sensitive', true);
  return { fit: true, files };
}

const marker = (reason) => `<!-- sipnship:left-for-claude ${reason} -->`;

/** The note an issue gets when it is left for Claude: plain words, no number, the hidden mark so it is said once. */
function leftNote(reason, kept) {
  // A job the local model could not finish is not Claude's yet: it moves along the list (spec 044, rule 3).
  if (reason === 'local-failed') return { reason, body: `${SAY[reason]}${keptWords(kept)} Nothing is wrong.\n${marker(reason)}` };
  return { reason, body: `SipNShip left this one for Claude. ${SAY[reason] || ''}${reason === 'failed' ? keptWords(kept) : ''} Nothing is wrong; a Hermes agent only takes small, clearly named changes.\n${marker(reason)}` };
}

const STOPPED = { steps: 'it used up its steps', time: 'it ran out of time', money: 'it reached its money limit', ended: 'it was ended before it answered' };

/**
 * What an unfinished round left, in SipNShip's own words, for the note on the issue (a round that changed no file leaves nothing to say). Only the
 * round's reason, the names of files it was allowed to write that hold no odd character, and the NAME of the folder its work is kept in (never its path,
 * which holds the account's name). The agent's own words are never here: they are kept in a file beside the work.
 */
function keptWords(kept) {
  if (!kept || !Array.isArray(kept.files) || !kept.files.length) return '';
  const files = kept.files.filter((f) => typeof f === 'string' && f.length < 200 && !/[\u0000-\u001f\u007f`]/.test(f)).slice(0, 8);
  if (!files.length) return '';
  const why = STOPPED[kept.reason] || 'it stopped before it answered';
  const folder = typeof kept.folder === 'string' && /^[A-Za-z0-9._-]+$/.test(kept.folder) ? kept.folder : '';
  return ` It stopped because ${why}, after changing ${files.map((f) => `\`${f}\``).join(', ')}. The work so far is kept on the computer that ran it${folder ? `, in a folder named ${folder}` : ''}${kept.lastWords ? ', with its last words beside it' : ''}, so whoever takes this next can start from it.`;
}

/** Whether one of an issue's comments already carries this reason's note. */
function alreadyNoted(comments, reason) {
  return (comments || []).some((c) => String(c).includes(marker(reason)));
}

/**
 * The one job to give a Hermes agent from the approved issues, and each approved issue left for Claude with its note and
 * whether that note is still to be posted. `comments` maps an issue number to its comment bodies. The first fit issue in the order `approved`
 * gives wins, which is the builder's own priority for the round.
 */
function pickJob(issues, { approved = [], comments = {} } = {}) {
  let pick = null;
  const left = [];
  for (const number of approved) {
    const issue = issues.find((i) => i.number === number);
    if (!issue) continue;
    const r = fitJob(issue, { approved });
    if (r.fit) { if (!pick) pick = { number: issue.number, files: r.files }; continue; }
    if (!r.note) continue;
    left.push({ number: issue.number, reason: r.reason, say: r.say, note: leftNote(r.reason), post: !alreadyNoted(comments[issue.number], r.reason) });
  }
  return { pick, left };
}

module.exports = { fitJob, pickJob, leftNote, alreadyNoted, touchedFiles, MAX_FILES };
