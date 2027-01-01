#!/bin/sh
# The project's areas (specs/010-work, "Areas"): the parts of a project that a
# round keeps apart, so two units in the same files are seen as such whatever
# words they use. The list is one file the project keeps, `.claude/areas.txt`:
#
#   # NAME     the paths it covers, separated by spaces; a folder ends in /
#   watering   specs/030-watering/ src/schedule.ts src/water/
#   beds       specs/031-beds/ src/beds/
#
# A path may also be the start of file names ("src/water-" covers
# src/water-log.ts). A round names a unit's areas by name, or by a path inside
# one: the path becomes every area it falls in, or that falls in it. Pure:
# every function takes text and prints text; tests/run.sh covers each.

# areas_read FILE: the areas file FILE as a round reads it: its own lines, then one area of its own for every spec folder
# (specs/NAME/ in the project) that no line holds, named for the folder. A design's build names its spec folder and often
# no other file, so without this it is on no area, shows nothing that it is free of the running work, and is proposed
# every round and never started (#5743). An empty list stays empty: a project that keeps none is not given one.
areas_read() {
  ar_list=$(cat "$1" 2>/dev/null)
  [ -n "$ar_list" ] || return 0
  printf '%s\n' "$ar_list"
  [ -d specs ] || return 0
  for ar_d in specs/*/; do if [ -d "$ar_d" ]; then printf '%s\n' "${ar_d%/}/"; fi; done | AREA_LIST=$ar_list awk '
    BEGIN {
      n = split(ENVIRON["AREA_LIST"], L, "\n")
      for (l = 1; l <= n; l++) {
        s = L[l]; gsub(/\r/, "", s); if (s ~ /^[ \t]*#/) continue
        k = split(s, w, /[ \t]+/); j = 1; while (j <= k && w[j] == "") j++
        if (j > k) continue
        named[w[j]] = 1
        for (i = j + 1; i <= k; i++) { sub(/^\.\//, "", w[i]); if (w[i] != "") path[++np] = w[i] }
      }
    }
    {
      for (i = 1; i <= np; i++) if (index($0, path[i]) == 1 || index(path[i], $0) == 1) next
      name = $0; sub(/^specs\//, "", name); sub(/\/$/, "", name); gsub(/[ \t,|]+/, "-", name)
      if (name in named) name = "spec-" name
      print name " " $0
    }'
}

# without_sample_rounds LIST LINES: LINES (comments, one a line) less every round whose named areas are all unknown to
# LIST. A published round names its areas from the project's own list, so such a round is a sample a test run posted
# (#5850), and a look reads past it. A round that names no area, or a path (unlisted-lib.sh), and every round where there is no list, stays.
without_sample_rounds() {
  [ -n "$1" ] || { printf '%s\n' "$2"; return 0; }
  printf '%s\n' "$2" | AREA_LIST=$1 awk '
    BEGIN {
      n = split(ENVIRON["AREA_LIST"], l, "\n")
      for (i = 1; i <= n; i++) { m = split(l[i], w, /[ \t\r]+/); j = 1; while (j <= m && w[j] == "") j++; if (j <= m && w[j] !~ /^#/) known[w[j]] = 1 }
    }
    index($0, "sipnship-proposal {") {
      s = $0; named = 0; hit = 0
      while (match(s, /"areas":\[[^]]*\]/)) {
        a = substr(s, RSTART + 9, RLENGTH - 10); s = substr(s, RSTART + RLENGTH); gsub(/[\\"]/, "", a)
        k = split(a, x, ","); for (i = 1; i <= k; i++) if (x[i] != "") { named++; if (x[i] in known || index(x[i], "/")) hit = 1 }
      }
      if (named && !hit) next
    }
    { print }'
}

# round_areas LIST ROUND [WHERE]
# LIST is the areas file's text, ROUND the round file's. Prints ROUND with
# each unit, hold and apart line's `areas:` (or the older `files:`) field
# rewritten to the area names it means, or one "error<TAB>MESSAGE" line when
# a value is on no area, the list is empty, or a unit or hold names no area.
# The value "none" says the line is on no area of the list: it names none.
# WHERE names the list in the message (default .claude/areas.txt).
round_areas() {
  printf '%s\n' "$2" | AREA_LIST=$1 AREA_WHERE=${3:-.claude/areas.txt} awk '
    function trim(s) { sub(/^[ \t]+/, "", s); sub(/[ \t]+$/, "", s); return s }
    function bad(msg) { print "error\t" msg; failed = 1; exit }
    function resolve(v,   i, j, out, hit) {
      v = trim(v); sub(/^\.\//, "", v)
      if (v in named) return v
      out = ""
      for (i = 1; i <= na; i++) {
        hit = 0
        for (j = 1; j <= np[i]; j++) {
          p = path[i, j]
          if (index(v, p) == 1 || index(p, v) == 1) hit = 1
        }
        if (hit) out = out (out == "" ? "" : ",") name[i]
      }
      return out
    }
    BEGIN {
      where = ENVIRON["AREA_WHERE"]
      n = split(ENVIRON["AREA_LIST"], ln, "\n")
      for (l = 1; l <= n; l++) {
        s = ln[l]; gsub(/\r/, "", s); s = trim(s)
        if (s == "" || s ~ /^#/) continue
        k = split(s, w, /[ \t]+/)
        na++; name[na] = w[1]; named[w[1]] = 1; np[na] = 0
        for (i = 2; i <= k; i++) { sub(/^\.\//, "", w[i]); path[na, ++np[na]] = w[i] }
      }
      if (na == 0) bad("this project keeps no list of areas at " where "; write one, an area a line: its name, then the paths it covers")
    }
    /^[ \t]*(unit|hold|apart):/ {
      kind = $0; sub(/:.*/, "", kind); kind = trim(kind)
      np2 = split($0, part, /\|/); out = part[1]; seen = 0
      for (q = 2; q <= np2; q++) {
        s = trim(part[q]); key = s; sub(/:.*/, "", key); key = tolower(trim(key))
        if (key != "areas" && key != "files") { out = out "| " s " "; continue }
        v = trim(substr(s, index(s, ":") + 1)); m = split(v, vs, ","); names = ""; delete got
        # "none": on no area of the list, so it shares an area with nothing (the plan says it of a hold, and of a unit whose files are on none).
        if (tolower(v) == "none") { out = out "| areas: "; seen = 1; continue }
        for (i = 1; i <= m; i++) {
          if (trim(vs[i]) == "") continue
          r = resolve(vs[i])
          if (r == "" && index(trim(vs[i]), "/") > 0 && trim(vs[i]) !~ /[\047"`$ ]/ && system("test -e \047" trim(vs[i]) "\047") != 0) bad(trim(vs[i]) " does not exist in this project, so it names no area; name one of the areas on the list in " where ", or a path that exists")
          if (r == "") bad(trim(vs[i]) " is not an area on the list in " where "; name one of its areas, or a path inside one")
          c = split(r, rs, ",")
          for (j = 1; j <= c; j++) if (!(rs[j] in got)) { got[rs[j]] = 1; names = names (names == "" ? "" : ", ") rs[j] }
        }
        if (names != "") { out = out "| areas: " names " "; seen = 1 }
      }
      who = part[1]; sub(/^[^:]*:/, "", who)
      if (!seen && kind != "apart") bad("the " kind " " trim(who) " names no area; add | areas: NAME, from the list in " where)
      sub(/ $/, "", out); buf = buf out "\n"; next
    }
    { buf = buf $0 "\n" }
    END { if (!failed) printf "%s", buf }'
}

