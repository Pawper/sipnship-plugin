// Which files each block of the plugin suite reads, and which blocks a change must run.
//   node tests/block-files.mjs derive [--write]   work out every block's files from what it loads; --write
//                                                   writes the file BLOCK_FILES_LIST names, else prints the counts
//                                                   (no list is committed: every command derives it when it reads it)
//   node tests/block-files.mjs check               fails a block that names a file that is gone, a block or
//                                                   a list that no longer covers what it loads
//   node tests/block-files.mjs select FILE... [--file LIST] [--part PART]
//                                                   the blocks a change of those files runs, one a line;
//                                                   the counts and the reason go to stderr
//
// Another project's suite: a file block-files.conf beside this tool (or BLOCK_SUITE_<KEY> in the environment, which wins)
// says where its runner and blocks are. One KEY=VALUE a line, # for a note; paths are from the repository root:
//   runner   the runner script, which holds or loads the blocks            (default plugin/tests/run.sh)
//   base     the folder the runner's $root names, for its include lines    (default: two folders above the runner)
//   parts    the file that gives each block its part: PART NAME a line     (default parts.txt beside the runner; none is fine)
//   section  regex, one group = the block's name, on the line that opens it (default ^section '(.*)')
//   end      regex for the line after the last block                        (default ^# --- end of blocks)
//   include  regex, one group = a block file's path from base, on a runner line that loads it
//   list     regex, one group = a file of include lines from base, on a runner line that loads it: its lines stand in the
//            runner's place, so a suite can keep its block lines in a list of their own (default the plugin's tests/blocks.list)
//   command  what the part's command holds when it runs the suite (read by test-parts.sh; default tests/run.sh)
// With none of it the tool reads the plugin's own suite, as before.
// The list (derived, or a file BLOCK_FILES_LIST names): a line is  NAME<TAB>path path ...  (paths from the repository root), the block's
// name exactly as its section line gives it. A block with no line always runs. The line named * holds the
// files every block loads (the prelude, the runner): a change to one runs every block. Spec 009, "A
// change runs only the blocks whose files it touched".
import { execFileSync } from 'node:child_process'
import { readFileSync, writeFileSync, existsSync } from 'node:fs'
import { dirname, resolve, basename, posix } from 'node:path'
import { fileURLToPath } from 'node:url'

const here = dirname(fileURLToPath(import.meta.url))
const top = execFileSync('git', ['-C', here, 'rev-parse', '--show-toplevel']).toString().trim()
// No list is committed: it is derived whenever it is read, so it can never be stale (about a quarter of a second).
// BLOCK_FILES_LIST names a hand-made list file to read (the tests', to prove a short or gone-file list fails) or to write.
const listFile = process.env.BLOCK_FILES_LIST || ''
const conf = new Map()
try { for (const l of readFileSync(resolve(here, 'block-files.conf'), 'utf8').replace(/\r/g, '').split('\n')) { const m = l.match(/^\s*([a-z]+)\s*=\s*(.*?)\s*$/); if (m) conf.set(m[1], m[2]) } } catch { /* no config: the plugin's own suite */ }
const opt = (k, d) => process.env['BLOCK_SUITE_' + k.toUpperCase()] || conf.get(k) || d
const runnerRel = opt('runner', 'plugin/tests/run.sh')
const baseRel = opt('base', dirname(dirname(runnerRel)))
const partsRel = opt('parts', dirname(runnerRel) + '/parts.txt')
const sectionRe = new RegExp(opt('section', "^section '(.*)'"))
const endRe = new RegExp(opt('end', '^# --- end of blocks'))
const includeRe = new RegExp(opt('include', '^\\. "\\$root\\/(tests\\/blocks\\/[^"/]+\\.sh)"$'))
const listRe = new RegExp(opt('list', '^\\. "\\$root\\/(tests\\/blocks\\.list)"$'))
const joinRel = (a, b) => (a === '.' || a === '' ? b : a + '/' + b)
const selfRel = fileURLToPath(import.meta.url).replace(/\\/g, '/').replace(top.replace(/\\/g, '/') + '/', '')
const rd = (p) => readFileSync(p, 'utf8').replace(/\r/g, '')

