#!/bin/sh
# The paths changes only add to (#4922, #7376): the ones the project names in .claude/add-only.txt, and the list files
# its own history shows to be such, so two changes that each add a line to one share nothing. Sourced by plan.sh,
# fit-lib.sh's callers and no-list-lib.sh's; bundle-lib.sh's plan_units reads the result as PLAN_ADD_ONLY.

command -v gitb >/dev/null 2>&1 || . "${here:-$root/scripts/drive}/../../templates/scripts/ci/git-bounded-lib.sh"  # every unattended git is bound in time

# add_only_lists LOG: LOG is `git log --no-merges --numstat --format=`. A list file (.txt, .tsv, .csv, .list) changed by
# at least three commits, of which at most one in ten took a line away, one path a line. Code and pages are never read
# as a list: two changes that only add to a script still meet in it. Pure.
add_only_lists() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' '
    NF == 3 && $3 ~ /\.(txt|tsv|csv|list)$/ && $3 !~ / / { seen[$3]++; if ($2 != "0") cut[$3]++ }
    END { for (f in seen) if (seen[f] >= 3 && cut[f] * 10 <= seen[f]) print f }' | LC_ALL=C sort
}

# add_only_paths: both, space separated, from the project root.
add_only_paths() {
  { [ ! -f .claude/add-only.txt ] || sed 's/#.*//' .claude/add-only.txt; printf '\n'
    add_only_lists "$(gitb log -n 300 --no-merges --numstat --format= main 2>/dev/null || gitb log -n 300 --no-merges --numstat --format= 2>/dev/null)"
  } | tr -d '\r' | tr -s ' \t\n' '   ' | sed 's/^ //; s/ $//'
}

# without_add_only GUESSES PATHS: the plan's "NUMBER<TAB>TITLE<TAB>FILES" lines with the files in PATHS left out, so a
# list every change adds to gives no two issues a shared file, area or test suite. An issue naming nothing else keeps
# its files: it still has to be placed somewhere. Pure.
without_add_only() {
  [ -n "$2" ] || { printf '%s\n' "$1"; return 0; }
  printf '%s\n' "$1" | AO_PATHS=$2 awk -F'\t' -v OFS='\t' '
    BEGIN { n = split(ENVIRON["AO_PATHS"], a, " "); for (i = 1; i <= n; i++) add[a[i]] = 1 }
    NF >= 3 {
      m = split($3, f, ","); out = ""
      for (i = 1; i <= m; i++) { q = f[i]; sub(/^\.\//, "", q); sub(/\/$/, "", q); if (f[i] != "" && !(q in add)) out = out (out == "" ? "" : ",") f[i] }
      if (out != "") $3 = out
    }
    { print }'
}
