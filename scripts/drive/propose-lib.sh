#!/bin/sh
# The plan publishes its own proposal (#2101): the round it builds is written
# as a round file and published to the Work tab by publish-round.sh in the same
# run, with no model in between, so what the tab shows is what the plan made
# and what a dispatch starts. A run with nothing new still publishes that it
# looked. Sourced by plan.sh after round-sizing-lib.sh and area-plan-lib.sh;
# round_file is pure and tests/run.sh covers it. round_areas_safe needs
# areas-lib.sh (round_areas, area_problem), already sourced by plan.sh before
# this file; a caller that only wants round_file need not source it.

# round_file ROUND UNITS AREAS ISSUES SIZED [STALL]
# ROUND is the plan's goal lines, UNITS the plan_units/area_units lines
# ("unit<TAB>NUMS<TAB>TITLES<TAB>WHY<TAB>FILES"), AREAS the project's areas
# list (empty: each unit's own files stand for its areas), ISSUES the open
# issues' numbers, one a line, so a pull request's own hold line is never read
# as an issue's, SIZED the plan's sized words. Prints the round file:
#   status: proposed
#   unit: 12 14 | why: both change ... | areas: watering   one per dispatch goal
#   hold: 16 | why: ... | after: 12                         one per issue held
#   sized: ...
#   stall: ...                                              when every ready issue is held, the plan's stall words
# An issue is named once: a unit first, then the first hold that names it. A
# unit on no area of the list says `areas: none`; a hold says none too, since
# it starts nothing and is planned again next run. A unit whose every issue
# lists its own files (PLAN_LISTED, environment, space separated, as plan_units
# and area_units read it) carries `| listed: yes`, so publish-round.sh's area
# check and the approval step's join check trust that file list over the area
# too, the same way area_units already does (#2452).
round_file() {
  { printf '%s\n' "$2" | sed 's/^/U\t/'; printf '%s\n' "$4" | sed 's/^/I\t/'; printf '%s\n' "$1" | sed 's/^/R\t/'; } | tr -d '\r' | RF_AREAS=$3 awk -F'\t' -v sized="$5" -v stall="${6:-}" '
    function trim(s) { sub(/^[ \t]+/, "", s); sub(/[ \t]+$/, "", s); return s }
    function clean(s) { gsub(/\|/, "/", s); gsub(/[ \t]+/, " ", s); return trim(s) }
    function cap1(s) { return toupper(substr(s, 1, 1)) substr(s, 2) }
    function areas_of(files,   n, f, i, j, v, hit, any, out, seen) {
      out = ""; unplaced = ""; unknown = 1; n = split(files, f, ",")
      for (i = 1; i <= n; i++) {
        v = trim(f[i]); sub(/^\.\//, "", v); if (v == "" || v == "@tooling") continue
        unknown = 0
        if (!na) { if (!(v in seen)) { seen[v] = 1; out = out (out == "" ? "" : ", ") v }; continue }
        any = 0
        for (a = 1; a <= na; a++) {
          hit = (v == aname[a])
          for (j = 1; j <= anp[a] && !hit; j++) if (index(v, apath[a, j]) == 1 || index(apath[a, j], v) == 1) hit = 1
          if (hit) any = 1
          if (hit && !(aname[a] in seen)) { seen[aname[a]] = 1; out = out (out == "" ? "" : ", ") aname[a] }
        }
        # A listed path in no area is named, so the plan can say which one to add to the areas file (#3399).
        if (!any) unplaced = unplaced (unplaced == "" ? "" : " ") v
      }
      return out == "" ? "none" : out
    }
    function fresh(nums,   n, x, i, out) { n = split(nums, x, /[ ,#]+/); out = ""; for (i = 1; i <= n; i++) if (x[i] ~ /^[0-9]+$/ && !(x[i] in used)) { used[x[i]] = 1; out = out (out == "" ? "" : " ") x[i] }; return out }
    # A unit whose every issue lists its own files (PLAN_LISTED, as plan_units and area_units read it) carries that forward as "listed: yes", so publish-round.sh and the approval step trust its own files over the coarse area too (#2452).
    function asked(nums,   t, k, i) { k = split(nums, t, " "); for (i = 1; i <= k; i++) if (index(" " ENVIRON["ASKED_ISSUES"] " ", " " t[i] " ")) return 1; return 0 }
    function listed1(x) { return x != "" && index(" " ENVIRON["PLAN_LISTED"] " ", " " x " ") > 0 }
    function listed_all(nums,   t, k, i) { k = split(nums, t, " "); if (k == 0) return 0; for (i = 1; i <= k; i++) if (!listed1(t[i])) return 0; return 1 }
    BEGIN {
      n = split(ENVIRON["RF_AREAS"], ln, "\n")
      for (l = 1; l <= n; l++) {
        s = trim(ln[l]); if (s == "" || s ~ /^#/) continue
        k = split(s, w, /[ \t]+/); na++; aname[na] = w[1]; anp[na] = 0
        for (i = 2; i <= k; i++) { sub(/^\.\//, "", w[i]); apath[na, ++anp[na]] = w[i] }
      }
      print "status: proposed"
    }
    $1 == "U" && $2 == "unit" { files[$3] = $6; next }
    $1 == "I" && $2 ~ /^[0-9]+$/ { issue[$2] = 1; next }
    $1 != "R" { next }
    {
      line = $0; sub(/^R\t/, "", line); sub(/^[0-9]+\. /, "", line)
      split(line, f, "\t")
      if (f[1] ~ /^dispatch [0-9]/) {
        nums = substr(f[1], 10); why = ""
        for (i = 2; i in f; i++) if (f[i] ~ /^Why together: /) why = substr(f[i], 15)
        nums = fresh(nums); if (nums == "") next
        ar = areas_of(files[substr(f[1], 10)])
        if (asked(nums)) why = "You asked for this with Start this next" (why != "" ? "; " why : "")  # the round note says so (#5366)
        if (na && unknown) why = (why != "" ? why "; " : "") "No file is known for it, so this look could not work out its area"
        if (unplaced != "") why = (why != "" ? why "; " : "") "No area holds " unplaced ": add it to .claude/areas.txt"
        out = "unit: " nums (why != "" ? " | why: " clean(why) : "") " | areas: " ar (listed_all(nums) ? " | listed: yes" : "")
        units[++nu] = out
        next
      }
      if (f[1] ~ /^hold [0-9]+$/) {
        num = substr(f[1], 6); if (!(num in issue)) next
        why = f[3]; after = ""
        if (match(why, /\(after: [0-9 ,#]+\)/)) { after = substr(why, RSTART + 8, RLENGTH - 9); gsub(/[#,]/, " ", after); after = trim(after); why = trim(substr(why, 1, RSTART - 1) substr(why, RSTART + RLENGTH)) }
        sub(/^Held in the last proposed round: /, "", why); sub(/; it takes no slot until that changes$/, "", why)
        if (why ~ /^Held in the last proposed round/) why = "Held in the last proposed round"
        if (why ~ /^After: /) {
          # The hold names what the two share (#2444): a file or folder, an area of the list, or the test suite of plugin or CI work.
          wt = substr(why, 8); since = "it changes the same files"
          if (match(wt, / \[shares: [^]]*\]/)) { since = "both change " substr(wt, RSTART + 10, RLENGTH - 11); wt = substr(wt, 1, RSTART - 1) substr(wt, RSTART + RLENGTH) }
          else if (match(wt, / \[area: [^]]*\]/)) { since = "both are in the " substr(wt, RSTART + 8, RLENGTH - 9) " area"; wt = substr(wt, 1, RSTART - 1) substr(wt, RSTART + RLENGTH) }
          else if (match(wt, / \[tooling\]/)) { since = "both are plugin or CI work, which shares one test suite"; wt = substr(wt, 1, RSTART - 1) substr(wt, RSTART + RLENGTH) }
          why = "Waits for \"" trim(wt) "\" to land first, since " since
        }
        why = clean(why); if (why == "") why = "Held this round"
        if (asked(num)) why = substr(why, 1, 140) "; you asked for it, so it goes first once that changes"
        held[num] = "hold: " num " | why: " cap1(substr(why, 1, 200)) (after != "" ? " | after: " after : "") " | areas: none"
        horder[++nh] = num
        next
      }
    }
    END {
      for (i = 1; i <= nu; i++) print units[i]
      for (i = 1; i <= nh; i++) { num = horder[i]; if (fresh(num) != "") print held[num] }
      if (sized != "") print "sized: " substr(clean(sized), 1, 160)
      sub(/^stall: /, "", stall); if (stall != "") print "stall: " substr(clean(stall), 1, 200)
    }'
  # A unit the limit left out is a hold saying so (round-sizing-lib.sh); its issues are in no unit.
  rf_defer=$(printf '%s\n' "$1" | sed 's/^[0-9]*\. //' | grep '^defer [0-9]* unit(s):' || :)  # none is the usual case, never a failure under set -e
  [ -z "$rf_defer" ] || deferred_holds "$rf_defer" | sed 's/$/ | areas: none/'
}

# keep_placed_areas PREVIOUS LIST [RUNNING] < ROUNDFILE
# PREVIOUS are proposed_units' lines of the last proposed round
# ("ISSUES<TAB>AREAS<TAB>LISTED"), LIST the areas file's text, RUNNING
# running_units' lines. A unit this look could put on no area, whose issues the
# last round had placed, is never published on none in its place (#5584): it
# keeps those areas and says so, or, where another unit of the round or a
# running one is already in them, waits for the next look. A unit whose files
# are on no line of the list was worked out, and stays as it came.
keep_placed_areas() {
  KP_PREV=$1 KP_LIST=$2 KP_RUN=${3:-} awk '
    function take(list,   a, i, n) { n = split(list, a, /[, ]+/); for (i = 1; i <= n; i++) if (a[i] != "") used[a[i]] = 1 }
    BEGIN {
      n = split(ENVIRON["KP_LIST"], l, "\n")
      for (i = 1; i <= n; i++) { sub(/^[ \t]+/, "", l[i]); if (split(l[i], w, /[ \t\r]+/) && w[1] !~ /^#/ && w[1] != "") known[w[1]] = 1 }
      n = split(ENVIRON["KP_PREV"], l, "\n")
      for (i = 1; i <= n; i++) { if (split(l[i], f, "\t") < 2 || f[2] == "") continue; k = split(f[1], t, ","); for (j = 1; j <= k; j++) was[t[j]] = f[2] }
      n = split(ENVIRON["KP_RUN"], l, "\n")
      for (i = 1; i <= n; i++) if (split(l[i], f, "\t") >= 2) take(f[2])
    }
    { line[++nl] = $0 }
    /^unit: / && !/\| areas: none$/ { s = $0; if (sub(/.*\| areas: /, "", s)) { sub(/ *\|.*/, "", s); take(s) } }
    END {
      for (x = 1; x <= nl; x++) {
        s = line[x]
        if (s !~ /^unit: / || s !~ /could not work out its area.*\| areas: none$/) { print s; continue }
        nums = substr(s, 7); sub(/ *\|.*/, "", nums)
        out = ""; clash = 0; split("", got); k = split(nums, t, " ")
        for (i = 1; i <= k; i++) {
          m = split(was[t[i]], a, /[, ]+/)
          for (j = 1; j <= m; j++) if ((a[j] in known) && !(a[j] in got)) { got[a[j]] = 1; out = out (out == "" ? "" : ", ") a[j]; if (a[j] in used) clash = 1 }
        }
        if (out == "") { print s; continue }
        if (clash) { print "hold: " nums " | why: This look could not work out its area, and other work is already where the last look placed it, so it waits for the next look | areas: none"; continue }
        take(out)
        sub(/could not work out its area/, "could not work out its area and keeps the one from the last look", s)
        sub(/areas: none$/, "areas: " out, s); print s
      }
    }'
}

# round_file_check < ROUNDFILE
# Reads a round file back. Prints nothing and succeeds when every line is one
# the publisher knows and none holds another line inside it; otherwise prints
# the first bad line's number and fails (#2540).
round_file_check() {
  awk '
    /^(status|sized|stall|widest): / { next }
    /^(unit|hold): / {
      s = $0; n = gsub(/(unit|hold): [0-9]+[0-9 ]* \| /, "&", s)
      if (n > 1 || $0 !~ / \| areas: [^|]*(\| listed: yes)?$/) { printf "a damaged line (line %d)", NR; exit 1 }
      next }
    { printf "a damaged line (line %d)", NR; exit 1 }'
}

# round_areas_safe ROUND UNITS LIST RUNNING [TITLES]
# ROUND is apply_units' lines (plain, unnumbered: "dispatch NUMS\tTITLE[...]",
# "hold NUM\tTITLE\tREASON", "defer ...", "stop: ..."), UNITS area_units'
# lines, LIST the project's areas file's text, RUNNING running_units' lines.
# A unit's own files can place it in an area area_units' own check (unit_areas)
# did not see, once the round file resolves them the way publish-round.sh
# will (round_file's own match, read fresh against the same list): a unit the
# plan judged safe to dispatch can still name a running unit's area once
# written out, and publish-round.sh then refuses the whole round for the one
# unit it would never have let land (#2820). Before the round goes anywhere,
# it is read back through round_areas and area_problem exactly as
# publish-round.sh reads them; a dispatch they would refuse becomes a hold
# behind the running unit instead, in the shape area_problem itself suggests
# (hold: NUMS | after: NUMS | areas: NAME), so the rest of the round still
# publishes. Bounded to the round's own dispatch count, so a round that still
# fails some other way is returned as it came rather than looped forever.
# It asks publish_problem, so a fix for a failure on main runs apart here as it
# does there. With no areas list each unit's own files are its areas, as when
# the round is published. With nothing running the round passes unchanged.
round_areas_safe() {
  rs_round=$1; rs_units=$2; rs_list=$3; rs_running=${4:-}; rs_titles=${5:-}
  if [ -z "$rs_running" ]; then printf '%s\n' "$rs_round"; return 0; fi
  rs_named=$rs_list; [ -n "$rs_named" ] || rs_named=$(guessed_areas "$rs_units")
  rs_bound=$(($(printf '%s\n' "$rs_round" | grep -c '^dispatch ') + 1))
  rs_n=0
  while [ "$rs_n" -lt "$rs_bound" ]; do
    rs_n=$((rs_n + 1))
    rs_file=$(round_file "$rs_round" "$rs_units" "$rs_list" "" "")
    rs_err=$(publish_problem "$(round_areas "$rs_named" "$rs_file")" "$rs_running")
    rs_nums=$(printf '%s' "$rs_err" | sed -n 's/.*(hold: \([0-9][0-9 ]*\) | after: \([0-9][0-9 ]*\) | areas: \([^)]*\)).*/\1\t\2\t\3/p')
    [ -n "$rs_nums" ] || break
    rs_target=$(printf '%s' "$rs_nums" | cut -f1)
    rs_after=$(printf '%s' "$rs_nums" | cut -f2)
    rs_area=$(printf '%s' "$rs_nums" | cut -f3)
    rs_first=${rs_after%% *}
    rs_atitle=$(printf '%s\n' "$rs_titles" | awk -F'\t' -v n="$rs_first" '$1 == n { print $2; found = 1 } END { if (!found) print "#" n }')
    rs_round=$(printf '%s\n' "$rs_round" | awk -F'\t' -v t="$rs_target" -v a="$rs_after" -v ar="$rs_area" -v at="$rs_atitle" '
      function trim(s) { sub(/^[ \t]+/, "", s); sub(/[ \t]+$/, "", s); return s }
      BEGIN { tt = trim(t) }
      $1 ~ /^dispatch [0-9]/ {
        n = $1; sub(/^dispatch /, "", n)
        if (trim(n) == tt) { print "hold " n "\t" $2 "\tAfter: " at " [area: " ar "] (after: " a ")"; next }
      }
      { print }')
  done
  printf '%s\n' "$rs_round"
}

# guessed_areas UNITS: the areas list of a project that keeps none, each unit's
# own files standing for its areas, as publish-round.sh is given it.
guessed_areas() {
  echo "# Guessed by the plan from each unit's files: this project keeps no list of areas."; echo "unplaced .scratch/drive/unplaced"
  printf '%s\n' "$1" | awk -F'\t' '$1 == "unit" { n = split($5, f, ","); for (i = 1; i <= n; i++) if (f[i] != "" && f[i] != "@tooling" && !(f[i] in s)) { s[f[i]] = 1; print f[i] " " f[i] } }'
}

# publisher_running COMMENTS FACTS: the units publish-round.sh counts as running
# (#6248): from the started round and every open issue of FACTS (board-now.sh's
# lines) labelled In progress, whatever else is known of it. A unit whose change
# is held for the owner, or that nobody is on, still counts while its label says
# so, so the plan proposes nothing in its area that publishing would refuse.
publisher_running() {
  running_units "$1" "$(printf '%s\n' "$2" | tr -d '\r' | awk -F'\t' '$1 == "issue" && ("," $4 ",") ~ /,state: ?in-progress,/ { print $2 }')"
}

# publish_proposal ROUND UNITS AREAS FACTS SIZED [STALL [RUNNING [TITLES [PREVIOUS]]]]
# Writes the round file to .scratch/drive/round.txt and publishes it with
# publish-round.sh, then prints one line the round's report carries:
#   published: <publish-round's own line>
#   not published: <why, in its words>
# PLAN_PUBLISH=no (a dry run, and the suite) writes the file and publishes
# nothing, and says so. With no areas list the unit's own files are its areas,
# written beside the round file for publish-round.sh to read. RUNNING and
# TITLES, when given, run the round through round_areas_safe first, so a
# unit that would still be refused for a running unit's area is held instead,
# and the rest of the round publishes (#2820). PREVIOUS are the last proposed
# round's units, for keep_placed_areas.
publish_proposal() {
  mkdir -p .scratch/drive 2>/dev/null
  pp_round=$1; pp_list=$3; pp_areas=.claude/areas.txt
  if [ -z "$pp_list" ]; then
    pp_areas=.scratch/drive/areas-guessed.txt
    guessed_areas "$2" > "$pp_areas"
  fi
  pp_round=$(round_areas_safe "$pp_round" "$2" "$pp_list" "${7:-}" "${8:-}")
  # The file is built beside the round file, read back and checked, and moved into place whole: a line spliced into another (#2540) is built again once and never published.
  pp_tmp=.scratch/drive/round.txt.$$; pp_try=0; pp_ok=no
  while [ "$pp_try" -lt 2 ] && [ "$pp_ok" = no ]; do
    pp_try=$((pp_try + 1))
    round_file "$pp_round" "$2" "$pp_list" "$(printf '%s\n' "$4" | awk -F'\t' '$1 == "issue" { print $2 }')" "$5" "${6:-}" > "$pp_tmp"
    if [ -n "$pp_list" ] && [ -n "${9:-}" ]; then keep_placed_areas "$9" "$pp_list" "${7:-}" < "$pp_tmp" > "$pp_tmp.kept" && mv -f "$pp_tmp.kept" "$pp_tmp"; fi
    [ -z "${PLAN_WIDEST:-}" ] || printf 'widest: %s\n' "$(printf '%s' "$PLAN_WIDEST" | tr -d '\r' | cut -c1-200)" >> "$pp_tmp"  # the round's note says it once (#6784)
    round_file_check < "$pp_tmp" > /dev/null && pp_ok=yes
  done
  if [ "$pp_ok" = no ]; then echo "not published: the round file came out with $(round_file_check < "$pp_tmp"); the plan is read again next run"; return 0; fi
  mv -f "$pp_tmp" .scratch/drive/round.txt
  if [ "${PLAN_PUBLISH:-yes}" = no ]; then echo "not published: this run was told not to publish (a dry run); the round is in .scratch/drive/round.txt"; return 0; fi
  # Under the look's bound the publish gets the time left, the look's grace included, less five seconds: the cap on the plan's own GitHub calls does not
  # reach a script it starts, and a publish cut by the outer bound would lose the round the plan made (#3876).
  pp_t=""; case "${PLAN_SECONDS:-}" in ''|*[!0-9]*) ;; *) if command -v plan_tick >/dev/null 2>&1 && command -v timeout >/dev/null 2>&1; then plan_tick; pp_t=$((PLAN_SECONDS + ${PLAN_PUBLISH_GRACE:-0} - plan_el - 5)); [ "$pp_t" -ge 1 ] || pp_t=1; fi ;; esac
  if [ -n "$pp_t" ]; then pp_out=$(timeout "$pp_t" sh "$here/publish-round.sh" --areas "$pp_areas" .scratch/drive/round.txt 2>&1); pp_rc=$?
  else pp_out=$(sh "$here/publish-round.sh" --areas "$pp_areas" .scratch/drive/round.txt 2>&1); pp_rc=$?; fi
  pp_first=$(printf '%s\n' "$pp_out" | sed -n 1p)
  [ "$pp_rc" -ne 124 ] || pp_first="the publish did not finish in the $pp_t seconds the look had left, so this round was not published"
  if [ "$pp_rc" -eq 0 ]; then echo "published: $pp_first"; else echo "not published: ${pp_first:-publish-round.sh ended with $pp_rc}"; fi
}
