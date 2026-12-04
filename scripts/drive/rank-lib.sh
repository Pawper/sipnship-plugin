#!/bin/sh
# What the plan ranks first: the ready issues that fix a failure on main.
# Pure: every function takes text and prints text; tests/run.sh covers each.

# fixes_main TEXT
# "yes" when an issue's title and the start of its body say it puts right a
# failure on main: the word main, a failing word (fail, red, broken) and a
# test, check or build, with the product's own screens called "main" (the
# Main card, the main tab) set aside first. Such an issue is ranked ahead of
# feature work and bundles, as an issue labeled ci-red is.
fixes_main() {
  printf '%s\n' "$1" | awk "$(fixes_main_awk)"'
    { if (fixes_main_line($0)) hit = 1 }
    END { print (hit ? "yes" : "no") }'
}

# fixes_main_awk: the reading itself, one awk function for one line of text, shared by fixes_main and mainfix_numbers.
fixes_main_awk() {
  printf '%s\n' 'function fixes_main_line(t) {
    t = tolower(t); gsub(/\r/, "", t); gsub(/(^|[^a-z])main (card|tab|band|screen|page|view|row|rows|heading)([^a-z]|$)/, " ", t)
    return (t ~ /(^|[^a-z])main([^a-z]|$)/ && t ~ /(fail|red|broken|broke)/ && t ~ /(test|check|build)/)
  }'
}

# mainfix_numbers FACTS
# FACTS are board-now.sh's lines. The numbers, space separated, of the ready
# issues that fix a failure on main (fixes_main on the title and body start),
# read in one pass for every issue: one process, not five an issue (#3876).
mainfix_numbers() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' "$(fixes_main_awk)"'
    $1 == "issue" && ("," $4 ",") ~ /,(state: ?)?ready,/ { if (fixes_main_line($3 " " $6)) out = out (out == "" ? "" : " ") $2 }
    END { if (out != "") print out }'
}

# lead_main_fixes ROUND
# The goals a fix for a failure on main puts first (apply_units marks them
# "First: A fix for a failure on main") move to the top of the round, so the
# proposal opens with them and the approval never holds them behind the round
# their failure blocks. Every other line keeps its order.
lead_main_fixes() {
  printf '%s\n' "$1" | awk '
    index($0, "First: A fix for a failure on main") { lead[++l] = $0; next }
    { rest[++r] = $0 }
    END { for (i = 1; i <= l; i++) print lead[i]; for (i = 1; i <= r; i++) print rest[i] }'
}

# lead_red_main ROUND
# The goal for a red main (its ci-red issue, "fix-main NUMBER") is the first
# numbered line, ahead of every other goal, since a red main comes before the
# rest (#1879). Information lines keep their order; every other line too.
lead_red_main() {
  printf '%s\n' "$1" | awk '
    /^fix-main [0-9]/ { lead[++l] = $0; next }
    { rest[++r] = $0 }
    END { for (i = 1; i <= l; i++) print lead[i]; for (i = 1; i <= r; i++) print rest[i] }'
}

# hold_drain_for_main ROUND MAINFIX
# While a ready issue fixes a failure on main (MAINFIX, space separated), a
# drain would batch pull requests against the same failure and close on it:
# each "drain N N" goal becomes an unnumbered "landing" line saying the round
# waits on the fix. With no such issue the round passes unchanged.
hold_drain_for_main() {
  [ -n "$2" ] || { printf '%s\n' "$1"; return 0; }
  printf '%s\n' "$1" | awk -v fix="$2" '
    /^drain / {
      prs = $0; sub(/\t.*/, "", prs); sub(/^drain /, "", prs); f = fix; gsub(/ /, " #", f)
      print "landing " prs ": green, but main fails the same test; the round waits on the fix for main (#" f ") before they are batched"
      next
    }
    { print }'
}
