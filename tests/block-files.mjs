// Which files each block of the plugin suite reads, and which blocks a change must run.
//   node tests/block-files.mjs derive [--write]   work out every block's files from what it loads; --write
//                                                   writes tests/block-files.txt, else prints the counts
//   node tests/block-files.mjs check               fails a block that names a file that is gone, a block or
//                                                   a list that no longer covers what it loads
//   node tests/block-files.mjs select FILE... [--file LIST] [--part PART]
//                                                   the blocks a change of those files runs, one a line;
//                                                   the counts and the reason go to stderr
//
// tests/block-files.txt: a line is  NAME<TAB>path path ...  (paths from the repository root), the block's
// name exactly as its section line gives it. A block with no line always runs. The line named * holds the
// files every block loads (the prelude, the runner): a change to one runs every block. Spec 009, "A
// change runs only the blocks whose files it touched".
import { execFileSync } from 'node:child_process'
import { readFileSync, writeFileSync, existsSync } from 'node:fs'
import { dirname, resolve, basename } from 'node:path'
import { fileURLToPath } from 'node:url'

const here = dirname(fileURLToPath(import.meta.url))
const top = execFileSync('git', ['-C', here, 'rev-parse', '--show-toplevel']).toString().trim()
const listFile = process.env.BLOCK_FILES_LIST || resolve(here, 'block-files.txt')
const rd = (p) => readFileSync(p, 'utf8').replace(/\r/g, '')

