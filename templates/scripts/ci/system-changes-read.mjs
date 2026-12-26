// The reader of the System changes a spec declares: one line per part it adds, changes or removes, under the heading
// "System changes", a list of its own under "Decision N, choice M" for each choice of an open decision, or the one
// line "System: unchanged, <reason>". The service keeps the same reader in packages/core/src/system-changes.ts; a test
// reads both against the same fixtures, so the screen, the check and agents agree on what a spec proposes.
// A line it cannot read is named, never dropped. Pure.

export const PART_KINDS = [
  'Your app', 'Hosting', 'Database', 'Sign-in', 'Payments', 'Model provider', 'Code home', 'Checks', 'Merge queue',
  'Build machine', 'Watcher', 'Other service',
];

export const SYSTEM_CHANGES_WORDS = {
  shape: 'write it as "Adds Name (Kind): why it is there. Talks to: Name, Name."',
  kind: `name one of these kinds in brackets: ${PART_KINDS.join(', ')}`,
  both: 'it says the system is unchanged and also lists changes; keep one',
  where: 'a heading in this list reads "Decision N, choice M"',
};

const HEADING = /^(#{1,6})\s+(.+?)\s*#*\s*$/;
const SECTION = /^system changes[.:]?$/i;
const CHOICE = /^decision\s+(\d{1,2}),\s*choice\s+(\d{1,2})[.:]?$/i;
const UNCHANGED = /^System:\s*unchanged,\s*(\S.*)$/i;
const BULLET = /^[-*]\s+(.*)$/;
const LINE = /^(Adds|Changes|Removes)\s+(.+?)\s*\(([^()]+)\):\s*(.+)$/i;
const TALKS = /(?:^|\s)Talks to:\s*(.+?)\.?$/i;

const KINDS = new Map(PART_KINDS.map((k) => [k.toLowerCase(), k]));

function changeOf(words) {
  const m = LINE.exec(words);
  if (!m) return SYSTEM_CHANGES_WORDS.shape;
  const kind = KINDS.get(m[3].trim().toLowerCase());
  if (!kind) return SYSTEM_CHANGES_WORDS.kind;
  const talks = TALKS.exec(m[4]);
  const why = (talks ? m[4].slice(0, talks.index) : m[4]).trim();
  if (!why) return SYSTEM_CHANGES_WORDS.shape;
  const talksTo = talks?.[1].split(',').map((s) => s.trim()).filter(Boolean);
  return { act: m[1].toLowerCase(), name: m[2].trim(), kind, why, ...(talksTo ? { talksTo } : {}) };
}

/** What a spec declares of the system; undefined when it has neither the list nor the unchanged line. */
export function readSystemChanges(text) {
  const lines = String(text ?? '').replace(/\r/g, '').replace(/<!--[\s\S]*?-->/g, '').split('\n');
  const read = { changes: [], byChoice: [], unread: [] };
  let found = false;
  let level = 0;
  let into = read.changes;
  let item;
  let fence = false;
  const flush = () => {
    if (item === undefined) return;
    const got = changeOf(item);
    if (typeof got === 'string') read.unread.push({ line: item, say: got });
    else if (into) into.push(got);
    item = undefined;
  };
  for (const raw of lines) {
    const t = raw.trim();
    if (/^(```|~~~)/.test(t)) {
      flush();
      fence = !fence;
      continue;
    }
    if (fence) continue;
    const unchanged = UNCHANGED.exec(t);
    if (unchanged) {
      flush();
      read.unchanged = unchanged[1].trim();
      found = true;
      continue;
    }
    const h = HEADING.exec(t);
    if (h) {
      flush();
      if (level && h[1].length <= level) level = 0;
      if (!level) {
        if (SECTION.test(h[2])) {
          level = h[1].length;
          found = true;
          into = read.changes;
        }
        continue;
      }
      const c = CHOICE.exec(h[2]);
      if (c) {
        const own = { decision: Number(c[1]), choice: Number(c[2]), changes: [] };
        read.byChoice.push(own);
        into = own.changes;
      } else {
        read.unread.push({ line: h[2], say: SYSTEM_CHANGES_WORDS.where });
        into = undefined;
      }
      continue;
    }
    if (!level) continue;
    const b = BULLET.exec(raw);
    if (b) {
      flush();
      item = b[1].trim();
    } else if (item !== undefined && t && /^\s/.test(raw)) item = `${item} ${t}`;
    else flush();
  }
  flush();
  if (!found) return undefined;
  if (read.unchanged && (read.changes.length || read.byChoice.some((c) => c.changes.length))) {
    read.unread.push({ line: `System: unchanged, ${read.unchanged}`, say: SYSTEM_CHANGES_WORDS.both });
    delete read.unchanged;
  }
  return read;
}
