#!/bin/sh
# The plan reads areas the way publish-round.sh does (specs/010-work, "Areas"),
# so what it proposes can be published as it is: a ready issue in an area the
# running round's unit owns is a hold behind that unit, never a dispatch, and
# two units in one area are one unit. Pure: every function takes text and
# prints text; tests/run.sh covers each. Needs areas-lib.sh (round_areas,
# running_units).

# AREA_AWK: the area readers as awk functions, used by the functions here, the
# priorities and the plan (plan-ready-lib.sh), so a unit's areas are read inside
# the one pass that needs them and never with a process a unit (#3955). No
# apostrophe may appear in it.
AREA_AWK='
  function areas_load(list,   L, n, l, s, w, k, i) {
    if (areas_text == list && areas_loaded) return
    areas_text = list; areas_loaded = 1; na = 0
    n = split(list, L, "\n")
    for (l = 1; l <= n; l++) {
      s = L[l]; gsub(/\r/, "", s); gsub(/^[ \t]+|[ \t]+$/, "", s)
      if (s == "" || s ~ /^#/) continue
      k = split(s, w, /[ \t]+/); na++; aname[na] = w[1]; anp[na] = 0
      for (i = 2; i <= k; i++) { sub(/^\.\//, "", w[i]); apath[na, ++anp[na]] = w[i] }
    }
  }
  function unit_areas(list, files,   F, m, f, v, i, j, p, hit, seen, out) {
    if (list == "" || files == "") return ""
    areas_load(list)
    m = split(files, F, /[,\n]/)
    for (f = 1; f <= m; f++) {
      v = F[f]; gsub(/^[ \t]+|[ \t]+$/, "", v); sub(/^\.\//, "", v)
      if (v == "") continue
      for (i = 1; i <= na; i++) {
        hit = (v == aname[i])
        for (j = 1; j <= anp[i] && !hit; j++) { p = apath[i, j]; if (index(v, p) == 1 || (v ~ /[\/]$/ && index(p, v) == 1) || (index(v, "/") && index(p, v) == 1)) hit = 1 }
        if (hit && !(aname[i] in seen)) { seen[aname[i]] = 1; out = out (out == "" ? "" : ",") aname[i] }
      }
    }
    return out
  }
  # A whole folder named where files are asked for (#6967): a path ending in a slash (a spec own folder is one feature, so
  # it is not), a package or its source or test folder, or a top folder by its bare name. named_only is FILES without them.
  function whole_folder(p) {
    gsub(/^[ \t]+|[ \t]+$/, "", p); sub(/^\.\//, "", p)
    if (p ~ /^specs\/[^\/]+\/$/) return 0
    return p ~ /\/$/ || p ~ /^packages\/[^\/]+(\/(src|test|tests))?$/ || p ~ /^(plugin|packages|scripts|specs|design|docs|\.github)$/
  }
  function named_only(files,   F, n, i, out) {
    n = split(files, F, /,/)
    for (i = 1; i <= n; i++) if (F[i] != "" && !whole_folder(F[i])) out = out (out == "" ? "" : ",") F[i]
    return out
  }
  function broad_free(files,   F, n, i, out) {
    n = split(files, F, /[,\n]/)
    for (i = 1; i <= n; i++) if (F[i] != "" && F[i] !~ /^(\.\/)?docs(\/|$)/ && F[i] !~ /^[ \t]*(\.\/)?packages\/[^\/]+(\/(src|test|tests))?\/?[ \t]*$/) out = out (out == "" ? "" : ",") F[i]
    return out
  }
  function title_area_files(title, areas,   t, L, n, i, w, name, out) {
    if (areas == "") return ""
    t = " " tolower(title) " "; gsub(/[^a-z0-9]+/, " ", t)
    n = split(areas, L, "\n")
    for (i = 1; i <= n; i++) {
      gsub(/\r/, "", L[i]); if (L[i] ~ /^#/ || split(L[i], w) < 2) continue
      name = tolower(w[1]); gsub(/-/, " ", name); if (index(t, " " name " ")) out = out (out == "" ? "" : ",") w[2]
    }
    return out
  }
'

# unit_areas LIST FILES
# The area names (comma separated) of the comma-separated FILES, by the
# project's areas LIST (the areas file's text). Nothing when LIST is empty or
# a file is on no area; the others still count. A path of two parts or more is in every area whose path it begins (a folder, or part of a file name), round_file's and publish-round's own
# rule, so the two never disagree and a wide one is held as files not known, never a unit the publisher refuses (#3823); bundling ignores a package's (broad_free_files). A bare top name ("src") is no folder.
unit_areas() {
  [ -n "$1" ] && [ -n "$2" ] || return 0
  UA_LIST=$1 UA_FILES=$2 awk "$AREA_AWK"'BEGIN { print unit_areas(ENVIRON["UA_LIST"], ENVIRON["UA_FILES"]) }'
}

# broad_free_files FILES
# The comma-separated FILES without a project's shared docs folder (docs/ and what is in it). Many unrelated issues name a file there (a mission, a plan, a decision), so such a file places an issue in an area for holds but never joins two issues into one unit (#1891). A spec folder is not broad; a package folder, or its source or test folder, by itself is, the folders plan_units' broad() ignores (#3823).
broad_free_files() {
  BF_FILES=$1 awk "$AREA_AWK"'BEGIN { s = broad_free(ENVIRON["BF_FILES"]); if (s != "") print s }'
}

# areas_meet A B
# "yes" when two comma separated lists of area names share one.
areas_meet() {
  printf '%s\n%s\n' "$1" "$2" | awk '
    NR == 1 { n = split($0, a, ","); for (i = 1; i <= n; i++) if (a[i] != "") x[a[i]] = 1; next }
    { n = split($0, b, ","); for (i = 1; i <= n; i++) if (b[i] != "" && (b[i] in x)) hit = 1 }
    END { print (hit ? "yes" : "no") }'
}

# area_units LIST UNITS RUNNING TITLES [GUESSES]
# UNITS are plan_units' lines (unit NUMBERS TITLES WHY FILES, hold NUMBER TITLE
# After: TITLE), RUNNING running_units' lines ("ISSUES<TAB>AREAS", commas), TITLES
# "NUMBER<TAB>TITLE" lines. Prints the lines the round can publish:
#   a unit in an area a running unit owns (and not part of it) becomes one
#     "hold<TAB>NUMBER<TAB>TITLE<TAB>After: RUNNING TITLE" per issue;
#   units that share an area become one unit (the first's place, issues in
#     order, why "both change the X area");
#   every other line passes as it came.
# With no areas LIST the lines pass unchanged.
# GUESSES are the plan's "NUMBER<TAB>TITLE<TAB>FILES" lines. A bundle that spans too many areas to place is taken
# apart and each issue judged by its own files, so one wide issue never holds one that names its files (#5658).
# PLAN_LISTED (environment, space separated) names the issues whose first line
# lists their files, the way plan_units reads it: a unit whose every issue
# lists its files relies on the literal check plan_units already made, and is
# never held behind a running unit, nor bundled with another unit, by area
# alone (#2452); only a unit with a guessed issue still reads areas for that.
area_units() {
  if [ -z "$1" ]; then printf '%s\n' "$2"; return 0; fi
  { printf '%s\n' "${5:-}" | sed 's/^/G\t/'; printf '%s\n' "$3" | sed 's/^/R\t/'; printf '%s\n' "$4" | sed 's/^/T\t/'; printf '%s\n' "$2" | sed 's/^/U\t/'; } | tr -d '\r' | AREA_LIST=$1 awk -F'\t' "$AREA_AWK"'
    function find(i) { while (par[i] != i) i = par[i]; return i }
    function asked(nums,   t) { split(nums, t, " "); return index(" " ENVIRON["ASKED_ISSUES"] " ", " " t[1] " ") > 0 }
    function listed_all(nums,   t, k, i) { k = split(nums, t, " "); if (k == 0) return 0; for (i = 1; i <= k; i++) if (t[i] == "" || index(" " ENVIRON["PLAN_LISTED"] " ", " " t[i] " ") == 0) return 0; return 1 }
    function meet(a, b,   x, y, i, j, nx, ny) {
      nx = split(a, x, ","); ny = split(b, y, ",")
      for (i = 1; i <= nx; i++) for (j = 1; j <= ny; j++) if (x[i] != "" && x[i] == y[j]) return x[i]
      return ""
    }
    function inrun(nums, issues,   x, y, i, j, nx, ny) {
      nx = split(nums, x, " "); gsub(/,/, " ", issues); ny = split(issues, y, " ")
      for (i = 1; i <= nx; i++) for (j = 1; j <= ny; j++) if (x[i] == y[j]) return 1
      return 0
    }
    function add(nums, title, w, files,   t) { n++; num[n] = nums; ttl[n] = title; why[n] = w; fl[n] = files; ar[n] = unit_areas(ENVIRON["AREA_LIST"], files); mar[n] = unit_areas(ENVIRON["AREA_LIST"], broad_free(files)); sz[n] = split(nums, t, " "); par[n] = n; line[++L] = "u" n }
    function broadmax() { return (ENVIRON["PLAN_BROAD_AREAS"] + 0 > 0) ? ENVIRON["PLAN_BROAD_AREAS"] + 0 : 6 }
    # 1 when the bundle is too wide to place and every one of its issues has files of its own to be judged by.
    function apart(nums, files,   t, b, k, i) { k = split(nums, t, " "); if (k < 2 || split(unit_areas(ENVIRON["AREA_LIST"], files), b, ",") <= broadmax()) return 0; for (i = 1; i <= k; i++) if (own[t[i]] == "") return 0; return 1 }
    $1 == "G" && $2 != "" { own[$2] = $4; next }
    $1 == "R" && $2 != "" { r++; ri[r] = $2; ra[r] = $3 }
    $1 == "T" && $2 != "" { tt[$2] = $3 }
    $1 == "U" && $2 == "unit" {
      if (!apart($3, $6)) { add($3, $4, $5, $6); next }
      k = split($3, one, " "); q = split($4, ot, " \\| ")
      for (i = 1; i <= k; i++) add(one[i], (q == k ? ot[i] : $4), "", own[one[i]])
      next
    }
    $1 == "U" && $2 != "unit" && $2 != "" { line[++L] = "o"; other[L] = $2 "\t" $3 "\t" $4 "\t" $5 }
    END {
      bmax = broadmax(); cap = (ENVIRON["PLAN_BUNDLE_MAX"] + 0 > 0) ? ENVIRON["PLAN_BUNDLE_MAX"] + 0 : 4  # a bundle is a few issues; past it the rest stay loose units (#1891)
      for (i = 1; i <= n; i++) {
        held[i] = ""; if (listed_all(num[i])) continue  # its own Touches line is the literal truth; areas alone never hold it (#2452)
        if (split(ar[i], broad, ",") > bmax) {  # no files named, only guessed: a guess spanning many areas clashes with all, so it is held alone (#2766)
          held[i] = "Its files are not known: " (fl[i] !~ /^([^,]*\/[^.,\/]*,)*[^,]*\/[^.,\/]*$/ ? "it names none" : "the folders it names are too wide to place (" fl[i] ")") ", and the guess spans " split(ar[i], broad, ",") " areas. The agent'"'"'s turn: name its files on its first line (Touches: PATH PATH) to place it"; continue }
        for (k = 1; k <= r; k++) if (!inrun(num[i], ri[k]) && (am = meet(ar[i], ra[k])) != "") {
          first = ri[k]; sub(/[ ,].*/, "", first)
          wo = ri[k]; gsub(/[ ,]+/, " ", wo)  # the issues of the running unit, so a reader can tell when the wait ended
          held[i] = "After: " (first in tt && tt[first] != "" ? tt[first] : "#" first) " [area: " am "] (after: " wo ")"  # the area the two share, so a wrong hold is seen for what it is (#2444)
          break
        }
      }
      for (i = 1; i <= n; i++) if (held[i] == "") for (j = i + 1; j <= n; j++) if (held[j] == "") {
        if (listed_all(num[i]) || listed_all(num[j])) continue  # a unit with its own file list is never bundled with another by area alone (#2452)
        s = meet(mar[i], mar[j])
        # an issue asked for by name is bundled by the files it shares like any other, with asked and unasked issues alike (#2122)
        if (s != "") { a = find(i); b = find(j); if (a != b && sz[a] + sz[b] <= cap) { par[b] = a; sz[a] += sz[b]; if (sh[a] == "") sh[a] = s } }
      }
      for (i = 1; i <= n; i++) if (held[i] == "") {
        g = find(i)
        mem[g] = mem[g] (mem[g] == "" ? "" : " ") num[i]
        tl[g] = tl[g] (tl[g] == "" ? "" : " | ") ttl[i]
        cnt[g] += split(num[i], tmp, " ")
        fs[g] = fs[g] (fs[g] == "" || fl[i] == "" ? "" : ",") fl[i]
        if (why[g] == "" && why[i] != "") why[g] = why[i]
      }
      for (x = 1; x <= L; x++) {
        l = line[x]
        if (substr(l, 1, 1) == "o") { print other[x]; continue }
        i = substr(l, 2) + 0
        if (held[i] != "") {
          m = split(num[i], ns, " "); q = split(ttl[i], ts, " \\| ")
          for (k = 1; k <= m; k++) printf "hold\t%s\t%s\t%s\n", ns[k], (q == m ? ts[k] : ttl[i]), held[i]
          continue
        }
        g = find(i)
        if (g != i) continue
        w = why[g]
        if (cnt[g] > split(num[i], tmp, " ") && sh[g] != "") w = (cnt[g] == 2 ? "both" : "all " cnt[g]) " change the " sh[g] " area"
        printf "unit\t%s\t%s\t%s\t%s\n", mem[g], tl[g], w, fs[g]
      }
    }'
}

# dispatch_area_holds ROUND UNITS LIST
# ROUND is apply_units' lines: "dispatch NUMS<TAB>TITLES[<TAB>Why together:
# ...][<TAB>First: ...]", "hold NUM<TAB>TITLE<TAB>REASON", "defer ...",
# "stop: ...". UNITS are the same plan_units/area_units lines the round's
# dispatches were built from ("unit<TAB>NUMS<TAB>TITLES<TAB>WHY<TAB>FILES").
# LIST is the project's areas file's text (round_areas' LIST).
#
# apply_units ranks and fills the round's slots without reading the
# project's named areas, so two dispatches it kept can still share one (an
# asked-for unit and a priority unit, say, both in "queue"), which
# publish-round.sh refuses outright (#2136). Walked in the round's own
# order (a fix for main first, then what was asked for, then a priority,
# then the rest), the first dispatch in an area keeps its place; a later
# one in the same area becomes a hold behind it instead, naming it, so the
# round the plan builds always publishes. With no areas list, or a dispatch
# on no area, nothing changes: publish-round.sh then reads each unit's own
# files as its area, and a unit on no area shares one with nothing.
dispatch_area_holds() {
  if [ -z "$3" ]; then printf '%s\n' "$1"; return 0; fi
  { printf '%s\n' "$2" | sed 's/^/U\t/'; printf '%s\n' "$1" | sed 's/^/R\t/'; } | tr -d '\r' | AREA_LIST=$3 awk -F'\t' "$AREA_AWK"'
    function meet(a, b,   x, y, i, j, nx, ny) {
      nx = split(a, x, ","); ny = split(b, y, ",")
      for (i = 1; i <= nx; i++) for (j = 1; j <= ny; j++) if (x[i] != "" && x[i] == y[j]) return x[i]
      return ""
    }
    function listed_all(nums,   t, k, i) { k = split(nums, t, " "); if (k == 0) return 0; for (i = 1; i <= k; i++) if (t[i] == "" || index(" " ENVIRON["PLAN_LISTED"] " ", " " t[i] " ") == 0) return 0; return 1 }
    function sharefile(a, b,   x, y, i, j, nx, ny, p, q) {
      nx = split(a, x, ","); ny = split(b, y, ",")  # a folder counts for what lies under it
      for (i = 1; i <= nx; i++) for (j = 1; j <= ny; j++) {
        p = x[i]; q = y[j]; gsub(/^\.\/|\/$/, "", p); gsub(/^\.\/|\/$/, "", q)
        if (p != "" && q != "" && (p == q || index(p, q "/") == 1 || index(q, p "/") == 1)) return (length(p) >= length(q) ? p : q)
      }
      return ""
    }
    $1 == "U" && $2 == "unit" && !($3 in ufil) { ufil[$3] = $6 }
    $1 != "R" { next }
    {
      line = $0; sub(/^R\t/, "", line)
      if (line !~ /^dispatch [0-9]/) { print line; next }
      split(line, f, "\t")
      nums = f[1]; sub(/^dispatch /, "", nums)
      area = ""; files = ""
      if (nums in ufil) { files = ufil[nums]; area = unit_areas(ENVIRON["AREA_LIST"], files) }
      lst = listed_all(nums); won = ""; how = ""; holds = files; harea = area
      if (lst) { holds = named_only(files); if (holds != files) harea = unit_areas(ENVIRON["AREA_LIST"], holds) }  # a whole folder on its own first line holds nobody behind it (#6967)
      # two listed dispatches are held only for a file they share, never by area alone (#2535)
      for (g = 1; g <= ng && won == ""; g++) {
        if (lst && glst[g]) { if ((am = sharefile(files, gfil[g])) != "") { won = g; how = "shares: " am } }
        else if (area != "" && (am = meet(area, garea[g])) != "") { won = g; how = "area: " am }
      }
      if (won != "") {
        m = split(nums, ns, " "); q = split(f[2], ts, " \\| ")
        for (k = 1; k <= m; k++) printf "hold %s\t%s\tAfter: %s [%s] (after: %s)\n", ns[k], (q == m ? ts[k] : f[2]), gtitle[won], how, gnums[won]
        next
      }
      ng++; garea[ng] = harea; gfil[ng] = holds; glst[ng] = lst; gtitle[ng] = f[2]; sub(/ \| .*/, "", gtitle[ng]); gnums[ng] = nums
      print line
    }'
}

# held_area_holds LIST UNITS HELD PUBLISHED TITLES
# HELD are published_held_areas' lines ("ISSUES<TAB>WAITSON<TAB>AREAS"),
# PUBLISHED published_holds' lines (the held issues still true). A unit in an
# area a held issue of the last published round names, when that issue does not
# wait on it, is refused by publish-round.sh; the issue follows the held one
# instead: one "hold<TAB>NUMBER<TAB>TITLE<TAB>After: HELD TITLE" per issue, so
# an issue the builder asked for by name keeps its place. Other lines pass.
held_area_holds() {
  if [ -z "$1" ] || [ -z "$3" ] || [ -z "$4" ]; then printf '%s\n' "$2"; return 0; fi
  { printf '%s\n' "$3" | sed 's/^/H\t/'; printf '%s\n' "$4" | cut -f2 | sed 's/^/P\t/'; printf '%s\n' "$5" | sed 's/^/T\t/'; printf '%s\n' "$2" | sed 's/^/U\t/'; } | tr -d '\r' | AREA_LIST=$1 awk -F'\t' "$AREA_AWK"'
    function has(list, nums,   x, y, i, j, nx, ny) {
      gsub(/,/, " ", list); gsub(/,/, " ", nums)
      nx = split(list, x, " "); ny = split(nums, y, " ")
      for (i = 1; i <= nx; i++) for (j = 1; j <= ny; j++) if (x[i] != "" && x[i] == y[j]) return 1
      return 0
    }
    function meet(a, b,   x, y, i, j, nx, ny) {
      nx = split(a, x, ","); ny = split(b, y, ",")
      for (i = 1; i <= nx; i++) for (j = 1; j <= ny; j++) if (x[i] != "" && x[i] == y[j]) return x[i]
      return ""
    }
    function listed_all(nums,   t, k, i) { k = split(nums, t, " "); if (k == 0) return 0; for (i = 1; i <= k; i++) if (t[i] == "" || index(" " ENVIRON["PLAN_LISTED"] " ", " " t[i] " ") == 0) return 0; return 1 }
    $1 == "H" && $2 != "" { h++; hi[h] = $2; hw[h] = $3; ha[h] = $4 }
    $1 == "P" && $2 != "" { pub[$2] = 1 }
    $1 == "T" && $2 != "" { tt[$2] = $3 }
    $1 == "U" && $2 != "" { u[++n] = $0 }
    END {
      for (i = 1; i <= n; i++) {
        split(substr(u[i], 3), f, "\t"); nums = f[2]; by = ""
        if (f[1] == "unit") for (k = 1; k <= h; k++) {
          first = hi[k]; sub(/,.*/, "", first)
          if (listed_all(nums) || !(first in pub) || has(hw[k], nums) || (am = meet(unit_areas(ENVIRON["AREA_LIST"], f[5]), ha[k])) == "") continue
          by = "After: " (first in tt && tt[first] != "" ? tt[first] : "#" first) " [area: " am "] (after: " first ")"; break
        }
        if (by == "") { printf "%s\t%s\t%s\t%s", f[1], f[2], f[3], f[4]; if (f[1] == "unit") printf "\t%s", f[5]; printf "\n"; continue }
        m = split(nums, ns, " "); q = split(f[3], ts, " \\| ")
        for (k = 1; k <= m; k++) printf "hold\t%s\t%s\t%s\n", ns[k], (q == m ? ts[k] : f[3]), by
      }
    }'
}

# title_area_files TITLE AREAS
# An issue whose body names no path is placed by its title: the first path of
# every area whose name (a hyphen read as a space) the title says as a whole
# word, comma separated. Nothing when AREAS is empty or no name is said.
title_area_files() {
  [ -n "$2" ] || return 0
  TA_TITLE=$1 TA_AREAS=$2 awk "$AREA_AWK"'BEGIN { print title_area_files(ENVIRON["TA_TITLE"], ENVIRON["TA_AREAS"]) }'
}
