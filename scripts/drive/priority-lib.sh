#!/bin/sh
# A project's priorities (the drive's Config, "priorities"): an ordered list of
# areas (names from the project's areas file) or labels whose ready work goes
# first, right after fixes for a failure on main. Each entry is one string,
# "NAME: why", for example "review: it unblocks your reviews"; the words after
# the colon are what a unit that went first says in its line ("First: ...").
# The entries are read by node/settings.mjs.
# Pure: every function takes text and prints text; tests/run.sh covers each.
# Needs area-plan-lib.sh (AREA_AWK).

# priority_issues PRIORITIES GUESSES FACTS AREAS
# GUESSES are the plan's "NUMBER<TAB>TITLE<TAB>FILES" lines for the ready
# issues, FACTS board-now's lines (the labels), AREAS the areas file's text.
# For each ready issue in a priority area or carrying a priority label, one
# "NUMBER<TAB>RANK<TAB>WHY" line, RANK its entry's place in the list (1 is
# first); the earliest entry it matches wins. Nothing with no priorities.
priority_issues() {
  [ -n "$1" ] || return 0
  { printf '%s\n' "$1" | sed 's/^/P\t/'; printf '%s\n' "$3" | sed 's/^/F\t/'; printf '%s\n' "$2" | sed 's/^/G\t/'; } | tr -d '\r' | AREA_LIST=$4 awk -F'\t' "$AREA_AWK"'
    $1 == "P" && $2 != "" { r++; name[r] = tolower($2); why[r] = $3 }
    $1 == "F" && $2 == "issue" && !($3 in lab) { lab[$3] = tolower($5) }
    $1 == "G" && $2 != "" {
      a = "," unit_areas(ENVIRON["AREA_LIST"], $4) ","; l = "," lab[$2] ","
      for (i = 1; i <= r; i++) if (index(a, "," name[i] ",") || index(l, "," name[i] ",")) { printf "%s\t%s\t%s\n", $2, i, why[i]; break }
    }'
}