// The suite as blocks: [{ name, text, file }] from run.sh with each block file in its place.
function suite() {
  if (!existsSync(resolve(top, runnerRel))) { console.error(`block-files: no suite runner at ${runnerRel} (set runner in block-files.conf beside this tool)`); process.exit(2) }
  // A line that loads the list of block lines stands for that list's own lines, in order; a runner with none reads as before.
  const runText = rd(resolve(top, runnerRel)).split('\n').flatMap((line) => {
    const m = line.match(listRe)
    return m ? rd(resolve(top, baseRel, m[1])).split('\n').filter((l) => l !== '') : [line]
  })
  const blocks = []
  let prelude = []
  let cur = null
  let inEnd = false
  const feed = (line, file) => {
    const m = line.match(sectionRe)
    if (m) { cur = { name: m[1].replace(/'"'"'/g, "'"), lines: [], file }; blocks.push(cur) }
    if (endRe.test(line)) { cur = null; inEnd = true }
    if (cur) cur.lines.push(line); else prelude.push(line)
  }
  for (const line of runText) {
    const m = line.match(includeRe)
    if (m) { for (const l of rd(resolve(top, baseRel, m[1])).split('\n')) feed(l, joinRel(baseRel, m[1])) } else feed(line, runnerRel)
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
  // The parts file is not here: a change that adds a block adds its file and a line in the parts file, and runs that block, not every one.
  const seen = new Set([runnerRel, selfRel, ...(conf.size ? [selfRel.replace(/[^/]*$/, 'block-files.conf')] : [])])
  const todo = []
  for (const l of prelude.split('\n')) if (/^\s*(?:\.|source)\s/.test(l)) for (const f of namedBy(new Set(l.match(tokenRe) || []))) todo.push(f)
  while (todo.length) { const f = todo.pop(); if (seen.has(f)) continue; seen.add(f); for (const g of sourced(f)) todo.push(g) }
  return seen
}
// The narrow reading (BLOCK_READING=narrow, or --reading narrow): a file reaches only the files it runs or
// sources (a name after sh, bash, node, npx, python, "." or source), never every file its text mentions. A
// change to a script that many blocks load but few run then selects fewer blocks; the replay is its proof.
const narrowRe = new RegExp(`(?:^|[\\s;&|(\`"'=])(?:sh|bash|node|npx|python3?|\\.|source|exec)\\s+(?:-\\S+\\s+)*["']?[^\\s"';|&)]*?([A-Za-z0-9_.@-]+\\.(?:${EXT}))(?![A-Za-z0-9_])`, 'g')
const narrowCache = new Map()
function narrowTokens(file) {
  if (narrowCache.has(file)) return narrowCache.get(file)
  const out = new Set()
  try {
    const t = readFileSync(resolve(top, file), 'utf8').split('\n').filter((l) => !/^\s*(#|\/\/)/.test(l))
    for (const l of t) for (const m of l.matchAll(narrowRe)) out.add(m[1])
  } catch { /* a file the working tree lacks */ }
  narrowCache.set(file, out)
  return out
}
let reading = process.env.BLOCK_READING || 'wide'
function closure(seed, skip) {
  const seen = new Set()
  const leaves = new Set()
  const todo = [...seed]
  while (todo.length) {
    const f = todo.pop()
    if (seen.has(f) || skip.has(f)) continue
    seen.add(f)
    for (const g of namedBy(reading === 'narrow' ? narrowTokens(f) : tokens(f))) {
      if (seen.has(g) || skip.has(g)) continue
      // A data file a script reads (classes.txt, a manifest, a template list) is reached, but names nothing onward.
      if (/\.(sh|mjs|cjs|js|py|awk|jq|ps1)$/.test(g)) todo.push(g); else leaves.add(g)
    }
  }
  for (const g of leaves) seen.add(g)
  return seen
}
const globRe = /(?<=\$\{?root\}?"?\/)(?:[A-Za-z0-9_.@-]+\/)+[A-Za-z0-9_.@-]*\*[A-Za-z0-9_.*@/-]*/g
const globsOf = (text) => [...new Set(text.split('\n').filter((l) => !/^\s*#/.test(l)).join('\n').match(globRe) || [])].map((m) => {
  const pat = posix.normalize(joinRel(baseRel, m)), dir = posix.dirname(pat)
  const re = new RegExp('^' + pat.replace(/[.+^${}()|[\]\\]/g, '\\$&').replace(/\*/g, '[^/]*') + '$'), up = /[/]tests?$/.test(dir) ? posix.dirname(dir) + '/' : ''
  return { pattern: m, files: tracked.filter((f) => re.test(f)), code: up.length > 2 ? tracked.filter((f) => f.startsWith(up)) : [] }
})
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
    for (const g of globsOf(b.text)) for (const f of [...g.files, ...g.code]) seed.add(f)
    out.set(b.name, [...seed].filter((f) => !glob.has(f)).sort())
  }
  return { blocks, glob: [...glob].sort(), out, always }
}
function listText(d) {
  return header + ['*\t' + d.glob.join(' '), ...[...d.out].map(([n, f]) => n + '\t' + f.join(' '))].join('\n') + '\n'
}
function readList() {
  const m = new Map()
  let text
  if (listFile) { if (!existsSync(listFile)) return m; text = rd(listFile) } else text = listText(derive())
  for (const l of text.split('\n')) {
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
# Derived at each read by node tests/block-files.mjs (nothing is committed). It names what each block itself mentions by name;
# a change reaches the block through everything those files load and run in turn (worked out at each run); the suite fails a block whose list is short or names a missing file
# (node tests/block-files.mjs check, for a list file BLOCK_FILES_LIST names). Main's full check runs every block whatever this says.
`
// The blocks a change of these files runs (and, with a part, only that part's): { run, hit, always, left, everything }.
function selectBlocks(files, part = '') {
  const { blocks } = suite()
  const list = readList()
  const glob = new Set(list.get('*') || [])
  const touched = new Set(files.map((f) => f.replace(/^\.\//, '')))
  // No file at all is a change that could not be read (or one already landed): every block runs.
  const everything = (list.get('*') || []).some((f) => touched.has(f)) || !list.has('*') || touched.size === 0
  const partOf = new Map()
  for (const l of existsSync(resolve(top, partsRel)) ? rd(resolve(top, partsRel)).split('\n') : []) { if (!l || /^\s*#/.test(l)) continue; const i = l.indexOf(' '); partOf.set(l.slice(i + 1), l.slice(0, i)) }
  let always = 0, hit = 0, left = 0
  const run = []
  for (const b of blocks) {
    if (part && partOf.size && partOf.get(b.name) !== part) continue
    const fl = list.get(b.name)
    if (everything || !fl) { run.push(b.name); if (!everything) always++; continue }
    if ([...closure(new Set(fl), glob)].some((f) => touched.has(f))) { run.push(b.name); hit++ } else left++
  }
  return { run, hit, always, left, everything }
}
// The blocks a test log shows red: a block's header is "# NAME"; a FAIL line, or the "Stopped at the first failing
// block" line, names the block it belongs to.
function failedBlocks(text) {
  const out = new Set()
  let cur = ''
  for (const l of text.split('\n')) {
    const st = l.match(/^Stopped at the first failing block: (.+)$/)
    const h = l.match(/^# (.+)$/)
    if (st) out.add(st[1])
    else if (h) cur = h[1]
    else if (/^FAIL /.test(l) && cur) out.add(cur)
  }
  return [...out]
}
const cmd = process.argv[2]
const args = process.argv.slice(3)
if (cmd === 'derive') {
  const d = derive()
  if (args.includes('--write')) { if (!listFile) { console.error('derive --write needs BLOCK_FILES_LIST=PATH: no list is committed, it is derived when read'); process.exit(2) } writeFileSync(listFile, listText(d)) }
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
    if (!names.has(n)) { say(`a block named in the list is not in the suite: ${n}`); continue }
    for (const f of files) if (!existsSync(resolve(top, f))) say(`block "${n}" names a file that is gone: ${f}`)
    const want = d.out.get(n)
    if (!want) { say(`block "${n}" reads whole folders and must always run: take its line out of the list`); continue }
    const have = new Set(files)
    for (const f of want) if (!have.has(f)) say(`block "${n}" loads ${f} and its list does not name it (node tests/block-files.mjs derive --write)`)
  }
  const reach = new Set(d.glob); for (const b of d.blocks) { // every wildcard matches a file; every plugin test file belongs to a block
    for (const g of globsOf(b.text)) if (!g.files.length) say(`block "${b.name}" names ${g.pattern}, which matches no file`)
    for (const f of closure(new Set(d.out.get(b.name) || []), gl)) reach.add(f)
  }
  for (const f of tracked) if (f.startsWith(joinRel(baseRel, '')) && !reach.has(f) && /[.]test[.](?:js|mjs|cjs|ts)$/.test(f)) say(`${f} is a test file that no block runs: name it in a block`)
  console.log(bad ? `${bad} problems` : `block lists ok: ${list.size - 1} blocks name their files`)
  process.exit(bad ? 1 : 0)
} else if (cmd === 'select' || cmd === 'count') {
  // select: the blocks a change runs, one a line (the words go to stderr). count: how many blocks of a part it runs.
  const files = []
  let part = ''
  for (let i = 0; i < args.length; i++) {
    if (args[i] === '--part') part = args[++i]
    else if (args[i] === '--reading') reading = args[++i]
    else if (args[i] === '--file') files.push(...rd(args[++i]).split('\n').filter(Boolean))
    else files.push(args[i])
  }
  const r = selectBlocks(files, part)
  if (cmd === 'count') console.log(r.run.length)
  else {
    console.error(r.everything ? `blocks: all ${r.run.length} run (a file every block loads changed, or no lists)` : `blocks: ${r.run.length} run (${r.hit} whose files changed, ${r.always} that always run), ${r.left} left out: none of their files changed`)
    console.log(r.run.join('\n'))
  }
} else if (cmd === 'deal') {
  // deal --file LIST --jobs "JOB=part,part;JOB=part" [--target S]: a change's chosen blocks over fewer jobs. A job is the
  // parts one CI machine runs. Seconds come from tests/block-seconds.txt; a block it does not know takes the average of
  // those it does. The jobs kept are as many as the chosen seconds need at TARGET seconds a job (300 by default), the
  // ones with the most chosen seconds first; a kept job keeps its own blocks, a left-out job's blocks go to the kept job
  // with the least. A job with no chosen block is never kept. Same input, same answer, at the matrix and at the run.
  const files = []
  let jobsArg = '', target = 300
  for (let i = 0; i < args.length; i++) {
    if (args[i] === '--jobs') jobsArg = args[++i]
    else if (args[i] === '--target') target = Number(args[++i])
    else if (args[i] === '--reading') reading = args[++i]
    else if (args[i] === '--file') files.push(...rd(args[++i]).split('\n').filter(Boolean))
    else files.push(args[i])
  }
  const secs = new Map()
  const secFile = process.env.BLOCK_SECONDS || resolve(here, 'block-seconds.txt')
  if (existsSync(secFile)) for (const l of rd(secFile).split('\n')) { const m = l.match(/^(\d+) (.+)$/); if (m) secs.set(m[2], Number(m[1])) }
  const avg = secs.size ? [...secs.values()].reduce((a, b) => a + b, 0) / secs.size : 1
  const sec = (n) => secs.get(n) ?? avg
  const jobs = jobsArg.split(';').map((j) => j.trim()).filter(Boolean).map((j) => { const i = j.indexOf('='); return { job: j.slice(0, i), parts: j.slice(i + 1).split(',').map((x) => x.trim()).filter(Boolean) } })
  const mine = jobs.map((j) => ({ ...j, blocks: j.parts.flatMap((p) => selectBlocks(files, p).run) }))
  const chosen = mine.filter((j) => j.blocks.length)
  const jobSec = (j) => j.blocks.reduce((b, n) => b + sec(n), 0)
  const total = chosen.reduce((a, j) => a + jobSec(j), 0)
  const want = Math.max(1, Math.min(chosen.length, Math.ceil(total / target)))
  const byLoad = [...chosen].sort((a, b) => jobSec(b) - jobSec(a) || mine.indexOf(a) - mine.indexOf(b))
  const keep = byLoad.slice(0, want)
  const load = new Map(keep.map((j) => [j.job, jobSec(j)]))
  const out = new Map(keep.map((j) => [j.job, [...j.blocks]]))
  const moved = byLoad.slice(want).flatMap((j) => j.blocks).sort((a, b) => sec(b) - sec(a) || a.localeCompare(b))
  for (const n of moved) {
    const to = keep.map((j) => j.job).sort((a, b) => load.get(a) - load.get(b))[0]
    out.get(to).push(n); load.set(to, load.get(to) + sec(n))
  }
  console.error(`deal: ${chosen.reduce((a, j) => a + j.blocks.length, 0)} blocks, about ${Math.round(total)} s, over ${keep.length} of ${jobs.length} jobs`)
  for (const j of jobs) for (const n of out.get(j.job) || []) console.log(`${j.job}\t${n}`)
} else if (cmd === 'failed') {
  // failed LOG: the blocks a test log shows red, one a line. A block's header is "# NAME"; a FAIL line or the
  // "Stopped at the first failing block" line names the block it is in.
  console.log(failedBlocks(rd(args[0])).join('\n'))
} else if (cmd === 'miss') {
  // miss --file LIST (--log LOG | NAME...): which failed blocks the lists would have left out for that change.
  const files = []
  const failed = []
  for (let i = 0; i < args.length; i++) {
    if (args[i] === '--file') files.push(...rd(args[++i]).split('\n').filter(Boolean))
    else if (args[i] === '--reading') reading = args[++i]
    else if (args[i] === '--log') failed.push(...failedBlocks(rd(args[++i])))
    else failed.push(args[i])
  }
  const ran = new Set(selectBlocks(files).run)
  const missed = failed.filter((n) => !ran.has(n))
  for (const n of missed) console.log(`Block miss: ${n}: the change touched none of its files, so the lists would have left it out; put its list right (node tests/block-files.mjs derive --write)`)
  console.log(`Block misses: ${missed.length} of ${failed.length} failed blocks`)
  process.exit(missed.length ? 1 : 0)
} else if (cmd === 'collect') {
  // collect [DAYS] [--max N]: one JSON line a red check run of the last DAYS days (21 by default), as replay reads
  // them: {"run", "files", "blocks"}. All REST (the run list, each run's jobs and failed job logs, its commit's files).
  // GH names the program that reads GitHub (gh by default).
  const gh = process.env.GH || 'gh'
  const api = (path) => (/\.mjs$/.test(gh) ? execFileSync(process.execPath, [gh, 'api', path], { maxBuffer: 1 << 28 }) : execFileSync(gh, ['api', path], { maxBuffer: 1 << 28 })).toString()
  let days = 21, max = 100
  const old = new Map() // --from OLD: the blocks of runs already read, so their logs are not fetched twice
  for (let i = 0; i < args.length; i++) {
    if (args[i] === '--max') max = Number(args[++i])
    else if (args[i] === '--from') for (const l of rd(args[++i]).split('\n').filter(Boolean)) { try { const o = JSON.parse(l); old.set(o.run, o.blocks) } catch { /* a bad line */ } }
    else days = Number(args[i])
  }
  const since = new Date(Date.now() - days * 864e5).toISOString().slice(0, 10)
  const runs = JSON.parse(api(`repos/{owner}/{repo}/actions/workflows/ci.yml/runs?status=failure&per_page=${Math.min(max, 100)}&created=%3E%3D${since}`)).workflow_runs || []
  for (const r of runs.slice(0, max)) {
    const blocks = new Set(old.get(r.id) || [])
    if (!old.has(r.id)) try {
      for (const j of JSON.parse(api(`repos/{owner}/{repo}/actions/runs/${r.id}/jobs?per_page=100`)).jobs || []) {
        if (j.conclusion !== 'failure') continue
        try { for (const b of failedBlocks(api(`repos/{owner}/{repo}/actions/jobs/${j.id}/logs`))) blocks.add(b) } catch { /* a log that is gone */ }
      }
    } catch { /* a run whose jobs cannot be read */ }
    // The change is the whole branch against main (what the test job's merge commit holds), never its last commit alone.
    // A push to main runs every block, so it is marked full and the replay leaves it out.
    const full = r.event !== 'pull_request'
    const files = new Set()
    // "Against main" means main as it stood when the run began: a change that has landed since would read as empty.
    let base = 'main'
    try { base = JSON.parse(api(`repos/{owner}/{repo}/commits?sha=main&until=${r.created_at}&per_page=1`))[0].sha } catch { /* main as it is now */ }
    if (!full) for (let p = 1; p < 20; p++) {
      let got = []
      try { got = JSON.parse(api(`repos/{owner}/{repo}/compare/${base}...${r.head_sha}?per_page=100&page=${p}`)).files || [] } catch { break /* a commit that is gone */ }
      for (const f of got) { files.add(f.filename); if (f.previous_filename) files.add(f.previous_filename) }
      if (got.length < 100) break
    }
    console.log(JSON.stringify({ run: r.id, event: r.event, branch: r.head_branch, full, files: [...files], blocks: [...blocks] }))
  }
} else if (cmd === 'replay') {
  // replay RUNS [--reading narrow]: RUNS is one JSON object a line, {"run": ID, "files": [...], "blocks": [...]}: a
  // red check run, the files its change touched and the blocks that failed. Every failed block must be among the
  // blocks the lists would have run for those files. Says how many red runs were read, how many were caught, and each miss.
  let runsFile = ''
  for (let i = 0; i < args.length; i++) { if (args[i] === '--reading') reading = args[++i]; else runsFile = args[i] }
  let read = 0, caught = 0, usable = 0, fullRuns = 0
  const misses = []
  const unread = [] // runs whose change could not be read: the check runs every block then, so they cannot miss
  for (const l of rd(runsFile).split('\n').filter(Boolean)) {
    let r; try { r = JSON.parse(l) } catch { continue }
    read++
    if (r.full) { fullRuns++; continue }
    if (!r.blocks || !r.blocks.length) continue
    if (!r.files || !r.files.length) unread.push(r.run) // every block runs for it, so it is caught
    usable++
    const ran = new Set(selectBlocks(r.files || []).run)
    const m = r.blocks.filter((n) => !ran.has(n))
    if (m.length) for (const n of m) misses.push(`run ${r.run}: ${n}`)
    else caught++
  }
  console.log(`red runs read: ${read}; with a failed block named: ${usable}; caught: ${caught}; missed: ${usable - caught}`)
  if (fullRuns) console.log(`${fullRuns} red runs were full runs (every block runs): left out`)
  if (unread.length) console.log(`${unread.length} runs ran every block, their change could not be read (or had already landed):${unread.join(' ')}`)
  for (const m of misses) console.log(`miss  ${m}`)
  process.exit(misses.length ? 1 : 0)
} else {
  console.error('usage: block-files.mjs derive [--write] | check | select FILE... [--file LIST] [--part PART] [--reading narrow] | count --file LIST --part PART | collect [DAYS] | failed LOG | miss --file LIST (--log LOG | NAME...) | replay RUNS')
  process.exit(2)
}
