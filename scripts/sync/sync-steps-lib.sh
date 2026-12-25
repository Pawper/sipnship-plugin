#!/bin/sh
# The step helpers of the template sync: which named steps a template job has that the project's lacks, and
# carrying them in. Sourced by sync-templates.sh after sync-lib.sh (a block that calls them sources it too).


# The step parser both step helpers share: for each line of a workflow, the
# job it is in and, inside that job's steps, which step it belongs to and
# that step's name.
_steps_awk='
function indent(s) { match(s, /^ */); return RLENGTH }
function parse(text, pre,    n, ln, i, line, job, insteps, injobs, k, nm) {
  n = split(text, ln, "\n"); job = ""; insteps = 0; injobs = 0; k = 0
  for (i = 1; i <= n; i++) {
    line = ln[i]; sub(/\r$/, "", line)
    L[pre, i] = line; J[pre, i] = ""; S[pre, i] = 0
    if (line ~ /^jobs:[ \t]*$/) { injobs = 1; job = ""; continue }
    if (line ~ /^[^ \t#]/) { injobs = 0; job = ""; insteps = 0; continue }
    if (injobs && line ~ /^  [A-Za-z0-9_-]+:[ \t]*$/) { job = line; sub(/^  /, "", job); sub(/:.*/, "", job); insteps = 0; continue }
    if (job == "") continue
    if (line ~ /^    steps:[ \t]*$/) { insteps = 1; continue }
    if (insteps && line !~ /^[ \t]*$/ && indent(line) <= 4) insteps = 0
    if (!insteps) continue
    J[pre, i] = job
    if (line ~ /^      - /) { k++; SN[pre, k] = ""; SJ[pre, k] = job }
    S[pre, i] = k
    nm = line
    if (k && (nm ~ /^      - name:/ || nm ~ /^        name:/)) {
      sub(/^ *-? *name:[ \t]*/, "", nm); sub(/[ \t]+$/, "", nm); gsub(/^["\047]|["\047]$/, "", nm)
      SN[pre, k] = nm
    }
    if (k && line ~ /^ *(- )?run:[ \t]*echo[ \t]+["\047]?[Rr]eplace with/) SP[pre, k] = 1
  }
  N[pre] = n; K[pre] = k
}
function load(    k, j, pj, prev, i, c, sk) {
  c = split(ENVIRON["ST_SKIP"], sk, "\n"); for (i = 1; i <= c; i++) if (sk[i] != "") skip[sk[i]] = 1
  parse(ENVIRON["ST_T"], "t"); parse(ENVIRON["ST_P"], "p")
  for (k = 1; k <= K["p"]; k++) { pjob[SJ["p", k]] = 1; if (SN["p", k] != "") phave[SJ["p", k], SN["p", k]] = 1 }
  prev = ""; pj = ""
  for (k = 1; k <= K["t"]; k++) {
    j = SJ["t", k]; if (j != pj) { prev = ""; pj = j }
    if (SN["t", k] != "" && (j in pjob) && !((j, SN["t", k]) in phave)) { miss[k] = 1; mprev[k] = prev; if (SP["t", k] || ((j "\t" SN["t", k]) in skip)) ph[k] = 1 }
    if (SN["t", k] != "" && !(k in ph)) prev = SN["t", k]
  }
}'

# missing_steps TEMPLATE_YAML PROJECT_YAML
# Named steps of a template job that the project's same job lacks, as
# "job<TAB>step name", one per line, with a third field "placeholder" when
# the template's step only holds a placeholder (an echo of "replace with
# ...", which a project replaces at bootstrap with its own steps) and so is
# not carried. Jobs the project lacks are not here;
# missing_jobs names those.
missing_steps() {
  ST_T="$1" ST_P="$2" awk "$_steps_awk"'
  BEGIN { load(); for (k = 1; k <= K["t"]; k++) if (k in miss) printf "%s\t%s%s\n", SJ["t", k], SN["t", k], (k in ph) ? "\tplaceholder" : "" }'
}

# carry_steps TEMPLATE_YAML PROJECT_YAML [SKIP]
# SKIP is "job<TAB>step name" lines not to carry: declined, or unable to run there.
# The project's workflow with each step missing_steps names carried in from
# the template, whole, after the step that comes before it in the template
# (by name), or at the end of the job's steps when that one is not here.
# Everything else in the project's copy stays as it is: a project that had
# edited its ci.yml kept it whole and never got the mock check's step.
carry_steps() {
  ST_T="$1" ST_P="$2" ST_SKIP="${3:-}" awk "$_steps_awk"'
  function emit(j, after,    k, i) {
    for (k = 1; k <= K["t"]; k++) if ((k in miss) && !(k in ph) && !(k in done) && SJ["t", k] == j && (after == "\001" || mprev[k] == after)) {
      done[k] = 1
      for (i = 1; i <= N["t"]; i++) if (S["t", i] == k) print L["t", i]
      if (after != "\001") emit(j, SN["t", k])
    }
  }
  function close_step() { if (cur) { emit(SJ["p", cur], SN["p", cur]); cur = 0 } }
  BEGIN {
    load(); cur = 0; cj = ""; nb = 0
    for (i = 1; i <= N["p"]; i++) {
      line = L["p", i]
      if (J["p", i] != "" && line ~ /^[ \t]*$/) { blank[++nb] = line; continue }
      if (S["p", i] != cur) close_step()
      if (cj != "" && J["p", i] != cj) { emit(cj, "\001") }
      for (b = 1; b <= nb; b++) print blank[b]; nb = 0
      cj = J["p", i]; cur = S["p", i]
      print line
    }
    close_step(); if (cj != "") emit(cj, "\001")
    for (b = 1; b <= nb; b++) print blank[b]
  }'
}

# What each job of a workflow has (needs, outputs, env, grants, step ids,
# checkout), and whether a template step would run in the project's job.
_job_awk='
function key(s) { sub(/^[ \t]*(- )?/, "", s); sub(/:.*/, "", s); return s }
function val(s) { sub(/^[^:]*:[ \t]*/, "", s); sub(/[ \t]+#.*$/, "", s); sub(/[ \t]+$/, "", s); return s }
function info(pre,    i, l, job, sec, injobs, top, v, n, a, x) {
  for (i = 1; i <= N[pre]; i++) {
    l = L[pre, i]
    if (l ~ /^[ \t]*(#|$)/) continue
    if (l ~ /^[^ \t]/) { top = key(l); injobs = (top == "jobs"); job = ""; if (top == "permissions") { WHP[pre] = 1; WPA[pre] = val(l) }; continue }
    if (!injobs) {
      if (l ~ /^  [A-Za-z0-9_-]+:/) { if (top == "permissions") WPV[pre, key(l)] = val(l); if (top == "env") WE[pre, key(l)] = 1 }
      continue
    }
    if (l ~ /^  [A-Za-z0-9_-]+:[ \t]*$/) { job = key(l); HAS[pre, job] = 1; sec = ""; continue }
    if (job == "") continue
    if (l ~ /^    [A-Za-z0-9_-]+:/) {
      sec = key(l); v = val(l)
      if (sec == "needs" && v != "") { gsub(/[^A-Za-z0-9_-]+/, " ", v); n = split(v, a, " "); for (x = 1; x <= n; x++) NEED[pre, job, a[x]] = 1 }
      if (sec == "permissions") { JHP[pre, job] = 1; JPA[pre, job] = v }
      continue
    }
    if (sec == "needs" && l ~ /^ +- /) { v = l; sub(/^ +- +/, "", v); sub(/[ \t].*$/, "", v); NEED[pre, job, v] = 1 }
    if (l ~ /^      [A-Za-z0-9_-]+:/) {
      if (sec == "outputs") OUT[pre, job, key(l)] = 1
      if (sec == "env") JE[pre, job, key(l)] = 1
      if (sec == "permissions") JPV[pre, job, key(l)] = val(l)
      if (sec == "strategy" && key(l) == "matrix") MAT[pre, job] = 1
    }
    if (sec == "steps") {
      if (l ~ /^(      - |        )id:/) ID[pre, job, val(l)] = 1
      if (l ~ /uses:[ \t]*actions\/checkout/) CO[pre, job] = 1
      if (l ~ /^ +fetch-depth:/) FD[pre, job] = val(l)
    }
  }
}
function granted(job, scope, level,    all, have) {
  if (("p", job) in JHP) { all = JPA["p", job]; have = JPV["p", job, scope] }
  else if ("p" in WHP) { all = WPA["p"]; have = WPV["p", scope] }
  else return 0
  if (all == "write-all" || index(all, scope ": write")) return 1
  if (level == "read" && (all == "read-all" || index(all, scope ": read"))) return 1
  return have == "write" || (level == "read" && have == "read")
}
function want(w) { if (!(w in said)) { said[w] = 1; why = why (why == "" ? "" : "; ") w } }
function grant(job, scope, level) { if (!granted(job, scope, level)) want("\"" scope ": " level "\" under permissions") }
function there(s,    x, r) { if (index(ENVIRON["ST_HAVE"], " " s " ")) return 1; r = (getline x < s); close(s); return r >= 0 }
function check(k, job,    i, body, s, m, a, e, ran, c, keys, kk) {
  why = ""; split("", said); body = "\n"
  for (i = 1; i <= N["t"]; i++) if (S["t", i] == k && L["t", i] !~ /^[ \t]*#/) body = body L["t", i] "\n"
  s = body
  while (match(s, /needs\.[A-Za-z0-9_-]+(\.outputs\.[A-Za-z0-9_-]+)?/)) {
    m = substr(s, RSTART, RLENGTH); s = substr(s, RSTART + RLENGTH); c = split(m, a, ".")
    if (!(("p", a[2]) in HAS)) want("a job called " a[2])
    else if (!(("p", job, a[2]) in NEED)) want("\"" a[2] "\" under its needs")
    else if (c == 4 && !(("p", a[2], a[4]) in OUT)) want("the output \"" a[4] "\" of the job " a[2])
  }
  s = body
  while (match(s, /[^A-Za-z0-9_.]steps\.[A-Za-z0-9_-]+\./)) {
    m = substr(s, RSTART + 7, RLENGTH - 8); s = substr(s, RSTART + RLENGTH)
    if (!(("p", job, m) in ID) && index(body, "id: " m "\n") == 0) want("a step with id " m)
  }
  if (body ~ /[^A-Za-z0-9_]matrix\./ && !(("p", job) in MAT)) want("a strategy matrix")
  s = body
  while (match(s, /[ \t\n;&|(](\.|sh|bash|node)[ \t]+(scripts|status)\/[A-Za-z0-9_.\/-]+/)) {
    m = substr(s, RSTART, RLENGTH); s = substr(s, RSTART + RLENGTH); sub(/^.*[ \t]/, "", m); sub(/\.+$/, "", m)
    if (index(body, "-f " m)) continue
    ran = 1
    if (!there(m)) want("the script " m)
  }
  if (ran && !(("p", job) in CO)) want("an actions/checkout step")
  for (kk in JE) {
    split(kk, keys, SUBSEP); e = keys[3]
    if (keys[1] != "t" || keys[2] != job || body !~ ("[$][{]?" e "([^A-Za-z0-9_]|$)")) continue
    if (!(("p", job, e) in JE) && !(("p", e) in WE) && body !~ ("\n +" e ":")) want("\"" e "\" under env")
    if (FD["t", job] == "0" && (("p", job) in CO) && !(("p", job) in FD)) want("fetch-depth: 0 on its checkout")
  }
  if (body !~ /GH_TOKEN:[^\n]*secrets\./) {
    if (body ~ /failure-report\.sh"? cancel/) grant(job, "actions", "write")
    if (body ~ /failure-report\.sh"? (job|run|stopped|verdict)/) grant(job, "actions", "read")
    if (body ~ /signoff-line\.sh/) grant(job, "statuses", "write")
    if (body ~ /report-(red|green)\.sh/ && body !~ /\|\| true/) grant(job, "issues", "write")
    if (body ~ /pr-text\.sh/) grant(job, "pull-requests", "read")
  }
  return why
}'

# held_steps TEMPLATE_YAML PROJECT_YAML [SCRIPTS_BEING_WRITTEN] [DECLINED]
# The missing steps that would fail where they would land: "job<TAB>step
# name<TAB>what the job lacks". Asked from the project's root. DECLINED is
# step names, one a line; a declined step is not asked and provides no id.
held_steps() {
  ST_T="$1" ST_P="$2" ST_HAVE=" ${3:-} " ST_NO="${4:-}" awk "$_steps_awk$_job_awk"'
  BEGIN {
    load(); info("t"); info("p")
    c = split(ENVIRON["ST_NO"], no, "\n"); for (i = 1; i <= c; i++) if (no[i] != "") declined[no[i]] = 1
    for (k = 1; k <= K["t"]; k++) if ((k in miss) && !(k in ph) && !(SN["t", k] in declined)) {
      j = SJ["t", k]; w = check(k, j)
      if (w != "") { printf "%s\t%s\t%s\n", j, SN["t", k], w; continue }
      for (i = 1; i <= N["t"]; i++) if (S["t", i] == k && L["t", i] ~ /^(      - |        )id:/) ID["p", j, val(L["t", i])] = 1
    }
  }'
}

# kept_bodies TEMPLATE_YAML PROJECT_YAML
# Steps both have under one name whose bodies differ (comments and blank
# lines aside), "job<TAB>step name": the project's stays, and is said.
kept_bodies() {
  ST_T="$1" ST_P="$2" awk "$_steps_awk"'
  function body(pre, k,    i, l, out) {
    for (i = 1; i <= N[pre]; i++) if (S[pre, i] == k) {
      l = L[pre, i]; sub(/[ \t]+$/, "", l); sub(/^      - /, "        ", l)
      if (l !~ /^[ \t]*(#|$)/ && l !~ /^        name:/) out = out l "\n"
    }
    return out
  }
  BEGIN {
    load()
    for (k = 1; k <= K["p"]; k++) if (SN["p", k] != "") at[SJ["p", k], SN["p", k]] = k
    for (k = 1; k <= K["t"]; k++) if (SN["t", k] != "" && !(("t", k) in SP) && ((SJ["t", k], SN["t", k]) in at) && body("t", k) != body("p", at[SJ["t", k], SN["t", k]])) printf "%s\t%s\n", SJ["t", k], SN["t", k]
  }'
}
