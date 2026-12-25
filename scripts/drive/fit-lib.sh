#!/bin/sh
# Whether a proposed unit fits beside what is already under way (specs/010-work,
# "The drive"). Two questions, asked by the plan and by the approval in the same
# words: does the unit share a file or an area with a change of the running round
# that is open, not held and not landed yet (#5393), and would publishing the
# round as started accept it (#5205). Needs areas-lib.sh, area-plan-lib.sh,
# bundle-lib.sh and guess-lib.sh. Only change_files, unit_files and approve_fit
# call gh; the rest take text and print text.

# round_changes COMMENTS OPEN PULLS
# COMMENTS holds the drive issue's comments, one a line; OPEN the open pull
# requests that are not held, one number a line; PULLS the pull lines
# ("NUMBER<TAB>held<TAB>CLOSES..."). One "PR<TAB>ISSUES<TAB>AREAS" line for each
# unit of the latest started round that has a change open: the one the round
# names for it, or one that closes one of its issues. ISSUES spaced, AREAS as
# the round published them, comma separated.
round_changes() {
  rc_m=$(printf '%s\n' "$1" | tr -d '\r' | grep -F 'sipnship-proposal {"status":"started"' | tail -n 1 \
    | sed 's/.*sipnship-proposal {"status":"started",//; s/"held":.*//')
  [ -n "$rc_m" ] && [ -n "$2" ] || return 0
  RC_OPEN=$2 RC_PULLS=$3 RC_MARK=$rc_m awk 'BEGIN {
    n = split(ENVIRON["RC_OPEN"], a, /[ \t\r\n]+/); for (i = 1; i <= n; i++) if (a[i] != "") op[a[i]] = 1
    np = split(ENVIRON["RC_PULLS"], rows, "\n")
    k = split(ENVIRON["RC_MARK"], part, /\{"issues":/)
    for (p = 2; p <= k; p++) {
      u = part[p]
      if (!match(u, /^\[[0-9, ]*\]/)) continue
      is = substr(u, 2, RLENGTH - 2); gsub(/ /, "", is); gsub(/,/, " ", is)
      ar = ""; if (match(u, /"areas":\[[^]]*\]/)) { ar = substr(u, RSTART + 9, RLENGTH - 10); gsub(/"/, "", ar) }
      split("", mine); m = split(is, ns, " "); for (i = 1; i <= m; i++) mine[ns[i]] = 1
      if (match(u, /"pr":[0-9]+/)) { pr = substr(u, RSTART + 5, RLENGTH - 5); if ((pr in op) && !(pr in said)) { said[pr] = 1; print pr "\t" is "\t" ar } }
      for (r = 1; r <= np; r++) {
        split(rows[r], f, "\t"); if (!(f[1] in op) || (f[1] in said)) continue
        c = split(f[3], cl, ","); for (i = 1; i <= c; i++) if (cl[i] in mine) { said[f[1]] = 1; print f[1] "\t" is "\t" ar; break }
      }
    }
  }'
}

# change_files CHANGES
# round_changes' lines, each with the files its pull request changes as a fourth
# column, comma separated. One REST read a change; a read that fails leaves the
# column empty, and the areas still count.
change_files() {
  printf '%s\n' "$1" | while IFS= read -r cf_line; do
    [ -n "$cf_line" ] || continue
    cf_files=$(gh api "repos/{owner}/{repo}/pulls/${cf_line%%	*}/files?per_page=100" --jq '.[].filename' 2>/dev/null | tr -d '\r' | tr '\n' ',')
    printf '%s\t%s\n' "$cf_line" "${cf_files%,}"
  done
}

# change_clash LIST ADDONLY CHANGES UNITS
# LIST is the areas file's text, ADDONLY the paths changes only add to, CHANGES
# change_files' lines, UNITS "NUMS<TAB>AREAS<TAB>FILES" lines (AREAS read from
# FILES when empty). One "NUMS<TAB>PR<TAB>ISSUES<TAB>WHY" line for each unit
# that shares a file (a folder counts for what lies under it) or an area with a
# change; a unit holding one of a change's own issues is that change's unit.
change_clash() {
  [ -n "$3" ] && [ -n "$4" ] || return 0
  { printf '%s\n' "$3" | sed 's/^/C\t/'; printf '%s\n' "$4" | sed 's/^/U\t/'; } | tr -d '\r' \
    | CL_LIST=$1 CL_ADD=$2 awk -F'\t' "$AREA_AWK"'
    function clean(p) { sub(/^\.\//, "", p); sub(/\/$/, "", p); return p }
    function skip(p) { return p == "" || p ~ /^packages\/[^\/]+(\/(src|test|tests))?$/ || (p in add) }
    function sharefile(a, b,   x, y, i, j, nx, ny, p, q) {
      nx = split(a, x, ","); ny = split(b, y, ",")
      for (i = 1; i <= nx; i++) for (j = 1; j <= ny; j++) {
        p = clean(x[i]); q = clean(y[j])
        if (skip(p) || skip(q)) continue
        if (p == q || index(p, q "/") == 1 || index(q, p "/") == 1) return (length(p) >= length(q) ? p : q)
      }
      return ""
    }
    function meet(a, b,   x, y, i, j, nx, ny) {
      nx = split(a, x, /, */); ny = split(b, y, /, */)
      for (i = 1; i <= nx; i++) for (j = 1; j <= ny; j++) if (x[i] != "" && x[i] != "none" && x[i] == y[j]) return x[i]
      return ""
    }
    BEGIN { n = split(ENVIRON["CL_ADD"], a, /[ \t\r\n]+/); for (i = 1; i <= n; i++) if (a[i] != "") add[clean(a[i])] = 1 }
    $1 == "C" && $2 != "" { nc++; pr[nc] = $2; is[nc] = $3; ar[nc] = $4; fl[nc] = $5 }
    $1 == "U" && $2 != "" {
      areas = $3; if (areas == "") areas = unit_areas(ENVIRON["CL_LIST"], broad_free($4))
      m = split($2, ns, " ")
      for (c = 1; c <= nc; c++) {
        own = 0; for (i = 1; i <= m; i++) if (index(" " is[c] " ", " " ns[i] " ")) own = 1
        if (own) continue
        why = ""
        if ((s = sharefile($4, fl[c])) != "") why = "shares " s
        else if ((s = meet(areas, ar[c])) != "") why = "area " s
        if (why != "") { print $2 "\t" pr[c] "\t" is[c] "\t" why; break }
      }
    }'
}

# plan_change_holds LIST ADDONLY CHANGES UNITS
# UNITS are plan_units lines. A "unit" line that clashes with a change becomes a
# "hold" line for each of its issues, naming the change; other lines pass.
plan_change_holds() {
  pc_clash=$(change_clash "$1" "$2" "$3" "$(printf '%s\n' "$4" | awk -F'\t' '$1 == "unit" { print $2 "\t\t" $5 }')")
  if [ -z "$pc_clash" ]; then printf '%s\n' "$4"; return 0; fi
  printf '%s\n' "$4" | PC_CLASH=$pc_clash awk -F'\t' '
    BEGIN { n = split(ENVIRON["PC_CLASH"], a, "\n"); for (i = 1; i <= n; i++) { split(a[i], f, "\t"); pr[f[1]] = f[2]; is[f[1]] = f[3]; why[f[1]] = f[4] } }
    $1 == "unit" && ($2 in pr) {
      m = split($2, ns, " "); q = split($3, ts, " \\| ")
      for (k = 1; k <= m; k++) printf "hold\t%s\t%s\tAfter: a change that has not landed yet [pull request #%s, %s] (after: %s)\n", ns[k], (q == m ? ts[k] : $3), pr[$2], why[$2], is[$2]
      next
    }
    { print }'
}

# unit_files NUMS
# The files the issues' own first lines list ("Touches:"), comma separated.
# Nothing when any of them lists none: the unit's files are then not known.
unit_files() {
  uf_all=""
  for uf_n in $1; do
    uf_f=$(listed_files "$(gh api "repos/{owner}/{repo}/issues/$uf_n" --jq '.body // ""' 2>/dev/null | tr -d '\r')")
    [ -n "$uf_f" ] || return 0
    uf_all="${uf_all:+$uf_all,}$uf_f"
  done
  printf '%s' "$uf_all"
}

# goal_nums LINE: the issue numbers a "dispatch" goal line leads with, spaced.
goal_nums() {
  printf '%s\n' "$1" | awk '{ sub(/\t.*/, ""); out = ""; for (i = 2; i <= NF && $i ~ /^[0-9]+$/; i++) out = out (out == "" ? "" : " ") $i; print out }'
}

# fill_proposed_areas LIST PROPOSED GOALS
# PROPOSED are proposed_units' lines. A unit a dispatch goal names that was
# published with no areas has them worked out from the files its issues list:
# the area names, or "none" when the files are on no area of the list. One
# whose files are not known stays empty.
fill_proposed_areas() {
  [ -n "$1" ] && [ -n "$2" ] || { printf '%s\n' "$2"; return 0; }
  printf '%s\n' "$2" | while IFS= read -r fp_line; do
    fp_is=$(printf '%s' "$fp_line" | cut -f1); fp_ar=$(printf '%s' "$fp_line" | cut -f2)
    if [ -z "$fp_ar" ] && printf '%s\n' "$3" | grep -qE "^dispatch ([0-9]+ )*($(printf '%s' "$fp_is" | tr ',' '|'))([^0-9]|\$)"; then
      fp_files=$(unit_files "$(printf '%s' "$fp_is" | tr ',' ' ')")
      if [ -n "$fp_files" ]; then
        fp_ar=$(unit_areas "$1" "$fp_files"); [ -n "$fp_ar" ] || fp_ar=none
        fp_line=$(printf '%s\t%s\t%s' "$fp_is" "$fp_ar" "$(printf '%s' "$fp_line" | cut -f3)")
      fi
    fi
    printf '%s\n' "$fp_line"
  done
}

# apart_lines COMMENTS: the apart lines of the latest proposed round, as the
# round file writes them, so a pair published as running apart stays apart.
apart_lines() {
  printf '%s\n' "$1" | tr -d '\r' | grep -F 'sipnship-proposal {"status":"proposed"' | tail -n 1 \
    | grep -o '"apart":\[.*' | grep -o '{"issues":\[[0-9, ]*\],"why":"[^"]*"' \
    | sed 's/{"issues":\[\([0-9, ]*\)\],"why":"/apart: \1 | why: /; s/"$//'
}

# approve_fit GOALS LIST ADDONLY PROPOSED CHANGES RUNNING APART
# GOALS without the dispatch goals that clash with an open change, or that
# publishing the round as started would refuse (the same area_problem
# publish-round.sh runs, on the areas the round was published with, against the
# same running units, publish_problem); one "held:" line says why for each. A
# goal that went First is not held for a file it shares with an open change, but
# is held, before anything is claimed, when publishing would refuse it (#5443).
approve_fit() {
  af_list=$2; af_round=""; af_held=""
  while IFS= read -r af_line; do
    af_first=no; case "$af_line" in *"	First: "*) af_first=yes ;; esac
    case "$af_line" in
      "dispatch "*) ;;
      '') continue ;;
      *) printf '%s\n' "$af_line"; continue ;;
    esac
    af_nums=$(goal_nums "$af_line")
    [ -n "$af_nums" ] || { printf '%s\n' "$af_line"; continue; }
    af_entry=$(printf '%s\n' "$4" | awk -F'\t' -v n="${af_nums%% *}" 'index("," $1 ",", "," n ",") { print; exit }')
    af_ar=$(printf '%s' "$af_entry" | cut -f2)
    af_files=""; [ -z "$5" ] && [ -n "$af_ar" ] || af_files=$(unit_files "$af_nums")
    af_who="#$(printf '%s' "$af_nums" | sed 's/ /, #/g')"
    af_c=""; [ "$af_first" = yes ] || af_c=$(change_clash "$af_list" "$3" "$5" "$(printf '%s\t%s\t%s' "$af_nums" "$af_ar" "$af_files")")
    if [ -n "$af_c" ]; then
      af_pr=$(printf '%s' "$af_c" | cut -f2); af_in="open pull request #$af_pr"; [ "$af_pr" != - ] || af_in="work in progress with no pull request yet, #$(printf '%s' "$af_c" | cut -f3 | sed 's/ /, #/g')"
      af_held="${af_held}held: dispatch $af_who waits for a change that has not landed yet ($af_in, $(printf '%s' "$af_c" | cut -f4))