# area_problem ROUND RUNNING [STARTED [EVER]]
# ROUND is round_areas' output; RUNNING is running_units' (below). The
# first way the round breaks the area rule, in words that say what to do, or
# nothing when it keeps it:
#   two units of the round share an area: bundle them, or hold one behind the
#     other;
#   a held unit shares an area with a unit it does not wait on;
#   a unit shares an area with a running unit it is not part of: give its
#     issues to that unit, or hold them behind it.
# An `apart:` line naming an issue of each side, with its why, lets the two
# run side by side: the reason is stated, and the Work tab shows it. A unit
# marked `listed: yes` (every one of its issues lists its own files) is never
# refused for sharing an area alone, on either side of the check: it relies on
# the literal file check the plan already made, not the coarse area (#2452).
# STARTED are the unit issue lists of the latest started round, EVER those of every
# started round read (published_units). A unit already published as started is not
# new work: publishing it again, to add its pr:, is never refused for the areas of
# other running units (#5814). It is one when its issues are all in a unit of
# STARTED, or, with a pr: on its line, in a unit of EVER.
area_problem() {
  printf '%s\n' "$1" | AREA_RUNNING=$2 AREA_STARTED=${3:-} AREA_EVER=${4:-} awk '
    function trim(s) { sub(/^[ \t]+/, "", s); sub(/[ \t]+$/, "", s); return s }
    function nums(s) { s = trim(s); gsub(/[#,]/, " ", s); gsub(/[ \t]+/, " ", s); return trim(s) }
    function field(line, want,   k, i, s, key) {
      k = split(line, f, /\|/)
      for (i = 2; i <= k; i++) { s = trim(f[i]); key = s; sub(/:.*/, "", key); if (tolower(trim(key)) == want) return trim(substr(s, index(s, ":") + 1)) }
      return ""
    }
    function meets(a, b,   x, y, i, j, nx, ny) {
      nx = split(a, x, " "); ny = split(b, y, " ")
      for (i = 1; i <= nx; i++) for (j = 1; j <= ny; j++) if (x[i] == y[j]) return 1
      return 0
    }
    function shared(a, b,   x, y, i, j, nx, ny) {
      nx = split(a, x, /, */); ny = split(b, y, /, */)
      for (i = 1; i <= nx; i++) for (j = 1; j <= ny; j++) if (x[i] != "" && x[i] == y[j]) return x[i]
      return ""
    }
    function within(a, list,   k, x, i, n, all, rows, m) {
      m = split(list, rows, "\n"); n = split(a, x, " ")
      for (k = 1; k <= m; k++) {
        all = (n > 0)
        for (i = 1; i <= n; i++) if (index(" " rows[k] " ", " " x[i] " ") == 0) all = 0
        if (all) return 1
      }
      return 0
    }
    function apart(a, b,   k) { for (k = 1; k <= nap; k++) if (meets(ap[k], a) && meets(ap[k], b)) return 1; return 0 }
    function hashes(s) { gsub(/ /, ", #", s); return "#" s }
    function say(msg) { print msg; done = 1; exit }
    /^[ \t]*unit:/ { s = $0; sub(/^[ \t]*unit:/, "", s); sub(/\|.*/, "", s); nu++; ui[nu] = nums(s); ua[nu] = field($0, "areas"); ul[nu] = (tolower(field($0, "listed")) == "yes"); us[nu] = within(ui[nu], ENVIRON["AREA_STARTED"]) || (field($0, "pr") != "" && within(ui[nu], ENVIRON["AREA_EVER"])); next }
    /^[ \t]*hold:/ { s = $0; sub(/^[ \t]*hold:/, "", s); sub(/\|.*/, "", s); nh++; hi[nh] = nums(s); ha[nh] = field($0, "areas"); hw[nh] = nums(field($0, "after")); hl[nh] = (tolower(field($0, "listed")) == "yes"); next }
    /^[ \t]*apart:/ {
      s = $0; sub(/^[ \t]*apart:/, "", s); sub(/\|.*/, "", s)
      if (field($0, "why") == "") say("the apart line " trim(s) " gives no why; say why those issues run apart with | why: ...")
      nap++; ap[nap] = nums(s); next
    }
    END {
      if (done) exit
      for (i = 1; i <= nu; i++) for (j = i + 1; j <= nu; j++) {
        a = shared(ua[i], ua[j])
        if (a != "" && !apart(ui[i], ui[j]) && !ul[i] && !ul[j] && !(us[i] && us[j])) say(hashes(ui[i]) " and " hashes(ui[j]) " are two units in one area, " a "; bundle them into one unit, or hold one behind the other (hold: " ui[j] " | after: " ui[i] " | areas: " a "); to run them side by side anyway, say why on an apart: line")
      }
      for (h = 1; h <= nh; h++) for (i = 1; i <= nu; i++) {
        a = shared(ha[h], ua[i])
        if (a != "" && !meets(hw[h], ui[i]) && !apart(hi[h], ui[i]) && !hl[h] && !ul[i]) say("the held " hashes(hi[h]) " shares the area " a " with " hashes(ui[i]) " but waits on something else; hold it after that unit (after: " ui[i] ")")
      }
      nr = split(ENVIRON["AREA_RUNNING"], rl, "\n")
      for (r = 1; r <= nr; r++) {
        if (rl[r] == "") continue
        split(rl[r], rf, "\t"); ri = rf[1]; gsub(/,/, " ", ri)
        for (i = 1; i <= nu; i++) {
          if (meets(ui[i], ri)) continue
          if (us[i]) continue  # already started: refusing its update protects nothing (#5814)
          if (ul[i]) continue  # its own Touches line is the literal truth; a running unit area alone never holds it (#2452)
          a = shared(ua[i], rf[2])
          if (a != "" && !apart(ui[i], ri)) say("the unit " hashes(ui[i]) " is in the area " a ", which the running unit " hashes(ri) " owns; give it to that unit (add it to the line of that unit), or hold it after that unit (hold: " ui[i] " | after: " ri " | areas: " a "), or say why it runs apart on an apart: line")
        }
      }
    }'
}

# publish_problem ROUND RUNNING [STARTED [EVER]]: area_problem as publishing and the approval ask it (#5443). A unit that fixes a failure
# on main runs beside the work under way rather than be held behind it, since that work cannot land while main is red.
publish_problem() {
  pb_err=$(area_problem "$1" "$2" "${3:-}" "${4:-}")
  if [ -n "$pb_err" ] && [ -n "$2" ]; then
    pb_apart=$(main_fix_apart "$1" "$2")
    [ -z "$pb_apart" ] || pb_err=$(area_problem "$1
$pb_apart" "$2" "${3:-}" "${4:-}")
  fi
  printf '%s' "$pb_err"
}

# main_fix_apart ROUND RUNNING: an "apart:" line for each unit of ROUND holding an issue that fixes a failure on main
# (fixes_main on its title and the start of its text, rank-lib.sh), naming it and the running issues. One REST read an issue.
main_fix_apart() {
  command -v fixes_main >/dev/null 2>&1 || . "$here/rank-lib.sh"
  mf_running=$(printf '%s\n' "$2" | cut -f1 | tr ',\n' '  ')
  printf '%s\n' "$1" | sed -n 's/^[ \t]*unit:\([^|]*\).*/\1/p' | tr ',#' '  ' | while IFS= read -r mf_nums; do
    for mf_n in $mf_nums; do
      mf_text=$(gh api "repos/{owner}/{repo}/issues/$mf_n" --jq '.title + " " + ((.body // "") | .[0:300] | gsub("[\r\n]+"; " "))' 2>/dev/null | tr -d '\r' | tr '\n' ' ')
      [ "$(fixes_main "$mf_text")" = yes ] || continue
      echo "apart: $mf_nums $mf_running | why: a fix for a failure on main goes ahead of the work under way"
      break
    done
  done
}

# running_units COMMENTS IN_PROGRESS [OPEN_PRS [ALL_OPEN]]
# COMMENTS are the drive issue's comment bodies, one per line. IN_PROGRESS is
# the open issues labeled In progress, one number per line. Prints each unit
# of the latest started round that still has an issue in progress, one
# "ISSUES<TAB>AREAS" line, both comma separated: the areas a running unit
# owns, so publish-round.sh can give new work in them to that unit or hold it
# behind it. Nothing when no round runs.
# A unit also runs while its pull request is open, whatever State its issues
# show (as running_round counts it): the optional third argument is the open
# pull requests' numbers, one per line, and a unit whose "pr" is among them runs.
# RUNNING_FREED (environment, one number a line or spaced), when set, are issues this same look already
# found no evidence for (idle_in_progress, idle-lib.sh): a unit is running only while it has evidence, so
# these count as not In progress here whatever their label still says, and a unit left with none of its
# issues live or open is not running (#2451).
# RUNNING_NARROWED (environment), wide_running's lines, when set, give the areas of the units it names (#6784).
running_units() {
  ru_m=$(printf '%s\n' "$1" | tr -d '\r' | grep -F 'sipnship-proposal {"status":"started"' | tail -n 1 \
    | sed 's/.*sipnship-proposal {"status":"started",//; s/"held":.*//')
  [ -n "$ru_m" ] || return 0
  printf '%s\n' "$ru_m" | RU_NARROW=${RUNNING_NARROWED:-} awk -v withpr="${RUNNING_WITH_PR:-}" -v haveall="${4+yes}" -v al="$(printf '%s\n' "${4:-}" | tr -d '\r' | tr '\n' ' ')" -v ip="$(printf '%s\n' "$2" | tr -d '\r' | tr '\n' ' ')" -v op="$(printf '%s\n' "${3:-}" | tr -d '\r' | tr '\n' ' ')" -v fr="$(printf '%s\n' "${RUNNING_FREED:-}" | tr -d '\r' | tr '\n' ' ')" '
    BEGIN {
      n = split(ip, a, " "); for (i = 1; i <= n; i++) if (a[i] != "") live[a[i]] = 1
      n = split(op, a, " "); for (i = 1; i <= n; i++) if (a[i] != "") opn[a[i]] = 1
      n = split(al, a, " "); for (i = 1; i <= n; i++) if (a[i] != "") alln[a[i]] = 1
      n = split(fr, a, " "); for (i = 1; i <= n; i++) if (a[i] != "") delete live[a[i]]  # evidence says it is freed, whatever the label still shows (#2451)
      n = split(ENVIRON["RU_NARROW"], a, "\n"); for (i = 1; i <= n; i++) if (split(a[i], nf, "\t") >= 1 && nf[1] != "") { narrowed[nf[1]] = 1; nar[nf[1]] = nf[2] }
    }
    {
      k = split($0, part, /\{"issues":/)
      for (p = 2; p <= k; p++) {
        u = part[p]
        if (!match(u, /^\[[0-9, ]*\]/)) continue
        is = substr(u, 2, RLENGTH - 2); gsub(/ /, "", is)
        ar = ""
        if (match(u, /"areas":\[[^]]*\]/)) { ar = substr(u, RSTART + 9, RLENGTH - 10); gsub(/"/, "", ar) }
        if (is in narrowed) ar = nar[is]  # the files of its open pull request say what it owns now (#6784)
        m = split(is, ns, ","); on = 0
        pr = ""; if (match(u, /"pr":[0-9]+/)) pr = substr(u, RSTART + 5, RLENGTH - 5)
        if (haveall == "yes" && pr != "" && !(pr in alln)) continue  # its pull request merged or closed: the unit has landed (#2104)
        if (pr != "" && (pr in opn)) on = 1
        for (i = 1; i <= m; i++) if (ns[i] in live) on = 1
        if (on) print is "\t" ar (withpr == "yes" ? "\t" pr : "")
      }
    }'
}
