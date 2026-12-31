#!/bin/sh
# A change proven red is held back, with whatever is stacked on it, and a run of red batches stops the queue
# (#4373). Pure rules, sourced by scripts/ci/batch-lib.sh; nothing here calls git or gh. The glue is queue/red.sh.
#
# The hold itself is the queue's "suspects" list (a change waits while its head commit is the one that failed,
# and goes back in with its next push), not the coordinator's queue:paused label, so a hand pause and an
# automatic hold stay apart in the log and on the card.

# red_blames WHY: "yes" when a red batch's reason points at its members: a failing test, or a job that ran and
# failed (batch_failed_why). Nothing failed at all (a job that could not start, a checkout that did not come up,
# a run stopped) is "no": no member is held back for it.
red_blames() {
  if [ -n "$(printf '%s' "$1" | tr -d ' \t\r\n')" ]; then echo yes; else echo no; fi
}

# red_stacked COMMITS SUSPECTS: the changes stacked on a held-back one. COMMITS is one line per open change,
# "number<TAB>sha sha ..." (the commits its branch adds to main); SUSPECTS is "number<TAB>head sha" of each held
# change. A change whose commits include a held change's head carries that change, so it is held with it. Prints
# "number<TAB>number it waits on", one per stacked change; never the held change itself. Pure.
red_stacked() {
  { printf '%s\n' "$2" | tr -d '\r' | awk -F'\t' 'NF >= 2 { print "S\t" $1 "\t" $2 }'
    printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' 'NF >= 2 { print "C\t" $1 "\t" $2 }'; } | awk -F'\t' '
    $1 == "S" { held[$3] = $2; next }
    $1 == "C" && $2 != "" { m = split($3, c, " "); for (j = 1; j <= m; j++) if ((c[j] in held) && held[c[j]] != $2) { print $2 "\t" held[c[j]]; break } }'
}

# red_held_say WHY: the comment on a change proven red, for a builder who is not technical.
red_held_say() {
  printf 'This change was tested on its own and did not pass%s. It is set aside so it does not hold up the others, and it goes again as soon as it is pushed.\n' "${1:+: $1}"
}

# red_stacked_say TITLE: the comment on a change that carries a held-back one.
red_stacked_say() {
  printf 'This change builds on top of another one that was tested on its own and did not pass (%s), so it waits with it. It goes again once that one is pushed.\n' "$1"
}

# red_streak_next COUNT EVENT: the count of red batches in a row after EVENT: red adds one; green (a batch
# landed), push (a held change was pushed again) and release (a person let the queue go) start it over.
red_streak_next() {
  case "$2" in
    red) echo $(( ${1:-0} + 1 )) ;;
    *) echo 0 ;;
  esac
}

# red_fingerprint ROWS: one short code for the open changes' heads, ROWS being "number<TAB>head sha" lines in
# any order; it differs whenever a change is pushed or opened.
red_fingerprint() {
  printf '%s\n' "$1" | tr -d '\r' | sed '/^$/d' | sort | cksum | cut -d' ' -f1
}

# red_streak_gate COUNT MAIN_THEN MAIN_NOW PRINT_THEN PRINT_NOW LIMIT RELEASED: what the drain does about the
# count at the start of a round: "go" (below the limit), "reset" (main moved, so something landed; a change was
# pushed since the last red; or a person released it: the count starts over), or "stop" (LIMIT red batches in a
# row, nothing landed, nothing pushed: no batch is made).
red_streak_gate() {
  [ "${1:-0}" -ge "${6:-3}" ] 2>/dev/null || { echo go; return 0; }
  if [ "${7:-}" = yes ] || [ "$2" != "$3" ] || [ "$4" != "$5" ]; then echo reset; return 0; fi
  echo stop
}

# red_stop_say COUNT: the one plain line when the queue stops making batches.
red_stop_say() {
  printf 'The last %s batches in a row did not pass and nothing has landed since, so no new batch is made until a change is pushed again or a person releases the queue. Changes already proven red are set aside, each with the failing test on its card.\n' "$1"
}

# red_failed_checks LINES SUMMARY: the names of the checks that failed in a run's check lines ("name<TAB>result"),
# the SUMMARY check left out, joined by ", ". A run whose log or jobs cannot be read still says which part failed.
red_failed_checks() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v sum="${2:-CI passed}" 'NF >= 2 && $1 != sum && tolower($2) ~ /failure|timed_out|startup_failure/ { printf "%s%s", (n++ ? ", " : "job "), $1 }'
}

# red_body_rule STEPS: "yes" when every step that failed, STEPS one name a line, is a check that reads the pull
# request's own text (the delete check, the closes check), so the batch's own body failed and neither main nor a member
# is red. "no" when STEPS is empty or any other step failed. Pure (#7073).
red_body_rule() {
  printf '%s\n' "$1" | tr -d '\r' | awk '
    NF { n++; if ($0 ~ /closes no issue|deleted without a stated reason/) b++ }
    END { print (n > 0 && n == b) ? "yes" : "no" }'
}