"; continue
    fi
    if [ -n "$af_list" ] && [ -n "$af_entry" ]; then
      if [ -z "$af_ar" ] && [ -z "$af_files" ]; then
        af_held="${af_held}held: dispatch $af_who was published with no areas and its issues list no files, so nothing shows where it fits; name its files on the issue's first line (Touches: PATH PATH)
"; continue
      fi
      [ -n "$af_ar" ] || { af_ar=$(unit_areas "$af_list" "$af_files"); [ -n "$af_ar" ] || af_ar=none; }
      af_unit="unit: $af_nums | areas: $(printf '%s' "$af_ar" | sed 's/,/, /g')"
      [ "$(printf '%s' "$af_entry" | cut -f3)" != yes ] || af_unit="$af_unit | listed: yes"
      af_try=$(round_areas "$af_list" "$af_round$af_unit
$7")
      af_err=$(printf '%s\n' "$af_try" | sed -n 's/^error	//p' | head -n 1)
      [ -n "$af_err" ] || af_err=$(publish_problem "$af_try" "$6")
      if [ -n "$af_err" ]; then
        af_held="${af_held}held: dispatch $af_who would be refused when the round is published: $af_err
"; continue
      fi
      af_round="${af_round}$af_unit
"
    fi
    printf '%s\n' "$af_line"
  done <<EOF_AF
$1
EOF_AF
  printf '%s' "$af_held"
}

