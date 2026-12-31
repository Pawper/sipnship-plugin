// settings.mjs: what a look reads from .claude/project-drive.json, in one Node start (specs/046, step 4, #6838).
//   node settings.mjs plan FILE [VARIABLE]
//     everything the plan takes from the file, one row each: "runners N", "maxAgents N", "maxMinutes N" only where the
//     file has them, "queueGlob PATH", "owner PHRASE" per ownerDecisions phrase, "priority NAME WHY" per priorities
//     entry, and "set KEY VALUE" per round choice. A missing file is a project with no choices.
//   node settings.mjs settings JSON [VARIABLE]     the round choices alone, "KEY VALUE" a row, each with its default:
//     unitsPerRound      the most units one round holds (default 2)
//     setAsideAfterReds  a pull request red this many times is set aside (default 2; 0 never)
//     summaryAt          local HH:MM for the once-a-day summary (default empty: no summary)
//     healthCommand      healthNote.command, which prints one number (default empty: no health note)
//     healthName         healthNote.name: what the number is, in plain words
//     healthAbove        healthNote.above: over this, a restart is recommended
//     dispatchModel      the model each unit's agent runs on; roundModel, the round's own (default empty)
//     dispatchEffort, roundEffort   the effort that goes with a model from the saved choice
//   node settings.mjs priorities JSON              "NAME WHY" a row, in the order written.
// VARIABLE is the saved choice of who does each kind of work (the repository variable SIPNSHIP_WORKFLOW_MODELS,
// specs/039-agentic-workflows). A model written by hand wins over the file's "workflowModels" line, which wins over the
// variable; an effort goes with the model it was chosen for, so one is never set beside a model written by hand.
// Nothing is written. The file is read by looking for each key's first appearance, as the shell's readers did, so a
// file that is not quite JSON still gives what it can.
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { pathToFileURL } from 'node:url';
import { rowsOut } from './tables.mjs';

const require = createRequire(import.meta.url);

// The text after "KEY": (the colon taken), or null.
const afterKey = (text, key) => {
  const at = text.indexOf(`"${key}"`);
  if (at < 0) return null;
  const rest = text.slice(at + key.length + 2);
  const colon = /^[ \t\r\n]*:[ \t\r\n]*/.exec(rest);
  return colon ? rest.slice(colon[0].length) : null;
};

export const jsonField = (text, key) => {
  const s = afterKey(text, key);
  if (s === null || s[0] !== '"') return '';
  let out = '';
  for (let j = 1; j < s.length; j++) {
    const c = s[j];
    if (c === '"') break;
    if (c !== '\\') {
      out += c;
      continue;
    }
    const d = s[++j] ?? '';
    if (d === 'u') {
      out += '?';
      j += 4;
    } else out += { n: '\n', t: '\t', r: '\r' }[d] ?? d;
  }
  return out;
};

export const jsonNumber = (text, key) => /^-?[0-9]+(\.[0-9]+)?/.exec(afterKey(text, key) ?? '')?.[0] ?? '';

// From KEY's first appearance on, what stands between the first OPEN and the first CLOSE; with KEEP, both marks too.
const between = (text, key, open, close, keep = false) => {
  const at = text.indexOf(`"${key}"`);
  if (at < 0) return '';
  const s = text.slice(at);
  const j = s.indexOf(open);
  const k = s.indexOf(close);
  if (j < 0 || k < j) return '';
  return keep ? s.slice(j, k + 1) : s.slice(j + 1, k);
};

export const ownerPhrases = (text) =>
  between(text, 'ownerDecisions', '[', ']')
    .split(/[,\n]/)
    .map((line) => line.replace(/^[ \t\r"]+|[ \t\r"]+$/g, ''))
    .filter(Boolean);

export const priorities = (text) =>
  (between(text, 'priorities', '[', ']').match(/"[^"\n]*"/g) ?? [])
    .map((quoted) => {
      const entry = quoted.slice(1, -1);
      const colon = entry.indexOf(':');
      const trim = (s) => s.replace(/^ +| +$/g, '');
      return colon < 0 ? [trim(entry), ''] : [trim(entry.slice(0, colon)), trim(entry.slice(colon + 1))];
    })
    .filter(([name]) => name);

// What the saved choice lets the drive set; a line that is not the saved shape sets nothing.
const variableChoice = (line) => {
  if (!line) return null;
  try {
    return require('../../../console/workflow-rules.js').driveChoices(line);
  } catch {
    return null;
  }
};

export const settings = (text, variable = '') => {
  const health = between(text, 'healthNote', '{', '}', true);
  const written = between(text, 'workflowModels', '{', '}', true);
  const saved = variableChoice(variable);
  // [model, effort] for the round or a unit's agent.
  const model = (kind) => {
    const own = jsonField(text, `${kind}Model`) || jsonField(written, kind);
    return own ? [own, ''] : [saved?.[kind] ?? '', saved?.[`${kind}Effort`] ?? ''];
  };
  const [dispatchModel, dispatchEffort] = model('dispatch');
  const [roundModel, roundEffort] = model('round');
  return [
    ['unitsPerRound', jsonNumber(text, 'unitsPerRound') || '2'],
    ['setAsideAfterReds', jsonNumber(text, 'setAsideAfterReds') || '2'],
    ['summaryAt', jsonField(text, 'summaryAt')],
    ['healthCommand', jsonField(health, 'command')],
    ['healthName', health && (jsonField(health, 'name') || "the machine's health figure")],
    ['healthAbove', jsonNumber(health, 'above')],
    ['dispatchModel', dispatchModel],
    ['roundModel', roundModel],
    ['dispatchEffort', dispatchEffort],
    ['roundEffort', roundEffort],
  ];
};

export const planRows = (text, variable = '') => [
  ...['runners', 'maxAgents', 'maxMinutes'].map((key) => [key, jsonNumber(text, key)]).filter(([, n]) => n),
  ['queueGlob', jsonField(text, 'queueLogGlob')],
  ...ownerPhrases(text).map((phrase) => ['owner', phrase]),
  ...priorities(text).map((entry) => ['priority', ...entry]),
  ...settings(text, variable).map((entry) => ['set', ...entry]),
];

const read = (file) => {
  try {
    return readFileSync(file, 'utf8');
  } catch {
    return '{}';
  }
};

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const [mode, from = '', variable = ''] = process.argv.slice(2);
  if (mode === 'plan') process.stdout.write(rowsOut(planRows(read(from), variable)));
  else if (mode === 'settings') process.stdout.write(rowsOut(settings(from, variable)));
  else if (mode === 'priorities') process.stdout.write(rowsOut(priorities(from)));
  else {
    process.stderr.write('settings.mjs: plan FILE [VARIABLE] | settings JSON [VARIABLE] | priorities JSON\n');
    process.exitCode = 2;
  }
}