// The suite as blocks: [{ name, text, file }] from run.sh with each block file in its place.
function suite() {
  const runText = rd(resolve(here, 'run.sh')).split('\n')
  const blocks = []
  let prelude = []
  let cur = null
  let inEnd = false
  const feed = (line, file) => {
    const m = line.match(/^section '(.*)'/)
    if (m) { cur = { name: m[1].replace(/'"'"'/g, "'"), lines: [], file }; blocks.push(cur) }
    if (/^# --- end of blocks/.test(line)) { cur = null; inEnd = true }
    if (cur) cur.lines.push(line); else prelude.push(line)
  }
  for (const line of runText) {
    const m = line.match(/^\. "\$root\/(tests\/blocks\/[^"/]+\.sh)"$/)
    if (m) { for (const l of rd(resolve(here, '..', m[1])).split('\n')) feed(l, 'plugin/' + m[1]) } else feed(line, 'plugin/tests/run.sh')
  }
  return { blocks: blocks.map((b) => ({ name: b.name, text: b.lines.join('\n'), file: b.file })), prelude: prelude.join('\n') }
}

const tracked = execFileSync('git', ['-C', top, 'ls-files', '-z'], { maxBuffer: 1 << 28 }).toString().split('\0').filter(Boolean)
const byBase = new Map()
for (const f of tracked) { const b = basename(f); if (!byBase.has(b)) byBase.set(b, []); byBase.get(b).push(f) }

const EXT = 'sh|mjs|cjs|js|py|json|txt|md|yml|yaml|ps1|jq|awk|tsv|csv|html|css|ts|tpl'
const tokenRe = new RegExp(`[A-Za-z0-9_.@-]+\\.(?:${EXT})(?![A-Za-z0-9_])`, 'g')
const tokenCache = new Map()
function tokens(file) {
  if (tokenCache.has(file)) return tokenCache.get(file)
  let out = new Set()
  const p = resolve(top, file)
  try {
    const t = readFileSync(p, 'utf8').split('\n').filter((l) => !/^\s*(#|\/\/)/.test(l)).join('\n')
    if (t.length < 2_000_000 && !t.includes('\0')) for (const m of t.matchAll(tokenRe)) out.add(m[0])
  } catch { /* a file the working tree lacks */ }
  tokenCache.set(file, out)
  return out
}
// Files a text names, by name: every tracked file of that name, never a guess at one copy.
function namedBy(tokenSet, codeOnly = false) {
  const out = new Set()
  for (const t of tokenSet) if (!codeOnly || /\.(sh|mjs|cjs|js|py|awk|jq|ps1)$/.test(t)) for (const f of byBase.get(t) || []) out.add(f)
  return out
}
// What the prelude of run.sh loads, closed over what those load: a change to any of it runs everything.
function sourced(file) {
  const out = new Set()
  try { for (const l of readFileSync(resolve(top, file), 'utf8').split('\n')) if (/^\s*(?:\.|source)\s/.test(l)) for (const m of l.matchAll(tokenRe)) out.add(m[0]) } catch {}
  return namedBy(out)
}
function globalFiles(prelude) {
  const seen = new Set(['plugin/tests/run.sh', 'plugin/tests/block-files.txt', 'plugin/tests/parts.txt', 'plugin/tests/block-files.mjs'])
  const todo = []
  for (const l of prelude.split('\n')) if (/^\s*(?:\.|source)\s/.test(l)) for (const f of namedBy(new Set(l.match(tokenRe) || []))) todo.push(f)
  while (todo.length) { const f = todo.pop(); if (seen.has(f)) continue; seen.add(f); for (const g of sourced(f)) todo.push(g) }
  return seen
}
function closure(seed, skip) {
  const seen = new Set()
  const todo = [...seed]
  while (todo.length) {
    const f = todo.pop()
    if (seen.has(f) || skip.has(f)) continue
    seen.add(f)
    for (const g of namedBy(tokens(f), true)) if (!seen.has(g) && !skip.has(g)) todo.push(g)
  }
  return seen
}
// A block that looks through whole folders, or the repository's own file list, cannot name its files.
const dynamic = [
  /\bfind\s+["'$]/, /\bgit\b[^\n]*\b(?:ls-files|ls-tree|grep)\b/, /\bgit\s+-C\s+"?\$(?:root|top|repo_root)"?\s+(?:log|diff|show|rev-list)/,
  /\*\.(?:sh|mjs|js|py|json|md|yml|txt)\b/, /\/\*["')\s]/, /for \w+ in [^\n]*\$root[^\n]*\/\*/,
]
function derive() {
  const { blocks, prelude } = suite()
  const glob = globalFiles(prelude)
  const out = new Map()
  const always = []
  for (const b of blocks) {
    const dyn = dynamic.findIndex((re) => re.test(b.text.split("\n").filter((l) => !/^\s*#/.test(l)).join("\n")))
    if (dyn >= 0) { always.push(b.name + "  [rule " + dyn + "]"); continue }
    const seed = new Set([b.file])
    for (const f of namedBy(new Set(b.text.match(tokenRe) || []))) seed.add(f)
    out.set(b.name, [...seed].filter((f) => !glob.has(f)).sort())
  }
  return { blocks, glob: [...glob].sort(), out, always }
}
function readList() {
  const m = new Map()
  if (!existsSync(listFile)) return m
  for (const l of rd(listFile).split('\n')) {
    if (!l || /^\s*#/.test(l)) continue
    const i = l.indexOf('\t')
    if (i < 0) continue
    m.set(l.slice(0, i), l.slice(i + 1).split(' ').filter(Boolean))
  }
  return m
}
const header = `# Which files each block of tests/run.sh reads, one line each: NAME<TAB>path path ... (paths from the
# repository root). A change runs only the blocks whose files it touched, plus the blocks with no line here,
# which always run. The line named * holds what every block loads: a change to one of those runs every block.
# Made by: node tests/block-files.mjs derive --write. It names what each block itself mentions by name;
# a change reaches the block through everything those files load and run in turn (worked out at each run); the suite fails a block whose list is short or names a missing file
# (node tests/block-files.mjs check). Main's full check runs every block whatever this says.
`
const cmd = process.argv[2]
const args = process.argv.slice(3)
if (cmd === 'derive') {
  const d = derive()
  const text = header + ['*\t' + d.glob.join(' '), ...[...d.out].map(([n, f]) => n + '\t' + f.join(' '))].join('\n') + '\n'
  if (args.includes('--write')) writeFileSync(listFile, text)
  const sizes = [...d.out.values()].map((f) => f.length).sort((a, b) => a - b)
  console.log(`${d.blocks.length} blocks: ${d.out.size} name their files (median ${sizes[sizes.length >> 1] || 0}, largest ${sizes[sizes.length - 1] || 0}), ${d.always.length} always run; ${d.glob.length} files run every block`)
  if (args.includes('--always')) console.log(d.always.join('\n'))
} else if (cmd === 'check') {
  const d = derive()
  const list = readList()
  const names = new Set(d.blocks.map((b) => b.name))
  let bad = 0
  const say = (s) => { console.log(s); bad++ }
  const gl = new Set(list.get('*') || [])
  for (const f of d.glob) if (!gl.has(f)) say(`the files every block loads are short: ${f}`)
  for (const [n, files] of list) {
    if (n === '*') { for (const f of files) if (!existsSync(resolve(top, f))) say(`* names a file that is gone: ${f}`); continue }
    if (!names.has(n)) { say(`a block named in tests/block-files.txt is not in the suite: ${n}`); continue }
    for (const f of files) if (!existsSync(resolve(top, f))) say(`block "${n}" names a file that is gone: ${f}`)
    const want = d.out.get(n)
    if (!want) { say(`block "${n}" reads whole folders and must always run: take its line out of tests/block-files.txt`); continue }
    const have = new Set(files)
    for (const f of want) if (!have.has(f)) say(`block "${n}" loads ${f} and its list does not name it (node tests/block-files.mjs derive --write)`)
  }
  console.log(bad ? `${bad} problems` : `block lists ok: ${list.size - 1} blocks name their files`)
  process.exit(bad ? 1 : 0)
} else if (cmd === 'select') {
  const files = []
  let part = ''
  for (let i = 0; i < args.length; i++) {
    if (args[i] === '--part') part = args[++i]
    else if (args[i] === '--file') files.push(...rd(args[++i]).split('\n').filter(Boolean))
    else files.push(args[i])
  }
  const { blocks } = suite()
  const list = readList()
  const glob = new Set(list.get('*') || [])
  const touched = new Set(files.map((f) => f.replace(/^\.\//, '')))
  const everything = (list.get('*') || []).some((f) => touched.has(f)) || !list.has('*')
  const partOf = new Map()
  for (const l of rd(resolve(here, 'parts.txt')).split('\n')) { if (!l || /^\s*#/.test(l)) continue; const i = l.indexOf(' '); partOf.set(l.slice(i + 1), l.slice(0, i)) }
  let always = 0, hit = 0, left = 0
  const run = []
  for (const b of blocks) {
    if (part && partOf.get(b.name) !== part) continue
    const fl = list.get(b.name)
    if (everything || !fl) { run.push(b.name); if (!everything) always++; continue }
    if ([...closure(new Set(fl), glob)].some((f) => touched.has(f))) { run.push(b.name); hit++ } else left++
  }
  console.error(everything ? `blocks: all ${run.length} run (a file every block loads changed, or no lists)` : `blocks: ${run.length} run (${hit} whose files changed, ${always} that always run), ${left} left out: none of their files changed`)
  console.log(run.join('\n'))
} else {
  console.error('usage: block-files.mjs derive [--write] | check | select FILE... [--file LIST] [--part PART]')
  process.exit(2)
}