# join_published, fit_dispatches and fit_pressed are approval.sh's steps, on its own
# variables: comments, inprog, open_prs, all_nums, pull_lines, ap_round,
# ap_loose and approved, which each rewrites.

# The areas are read from the same place publish-round.sh reads them: the
# project's list (or the guessed one), and the units the round published.
fit_list() {
  ap_list=""; ap_areas=.claude/areas.txt; [ -f "$ap_areas" ] || ap_areas=.scratch/drive/areas-guessed.txt
  [ ! -f "$ap_areas" ] || ap_list=$(areas_read "$ap_areas")
}

# A start the builder pressed does not wait for the round, but one publishing would refuse is held, before anything is
# claimed (#5443). The running units are read as publish-round.sh reads them: from the In progress labels alone.
fit_pressed() {
  printf '%s\n' "$approved" | grep -q '^dispatch ' || return 0
  fit_list
  ap_inprog=$(for ap_l in state:in-progress state:%20in-progress; do gh api "repos/{owner}/{repo}/issues?state=open&labels=$ap_l&per_page=100" --jq '.[].number' 2>/dev/null; done)
  ap_proposed=$(fill_proposed_areas "$ap_list" "$(proposed_units "$comments")" "$approved")
  approved=$(approve_fit "$approved" "$ap_list" "" "$ap_proposed" "" "$(running_units "$comments" "$ap_inprog")" "$(apart_lines "$comments")")
}

