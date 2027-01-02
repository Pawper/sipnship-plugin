#!/bin/sh
# Work in progress keeps its files before it has a pull request (specs/010-work, "The drive", #5928). The approval
# already holds a unit that shares a file with an open change (fit-lib.sh); this adds the same line for work that has
# none yet: the files its issues list, and the files its branch already changes. Areas are not taken here:
# join-round-lib.sh already keeps them. Sourced by approval.sh; needs fit-lib.sh, bundle-lib.sh, idle-lib.sh and
# round-state-lib.sh.

# unlanded_units COMMENTS INPROG PULLS
# COMMENTS the drive issue's comments; INPROG the In progress issues, one a line; PULLS the pull lines
# ("NUMBER<TAB>held<TAB>CLOSES..."). One "ISSUES<TAB>KIND" line (ISSUES spaced) for each unit at work that no open pull
# request closes: a unit of the latest started round (KIND round; one naming its pull request is left to that change),
# and each other In progress issue on its own (KIND loose).
unlanded_units() {
  UU_UNITS=$(started_units "$1") UU_IN=$2 UU_PULLS=$3 awk 'BEGIN {
    n = split(ENVIRON["UU_IN"], a, /[ \t\r\n]+/); for (i = 1; i <= n; i++) if (a[i] != "") live[a[i]] = ++order
    for (i = 1; i <= n; i++) if (a[i] != "") list[++nl] = a[i]
    n = split(ENVIRON["UU_PULLS"], a, "\n"); for (i = 1; i <= n; i++) { split(a[i], f, "\t"); k = split(f[3], c, ","); for (j = 1; j <= k; j++) if (c[j] != "") closed[c[j]] = 1 }
    n = split(ENVIRON["UU_UNITS"], a, "\n")
    for (i = 1; i <= n; i++) {
      split(a[i], f, "\t"); k = split(f[2], c, " "); out = ""; skip = (f[1] != "")
      for (j = 1; j <= k; j++) { taken[c[j]] = 1; if (c[j] in closed) skip = 1; if (c[j] in live) out = out (out == "" ? "" : " ") c[j] }
      if (!skip && out != "") print out "\tround"
    }
    for (i = 1; i <= nl; i++) if (!(list[i] in taken) && !(list[i] in closed)) { taken[list[i]] = 1; print list[i] "\tloose" }
  }'
}

# issue_branches NUMS BRANCHES: the branches (BRANCHES, one ref a line) named for an issue of NUMS: issue-N or issue-N-*.
issue_branches() {
  printf '%s\n' "$2" | tr -d '\r' | awk -v nums=" $1 " '
    { b = $0; sub(/^refs\/heads\//, "", b); sub(/^origin\//, "", b)
      if (b !~ /^issue-[0-9]+(-|$)/) next
      n = b; sub(/^issue-/, "", n); sub(/-.*/, "", n)
      if (index(nums, " " n " ")) print b }'
}

# wide_running LIST COMMENTS (#6784): a unit published in more than PLAN_BROAD_AREAS (6) areas owes that to a whole
# package or folder on an issue's first line. Once it has an open pull request, the pull request's own files say what it
# changes: one "ISSUES<TAB>AREAS" line (commas) for each such unit of the latest started round, the areas of those
# files. One whose files are not all read prints nothing and keeps what was published. One with no open change yet that
# names a whole folder prints the areas of the files it names, and "folder" (#6967).
# Nothing is read when no unit is that wide. Needs areas-lib.sh, area-plan-lib.sh and open-change-lib.sh.
wide_running() {
  [ -n "$1" ] || return 0
  wr_units=$(printf '%s\n' "$2" | tr -d '\r' | grep -F 'sipnship-proposal {"status":"started"' | tail -n 1 \
    | sed 's/.*sipnship-proposal {"status":"started",//; s/"held":.*//' \
    | awk -v max="${PLAN_BROAD_AREAS:-6}" '{ n = split($0, p, /\{"issues":/); for (i = 2; i <= n; i++) { u = p[i]; if (!match(u, /^\[[0-9, ]*\]/)) continue
        is = substr(u, 2, RLENGTH - 2); gsub(/ /, "", is)
        if (match(u, /"areas":\[[^]]*\]/) && split(substr(u, RSTART + 9, RLENGTH - 10), x, ",") > max + 0) print is } }')
  [ -n "$wr_units" ] || return 0
  wr_open=$(open_changes)
  printf '%s\n' "$wr_units" | while IFS= read -r wr_is; do
    wr_prs=$(printf '%s\n' "$wr_open" | awk -F'\t' -v is="$wr_is" 'BEGIN { n = split(is, a, ",") }
      { for (i = 1; i <= n; i++) if (index("," $3 "," $7 ",", "," a[i] ",") || $4 ~ ("^issue-" a[i] "(-|$)")) { print $1; next } }')
    if [ -z "$wr_prs" ]; then  # being built: a whole folder on a first line holds nothing, the files it names do (#6967)
      command -v unit_files >/dev/null 2>&1 || continue
      wr_all=$(unit_files "$(printf '%s' "$wr_is" | tr ',' ' ')"); [ -n "$wr_all" ] || continue
      wr_named=$(NF_FILES=$wr_all awk "$AREA_AWK"'BEGIN { print named_only(ENVIRON["NF_FILES"]) }')
      [ "$wr_named" = "$wr_all" ] || printf '%s\t%s\tfolder\n' "$wr_is" "$(unit_areas "$1" "$wr_named")"
      continue
    fi
    wr_files=""
    for wr_pr in $wr_prs; do
      wr_one=$(change_file_line "$wr_pr" | cut -f2)
      # An unread list, or one cut at its first hundred, would free what the change still holds.
      if [ -z "$wr_one" ] || [ "$(printf '%s\n' "$wr_one" | awk -F, '{ print NF }')" -ge 100 ]; then wr_files=""; break; fi
      wr_files="${wr_files:+$wr_files,}$wr_one"
    done
    [ -z "$wr_files" ] || printf '%s\t%s\n' "$wr_is" "$(unit_areas "$1" "$wr_files")"
  done
}

