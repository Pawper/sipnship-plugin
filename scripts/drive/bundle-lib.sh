#!/bin/sh
# Pure helpers for planning a round by files (specs/010-work, "The drive plans
# rounds by files"). Nothing here runs git or gh: text in, text out.
# A guess is one line, tab separated:   NUMBER  TITLE  FILE,FILE,...
# A running unit is one line:           TITLE  FILE,FILE,...
# A path is a file, or a folder with a trailing slash that overlaps every path
# under it. An asked-for issue is bundled like any other and leads the round (#2122).

# BUNDLE_AWK: the path readers below as awk functions, so the plan reads every
# ready issue inside one program (plan-ready-lib.sh, #3955) and these shell
# functions read one text the same way. No apostrophe may appear in it.
# set_add(S, V) adds to a set; set_join(S, SEP) is its members in byte order.
BUNDLE_AWK='
  function set_add(set, v) { if (v != "") set[v] = 1 }
  function set_join(set, sep,   k, a, n, i, j, v, out) {
    n = 0
    for (k in set) { v = k ""; for (j = n; j >= 1 && (a[j] "") > v; j--) a[j + 1] = a[j]; a[j + 1] = v; n++ }
    for (i = 1; i <= n; i++) out = out (i > 1 ? sep : "") a[i]
    return out
  }
  function body_paths(body, P,   s, w, n, i, t, seen, c) {
    s = body; gsub(/\r/, "", s); gsub(/[`,;()<>"\[\]]/, " ", s)
    n = split(s, w, /[ \t\n]+/); c = 0
    for (i = 1; i <= n; i++) {
      t = w[i]
      if (t ~ /:\/\// || t ~ /^#/ || t ~ /^\// || t !~ /\//) continue
      if (t ~ /\/\//) continue
      sub(/[.:!?]+$/, "", t)
      if (t ~ /^specs\/[A-Za-z]+-[A-Za-z0-9_-]*(\/|$)/) continue
      if (t ~ /^specs\/[0-9]+-[A-Za-z0-9_-]+$/) t = t "/"
      if (t ~ /\/$/ || t ~ /\.[A-Za-z0-9]+$/ || t ~ /^(specs|packages|plugin|scripts|docs|design|src|status)\//) {
        if (t ~ /^[A-Za-z0-9_.*\/-]+$/ && !(t in seen)) { seen[t] = 1; P[++c] = t }
      }
    }
    return c
  }
  function changed_paths(P, n, Q,   i, screen, c) {
    for (i = 1; i <= n; i++) if (P[i] ~ /^(packages|design)\//) screen = 1
    c = 0
    for (i = 1; i <= n; i++) if (!(screen && P[i] ~ /^(plugin|scripts\/ci|\.github)\//)) Q[++c] = P[i]
    return c
  }
  function spec_of(p) {
    if (p !~ /^specs\/[0-9]+-[A-Za-z0-9_-]*(\/.*)?$/) return ""
    match(p, /^specs\/[0-9]+-[A-Za-z0-9_-]*/)
    return substr(p, 1, RLENGTH)
  }
'

# body_paths BODY
# The paths a body names, one per line: anything with a slash that ends in
# a file extension or a slash, or starts with a known top folder. Links,
# issue references and prose like "and/or" are not paths. A spec folder
# named without a trailing slash (specs/010-work) becomes the folder.
body_paths() {
  BP_BODY=$1 awk "$BUNDLE_AWK"'BEGIN { n = body_paths(ENVIRON["BP_BODY"], P); for (i = 1; i <= n; i++) print P[i] }'
}

# spec_areas PATHS
# The spec folders (specs/NNN-name) among the paths, one per line.
spec_areas() {
  SA_PATHS=$1 awk "$BUNDLE_AWK"'BEGIN { n = split(ENVIRON["SA_PATHS"], L, "\n"); for (i = 1; i <= n; i++) set_add(S, spec_of(L[i])); s = set_join(S, "\n"); if (s != "") print s }'
}

# past_spec_files LOG
# LOG is git history as "@@ SUBJECT" lines each followed by the files that
# commit changed (git log --name-only --format='@@ %s'). A spec worked on for
# weeks has touched most of the repository, so its whole history is never
# printed (#2274): only a file most of that spec's past commits shared, so a
# new issue on the same spec guesses the files that go with it, not every
# file any one change there ever happened to touch. A config file nearly every
# spec's own commits touch once (the areas list, the CI path lists, the rules
# table, the generated status page and its stubs) is never carried forward, the
# way docs/ joins no two issues: a commit that touched two specs and the areas
# list must not bundle two unrelated issues from then on (#2366).
# A commit of over sixty files is a repo-wide sync, counted for no spec (#2403).
# Prints "SPEC<TAB>FILE".
past_spec_files() {
  printf '%s\n' "$1" | tr -d '\r' | awk '
    function flush(   i, j, s) {
      if (nf > 60) { nspec = 0 }
      for (i = 1; i <= nspec; i++) {
        s = specs[i]; sc[s]++
        for (j = 1; j <= nf; j++) if (files[j] !~ /^specs\// && files[j] !~ /^(\.claude\/areas\.txt|scripts\/ci\/(mocks|hotspots|spec-roots|cta-pages|private-names|shared-paths|setup-paths)\.txt|\.claude\/(rules|rules-own|generated-pages)\.txt|AGENTS\.md|STATUS\.md)$/ && files[j] !~ /^status\/stubs\//) pc[s SUBSEP files[j]]++
      }
      nspec = 0; nf = 0; delete specs; delete files; delete sp
    }
    /^@@/ { flush(); next }
    NF == 0 { next }
    {
      files[++nf] = $0
      if (match($0, /^specs\/[0-9]+-[A-Za-z0-9_-]+/)) {
        s = substr($0, RSTART, RLENGTH)
        if (!(s in sp)) { sp[s] = 1; specs[++nspec] = s }
      }
    }
    END {
      flush()
      for (key in pc) {
        split(key, parts, SUBSEP)
        if (pc[key] * 2 > sc[parts[1]]) print parts[1] "\t" parts[2]
      }
    }' | sort -u
}

# changed_paths PATHS
# PATHS are the paths an issue's body names, one a line. A body that names a
# screen's files (packages/ or design/) and also mentions a plugin or CI path
# in passing (the file of a size limit, say) is screen work: only its other
# paths count, so it is not bundled with the plugin's drive scripts. A body
# that names no screen file keeps every path.
changed_paths() {
  CP_PATHS=$1 awk "$BUNDLE_AWK"'BEGIN { n = split(ENVIRON["CP_PATHS"], P, "\n"); c = changed_paths(P, n, Q); for (i = 1; i <= c; i++) print Q[i] }'
}

# plan_units GUESSES RUNNING
# Bundle ready issues by the files they are guessed to touch. Prints:
#   unit  NUMBERS(space)  TITLES(" | ")  WHY  FILES(comma)
#   hold  NUMBER  TITLE  After: TITLE [shares: FILE] (after: N)
#                                      (touches a running issue's files; FILE is
#                                      one they share, or [tooling] for plugin or
#                                      CI work, which shares one test suite)
# Issues whose guesses overlap, directly or through a third, are one unit
# (one agent, one pull request); the rest are separate units. An issue that
# overlaps a running unit is held, never started. Units never share a file.
# PLAN_LISTED (environment, space separated) names the issues whose first line
# lists their files: when both a ready issue and a running one list theirs, only
# a listed file they share holds it, never the test suite they share (#2444).
plan_units() {
  { printf '%s\n' "$1" | sed 's/^/G\t/'; printf '%s\n' "$2" | sed 's/^/R\t/'; } | tr -d '\r' | awk -F'\t' '
    # A folder many areas share (a package, its source or test folder) says nothing about which work an issue is: two issues naming only it are not one change (#3823).
    function broad(p) { return p ~ /^packages\/[^\/]+(\/(src|test|tests))?\/?$/ }
    # A path the project says changes only add to (PLAN_ADD_ONLY, space separated, read from its own file by plan.sh): two issues naming it each add a file of their own there, so it is no file they share. A file inside it, edited by both, is still shared (#4922).
    function addonly(p,   q) { q = p; sub(/^\.\//, "", q); sub(/\/$/, "", q); return q != "" && index(" " ENVIRON["PLAN_ADD_ONLY"] " ", " " q " ") > 0 }
    function ov(a, b, strict, notool,   na, nb, fa, fb, i, j, x, y, c, best) {
      best = ""; na = split(a, fa, ","); nb = split(b, fb, ",")
      for (i = 1; i <= na; i++) for (j = 1; j <= nb; j++) {
        x = fa[i]; y = fb[j]
        if (x == "" || y == "") continue
        if (addonly(x) || addonly(y)) continue
        if (strict && (broad(x) || broad(y))) continue
        if (notool && (x == "@tooling" || y == "@tooling")) continue
        if (strict && (x ~ /^(\.\/)?docs(\/|$)/ || y ~ /^(\.\/)?docs(\/|$)/)) continue  # a shared docs folder joins no two issues (#1891)
        c = ""
        if (x == y) c = x
        else if (x ~ /\/$/ && index(y, x) == 1) c = y
        else if (y ~ /\/$/ && index(x, y) == 1) c = x
        # The path named is the first by name, never the first in the order the two lists happened to be written in, so two looks word one hold alike; the tooling tag only when nothing else is shared (#4922).
        if (c != "" && (best == "" || (best == "@tooling" && c != "@tooling") || (c != "@tooling" && c < best))) best = c
      }
      return best
    }
    function find(i) { while (par[i] != i) i = par[i]; return i }
    function listed(n) { return n != "" && index(" " ENVIRON["PLAN_LISTED"] " ", " " n " ") > 0 }
    function asked(n) { return index(" " ENVIRON["ASKED_ISSUES"] " ", " " n " ") > 0 }
    # An issue whose change will be held for the builder read (READ_ISSUES, from reads_held) is never bundled with one that is not.
    function reads(i) { return index(" " ENVIRON["READ_ISSUES"] " ", " " num[i] " ") > 0 }
    # Plugin and CI work shares one test suite, so it always goes together:
    # any path under plugin/, scripts/ci/ or .github/ also carries "@tooling", but for a list changes only add to (#7376).
    function tooling(f,   t, m, i) { m = split(f, t, ","); for (i = 1; i <= m; i++) if (t[i] ~ /^(plugin|scripts\/ci|\.github)\// && !addonly(t[i])) return f ",@tooling"; return f }
    $1 == "G" && $2 != "" { n++; num[n] = $2; title[n] = $3; files[n] = tooling($4); par[n] = n; sz[n] = 1 }
    $1 == "R" && $2 != "" { r++; rtitle[r] = $2; rfiles[r] = tooling($3); rnum[r] = $4 }
    END {
      cap = (ENVIRON["PLAN_BUNDLE_MAX"] + 0 > 0) ? ENVIRON["PLAN_BUNDLE_MAX"] + 0 : 4  # a bundle is a few issues; the rest stay loose units (#1891)
      for (i = 1; i <= n; i++) {
        held[i] = ""
        for (k = 1; k <= r; k++) { s = ov(files[i], rfiles[k], 0, listed(num[i]) && listed(rnum[k])); if (s != "") { held[i] = rtitle[k] (s == "@tooling" ? " [tooling]" : " [shares: " s "]"); heldn[i] = rnum[k]; break } }
      }
      for (i = 1; i <= n; i++) if (held[i] == "") for (j = i + 1; j <= n; j++) if (held[j] == "" && reads(i) == reads(j)) {
        # A listed issue (its own Touches line) is never merged with an unlisted one on the tooling
        # tag alone (#3104): unlike the hold pass above, which only drops the tag when both sides
        # list their files (#2444), either side listing is enough to require a real shared path here,
        # since a merge (unlike a hold) lets one member stand in for a member that plainly named its
        # own files, with a broad guess that was never that members own.
        s = ov(files[i], files[j], 1, listed(num[i]) || listed(num[j]))
        if (s != "") {
          a = find(i); b = find(j)
          if (a != b && sz[a] + sz[b] <= cap) { par[b] = a; sz[a] += sz[b] } else s = ""
          if (s != "" && why[a] == "") why[a] = s
        }
      }
      for (i = 1; i <= n; i++) if (held[i] == "") {
        g = find(i)
        if (!(g in seen)) { seen[g] = 1; order[++u] = g }
        members[g] = members[g] (members[g] == "" ? "" : " ") num[i]
        titles[g] = titles[g] (titles[g] == "" ? "" : " | ") title[i]
        cnt[g]++
        merged[g] = merged[g] (merged[g] == "" ? "" : ",") files[i]
      }
      for (x = 1; x <= u; x++) { g = order[x]; draft[g] = reads(g) }
      for (x = 1; x <= u; x++) {
        g = order[x]
        w = ""
        if (cnt[g] > 1) {
          s = why[g]; sub(/\/$/, "", s)
          w = (cnt[g] == 2 ? "both" : "all " cnt[g]) " change " s
          if (s == "@tooling") w = (cnt[g] == 2 ? "both are" : "all " cnt[g] " are") " plugin or CI work, which shares one test suite"
        }
        m = split(merged[g], mf, ","); out = ""; owner = 0
        delete used
        for (q = 1; q <= m; q++) if (mf[q] != "" && mf[q] != "@tooling" && !(mf[q] in used)) {
          used[mf[q]] = 1
          # A draft for the builder read starts beside the work that needs no read: a file the two share belongs to that work, so the units stay apart.
          if (draft[g]) { shared = 0; for (y = 1; y <= u; y++) if (!draft[order[y]] && ov(mf[q], merged[order[y]]) != "") shared = order[y]; if (shared) { if (!broad(mf[q])) { owner = shared; by = mf[q] }; continue } }
          out = out (out == "" ? "" : ",") mf[q]
        }
        # A draft with no file of its own would be published on no area, so it waits for the work that owns them (#5584).
        if (out == "" && owner) {
          t = titles[owner]; sub(/ \| .*/, "", t); k = split(members[g], dn, " "); j = split(titles[g], dt, " \\| ")
          for (q = 1; q <= k; q++) printf "hold\t%s\t%s\tAfter: %s [shares: %s] (after: %s)\n", dn[q], (j == k ? dt[q] : titles[g]), t, by, members[owner]
          continue
        }
        printf "unit\t%s\t%s\t%s\t%s\n", members[g], titles[g], w, out
      }
      for (i = 1; i <= n; i++) if (held[i] != "") printf "hold\t%s\t%s\tAfter: %s%s\n", num[i], title[i], held[i], (heldn[i] != "" ? " (after: " heldn[i] ")" : "")
    }'
}

# rush_first UNITS RUSH
# UNITS are plan_units lines; RUSH is the issue numbers a builder pressed Start
# this next or Start now on (space separated, from work-requests.sh). The
# units that carry one of them come first, in their order, so the proposed
# round leads with the bundle a rush asked for; the rest keep their order.
# A rush's issues were bundled with everything they share an area with by
# plan_units already, and with each other first.
rush_first() {
  [ -n "$2" ] || { printf '%s\n' "$1"; return 0; }
  printf '%s\n' "$1" | awk -F'\t' -v rush="$2" '
    BEGIN { r = split(rush, rr, " ") }
    {
      hit = 0
      if ($1 == "unit") { m = split($2, mm, " "); for (i = 1; i <= m; i++) for (j = 1; j <= r; j++) if (mm[i] == rr[j]) hit = 1 }
      if (hit) first[++f] = $0; else rest[++t] = $0
    }
    END { for (i = 1; i <= f; i++) print first[i]; for (i = 1; i <= t; i++) print rest[i] }'
}

# apply_units ROUND UNITS SLOTS [MAINFIX [PRIORITY [ASKED]]]
# SLOTS is the builder's limit; ASKED is the issues the builder asked for, in the order asked.
# Swap the "dispatch N TITLE" goals of a propose_round result for the
# units: one goal per unit, bundles ranked before loose issues (more issues
# first), at most SLOTS of them (the rest deferred, named by their issues),
# and one "hold" line per issue that waits, each saying on what: running
# work, or what hold_reasons (below) found. A bundle reads
# "dispatch 12 14<TAB>Title | Title<TAB>Why together: both change ...".
# When everything is held the stop line says so: work in flight when only
# running work holds it, else what each hold line names.
apply_units() {
  printf '%s\n' "$1" | awk -v slots="${3:-2}" -v units="$2" -v first=" ${4:-} " -v prio="${5:-}" -v askd=" ${6:-} " '
    # The place in the project priorities of the best-placed issue of NUMS (0 when none is in one).
    function best(nums,   x, k, i, b) { k = split(nums, x, " "); b = 0; for (i = 1; i <= k; i++) if ((x[i] in pr) && (b == 0 || pr[x[i]] < b)) b = pr[x[i]]; return b }
    function bestwhy(nums,   x, k, i, b) { k = split(nums, x, " "); b = best(nums); for (i = 1; i <= k; i++) if ((x[i] in pr) && pr[x[i]] == b) return pw[x[i]]; return "" }
    # A unit carrying an issue that fixes a failure on main (the fourth argument) never waits behind the running round.
    function isfix(nums,   x, k, i) { k = split(nums, x, " "); for (i = 1; i <= k; i++) if (index(first, " " x[i] " ")) return 1; return 0 }
    BEGIN {
      np = split(prio, pl, "\n"); for (i = 1; i <= np; i++) { split(pl[i], pf, "\t"); if (pf[1] != "") { pr[pf[1]] = pf[2] + 0; pw[pf[1]] = pf[3] } }
      na = split(askd, al, " "); for (i = 1; i <= na; i++) if (al[i] != "" && !(al[i] in ap)) ap[al[i]] = i  # the order asked
      n = split(units, raw, "\n")
      # Bundles first: units carrying more issues rank ahead, in plan order
      # among equals, so a round fills with bundles before loose issues.
      for (i = 1; i <= n; i++) { ul[i] = raw[i]; split(raw[i], f, "\t"); w[i] = (f[1] == "unit") ? split(f[2], tmp, " ") : 0 }
      # A unit with an issue that fixes a failure on main (the fourth argument) outranks every bundle.
      for (i = 1; i <= n; i++) if (w[i] > 0) { split(raw[i], ff, "\t"); m = split(ff[2], tm, " "); for (j = 1; j <= m; j++) if (index(first, " " tm[j] " ")) w[i] += 9000 }
      # A unit carrying an issue the builder asked for by name (the sixth argument) comes next: nothing goes ahead of it but a fix for main (#2122).
      for (i = 1; i <= n; i++) if (w[i] > 0) { split(raw[i], ff, "	"); m = split(ff[2], tm, " "); bp = 0; for (j = 1; j <= m; j++) { p = ap[tm[j]]; if (p > 0 && (bp == 0 || p < bp)) bp = p }; if (bp > 0) w[i] += 3000 + 900 - bp }
      # A unit in a project priority (the fifth argument) comes next, the first entry first: after a fix for main, before any bundle.
      for (i = 1; i <= n; i++) if (w[i] > 0) { split(raw[i], ff, "\t"); b = best(ff[2]); if (b > 0) w[i] += 500 - b }
      for (i = 2; i <= n; i++) { v = ul[i]; c = w[i]; j = i - 1; while (j > 0 && w[j] < c) { ul[j + 1] = ul[j]; w[j + 1] = w[j]; j-- } ul[j + 1] = v; w[j + 1] = c }
      for (i = 1; i <= n; i++) {
        split(ul[i], f, "\t")
        if (f[1] == "unit") {
          if (++started <= slots) {
            line = "dispatch " f[2] "\t" f[3]
            if (f[4] != "") line = line "\tWhy together: " f[4]
            if (isfix(f[2])) line = line "\tFirst: A fix for a failure on main"
            else if (best(f[2]) > 0 && bestwhy(f[2]) != "") line = line "\tFirst: " bestwhy(f[2])
            goals[++g] = line
          } else { deferred++; piece = "#" f[2]; gsub(/ /, " #", piece); dn = dn (dn == "" ? "" : ", ") piece }
        } else if (f[1] == "hold") { holds[++h] = "hold " f[2] "\t" f[3] "\t" f[4]; if (f[4] !~ /^After: /) reasoned++ }
      }
    }
    /^dispatch / { if (!done) { for (i = 1; i <= g; i++) print goals[i]; done = 1 } next }
    /^defer / { next }
    /^stop:/ {
      if (!done) { for (i = 1; i <= g; i++) print goals[i]; done = 1 }
      for (i = 1; i <= h; i++) print holds[i]
      if (deferred > 0) print "defer " deferred " unit(s): " "the limit of " slots " agent" (slots == 1 ? "" : "s") " a round is reached" " (" dn ")"
      if (g == 0 && other == 0 && h > 0 && reasoned) { print "stop: everything left waits on what its hold line names; publish the round with each hold and its reason"; next }
      if (g == 0 && other == 0 && h > 0) { print "stop: work is in flight; nothing to propose until it lands"; next }
    }
    !/^(stop:|defer )/ { other++ }
    { print }'
}