join_published() {
  fit_list
  ap_running=$(running_units "$comments" "$inprog" "$open_prs" "$all_nums")
  ap_proposed=$(fill_proposed_areas "$ap_list" "$(proposed_units "$comments")" "$approved")
  approved=$(join_dispatch "$approved" "$ap_round" "$ap_running" "$ap_proposed" "$ap_loose")
}

# drop_claimed GOALS HELD WHOLE (#5522): GOALS without the issues another starter holds a live claim on (HELD, spaced numbers).
# A dispatch goal keeps its free issues as its own goal (a "First:" field stays) and one "held:" line says which was left out; a
# goal with no free issue left, or one whose first free issue is named in WHOLE (its free issues share files with the held
# work), is held whole. Other lines pass. Pure.
drop_claimed() {
  dc_held=" $2 "; dc_whole=" ${3:-} "
  while IFS= read -r dc_line; do
    case "$dc_line" in "dispatch "*) ;; *) [ -z "$dc_line" ] || printf '%s\n' "$dc_line"; continue ;; esac
    dc_free=""; dc_out=""
    for dc_n in $(goal_nums "$dc_line"); do
      case "$dc_held" in *" $dc_n "*) dc_out="${dc_out:+$dc_out, }#$dc_n" ;; *) dc_free="${dc_free:+$dc_free }$dc_n" ;; esac
    done
    if [ -z "$dc_out" ]; then printf '%s\n' "$dc_line"; continue; fi
    dc_all="#$(goal_nums "$dc_line" | sed 's/ /, #/g')"
    if [ -z "$dc_free" ]; then
      printf 'held: dispatch %s is held by another starter that is working on it now\n' "$dc_out"; continue
    fi
    case "$dc_whole" in
      *" ${dc_free%% *} "*) printf 'held: dispatch %s waits: %s is held by another starter, and the rest shares files with that work\n' "$dc_all" "$dc_out" ;;
      *)
        dc_first=$(printf '%s\n' "$dc_line" | tr '\t' '\n' | grep '^First: ' | head -n 1)
        printf 'dispatch %s%s\n' "$dc_free" "${dc_first:+	$dc_first}"
        printf 'held: %s is left out of dispatch %s because another starter is working on it now\n' "$dc_out" "$dc_all" ;;
    esac
  done <<DCEOF