# narrow_running LIST COMMENTS: RUNNING_NARROWED set to wide_running's lines and exported, unless the caller's look
# already set it, so every reading of the running units in one look, and the scripts it starts, agree (#6784).
narrow_running() {
  [ -z "${RUNNING_NARROWED+x}" ] || return 0
  command -v unit_areas >/dev/null 2>&1 || . "$here/area-plan-lib.sh"
  command -v open_changes >/dev/null 2>&1 || . "$here/open-change-lib.sh"  # wide_running reads the open changes (#6844)
  RUNNING_NARROWED=$(wide_running "$1" "$2"); export RUNNING_NARROWED
}

# change_files CHANGES
# round_changes' lines, each with the files its pull request changes as a fourth
# column, comma separated. One REST read a change, all at once (one after another
# they held the approval 11 s for three, #6049), printed in the lines' order; a
# read that fails leaves the column empty, and the areas still count. With no
# folder to gather them in, they are read in turn. Read however late the plan is:
# the approval reads them, so a plan that did not would propose what it refuses (#7164).
change_files() (  # a subshell of its own, so its wait is for its own reads alone
  ir_late_at=; ir_must=yes
  cf_dir=$(mktemp -d "${TMPDIR:-/tmp}/sipnship.XXXXXX" 2>/dev/null) || cf_dir=""
  cf_i=0
  while IFS= read -r cf_line; do
    [ -n "$cf_line" ] || continue
    cf_i=$((cf_i + 1))
    if [ -n "$cf_dir" ]; then change_file_line "$cf_line" > "$cf_dir/$cf_i" & else change_file_line "$cf_line"; fi
  done <<EOF_CHANGES
$1
EOF_CHANGES
  [ -n "$cf_dir" ] || return 0
  wait
  cf_n=0; while [ "$cf_n" -lt "$cf_i" ]; do cf_n=$((cf_n + 1)); cat "$cf_dir/$cf_n"; done
  rm -rf "$cf_dir"
)

change_file_line() {
  cf_files=$(gh api "repos/{owner}/{repo}/pulls/${1%%	*}/files?per_page=100" --jq '.[].filename' 2>/dev/null | tr -d '\r' | tr '\n' ',')
  printf '%s\t%s\n' "$1" "${cf_files%,}"
}

# unlanded_changes COMMENTS INPROG PULLS BRANCHES
# change_clash's CHANGES lines for that work: "-<TAB>ISSUES<TAB>none<TAB>FILES". A loose issue counts only with
# evidence, a branch or a live claim, so a label left behind holds nothing. A unit with no file known prints nothing.
unlanded_changes() {
  # Each unit's reads run at once with the others' (#6049), and the lines are printed in the units' order.
  uc_dir=$(mktemp -d "${TMPDIR:-/tmp}/sipnship.XXXXXX" 2>/dev/null) || uc_dir=""
  unlanded_units "$1" "$2" "$3" | {
    uc_i=0
    while IFS="$(printf '\t')" read -r uc_nums uc_kind; do
      uc_i=$((uc_i + 1))
      if [ -n "$uc_dir" ]; then unlanded_line "$uc_nums" "$uc_kind" "$4" > "$uc_dir/$uc_i" & else unlanded_line "$uc_nums" "$uc_kind" "$4"; fi
    done
    wait
    [ -z "$uc_dir" ] || { uc_n=0; while [ "$uc_n" -lt "$uc_i" ]; do uc_n=$((uc_n + 1)); cat "$uc_dir/$uc_n"; done; }
  }
  [ -z "$uc_dir" ] || rm -rf "$uc_dir"
}

# unlanded_line NUMS KIND BRANCHES: one unit's line of unlanded_changes, or nothing.
unlanded_line() {
  uc_nums=$1
  uc_branches=$(issue_branches "$uc_nums" "$3")
  if [ "$2" = loose ] && [ -z "$uc_branches" ]; then [ -n "$(idle_claimed "$uc_nums")" ] || return 0; fi
  uc_files=$(
    for uc_n in $uc_nums; do listed_files "$(gh api "repos/{owner}/{repo}/issues/$uc_n" --jq '.body // ""' 2>/dev/null | tr -d '\r')"; echo; done
    for uc_b in $uc_branches; do gh api "repos/{owner}/{repo}/compare/main...$uc_b" --jq '.files[].filename' 2>/dev/null | tr -d '\r'; done
  )
  uc_files=$(printf '%s\n' "$uc_files" | tr ',' '\n' | sed '/^$/d' | awk "$AREA_AWK"'!whole_folder($0) && !seen[$0]++' | tr '\n' ',')  # a whole folder named holds nothing (#6967)
  [ -z "${uc_files%,}" ] || printf -- '-\t%s\tnone\t%s\n' "$uc_nums" "${uc_files%,}"
}
