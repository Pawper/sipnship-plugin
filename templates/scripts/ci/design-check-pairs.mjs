// The design check's screen pairs (part of design-check.mjs): the type roles
// each side references and the files no pair lists, as
// scripts/design/design-lib.sh reads them.
import { lines } from './design-check-lines.mjs';

const words = (text) => String(text ?? '').split(/\s+/).filter(Boolean);

// -------------------------------------------------------------- screen pairs
/** role_refs: the type roles a text references. */
export function roleRefs(text, keys) {
  const hit = new Set();
  if (!keys.length) return hit;
  const forms = keys.map((key) => {
    const lo = key.toLowerCase();
    const kebab = key.replace(/[A-Z]/g, '-$&').replace(/^-/, '').toLowerCase();
    return {
      key,
      cls: new RegExp(`type-(${lo}|${kebab})([^a-z0-9_-]|$)`),
      member: new RegExp(`(type|types|role|roles|text|typography)\\.${lo}([^a-z0-9_]|$)`),
      index: [`["${lo}"]`, `['${lo}']`],
    };
  });
  for (const raw of lines(text)) {
    if (/^\s*(import|package)\s/.test(raw)) continue;
    const line = raw.toLowerCase();
    for (const f of forms) {
      if (hit.has(f.key)) continue;
      if (f.cls.test(line)) { hit.add(f.key); continue; }
      const m = f.member.exec(line);
      if (m && !/semantics$/.test(line.slice(0, m.index + 1))) { hit.add(f.key); continue; }
      if (f.index.some((i) => line.includes(i))) hit.add(f.key);
    }
  }
  return hit;
}
export const mismatch = (name, side, a, b) => [
  ...[...a].sort().filter((k) => !b.has(k)).map((k) => `${name}: ${name} uses ${k}, ${side} does not`),
  ...[...b].sort().filter((k) => !a.has(k)).map((k) => `${name}: ${side} uses ${k}, ${name} does not`),
];
export const pairs = (text) => lines(text).filter((l) => !/^\s*(#|$)/.test(l)).map(words).filter((f) => f.length >= 3)
  .map(([, a, b]) => [a, b]);
/** parity_groups: one comparison a file several pairs name. */
export function groups(list) {
  const partners = new Map();
  for (const [a, b] of list) {
    partners.set(a, [...(partners.get(a) ?? []), b]);
    partners.set(b, [...(partners.get(b) ?? []), a]);
  }
  const done = new Set();
  const result = [];
  for (const [a, b] of list) {
    for (const f of [a, b]) {
      if (partners.get(f).length >= 2 && !done.has(f)) { done.add(f); result.push([f, partners.get(f)]); }
    }
    if (partners.get(a).length < 2 && partners.get(b).length < 2) result.push([a, [b]]);
  }
  return result;
}
export const touches = (side, changed) => changed.some((p) => (side.endsWith('/') ? p.startsWith(side) : p === side));
export const basename = (p) => (p.endsWith('/') ? p : p.slice(p.lastIndexOf('/') + 1));
export function unpaired(paths, parity) {
  const known = new Set(pairs(parity).flat());
  const exempt = new Set(lines(parity).map(words).filter((f) => f[0] === 'unpaired' && f.length >= 2).map((f) => f[1]));
  const where = (p) => `${p.replace(/\/[^/]*$/, '')}\t${p.replace(/.*\./, '')}`;
  const folders = new Set([...known].map(where));
  return paths.filter((p) => p.trim() && !known.has(p) && !exempt.has(p) && p.includes('/') && folders.has(where(p)));
}