$1
DCEOF
}

# claimed_dispatches: the approval's goals without the issues another starter holds, read through claim.sh's holder form, one
# look at each issue of a dispatch goal. A goal whose free issues list files the held ones list too is held whole (#5522).
claimed_dispatches() {
  cd_held=""; cd_whole=""
  cd_dir=""; ! command -v claim_holders_read >/dev/null 2>&1 || claim_holders_read  # every dispatched issue's holder, read at once (claim-holders-lib.sh, #5840)
  while IFS= read -r cd_line; do
    case "$cd_line" in "dispatch "*) ;; *) continue ;; esac
    cd_h=""; cd_f=""
    for cd_n in $(goal_nums "$cd_line"); do
      if [ -n "$( if [ -f "$cd_dir/$cd_n" ]; then cat "$cd_dir/$cd_n"; else sh "$here/claim.sh" "$cd_n" holder 2>/dev/null | head -n 1; fi )" ]; then cd_h="$cd_h $cd_n"; else cd_f="$cd_f $cd_n"; fi
    done
    [ -n "$cd_h" ] || continue
    cd_held="$cd_held$cd_h"
    [ -n "$cd_f" ] || continue
    cd_hf=$(unit_files "$cd_h"); cd_ff=$(unit_files "$cd_f")
    [ -n "$cd_hf" ] && [ -n "$cd_ff" ] || continue
    if [ -n "$(change_clash "$ap_list" "" "held$(printf '\t')${cd_h# }$(printf '\t\t')$cd_hf" "$(printf '%s\t\t%s' "${cd_f# }" "$cd_ff")")" ]; then cd_f=${cd_f# }; cd_whole="$cd_whole ${cd_f%% *}"; fi
  done <<CDEOF
$approved
CDEOF
  [ -z "$cd_dir" ] || rm -rf "$cd_dir"
  [ -z "$cd_held" ] || approved=$(drop_claimed "$approved" "$cd_held" "$cd_whole")
}

fit_dispatches() {
  printf '%s\n' "$approved" | grep -q '^dispatch ' || return 0
  claimed_dispatches  # an issue another starter holds is left out of its unit alone (#5522)
  printf '%s\n' "$approved" | grep -q '^dispatch ' || return 0
  ap_changes=$(change_files "$(round_changes "$comments" "$open_prs" "$pull_lines")"; unlanded_changes "$comments" "$inprog" "$pull_lines" "$ap_branches")  # work with no pull request yet keeps its files too (#5928)
  ap_add=""; [ ! -f .claude/add-only.txt ] || ap_add=$(sed 's/#.*//' .claude/add-only.txt | tr -d '\r')
  approved=$(approve_fit "$approved" "$ap_list" "$ap_add" "$ap_proposed" "$ap_changes" "$ap_running" "$(apart_lines "$comments")")
}
