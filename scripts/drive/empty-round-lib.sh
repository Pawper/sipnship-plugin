#!/bin/sh
# An agent that built nothing says why as it releases its claim. Two of those reasons are read here (#3791): a fault
# of the start (the agent could not run commands), which is started again at once and is no round of the issue's; and
# a remainder it can name ("too large, remainder is the soil probe page"), which is written as a "Left:" note so the
# next plan carries it as its own piece (left-lib.sh). Pure, text in and text out; sourced by claim.sh.

# empty_round_fault WHY: "yes" when the agent never got to work on the issue at all, else "no".
empty_round_fault() {
  if printf '%s' "$1" | grep -qiE "(could not|cannot|can't|unable to) run (any )?(shell )?commands|no agent could start|cannot write to the worktrees folder"; then echo yes; else echo no; fi
}

# empty_round_left WHY: what WHY names as the piece still to build ("remainder is X", "next piece: X", "Left: X"), or nothing.
empty_round_left() {
  printf '%s' "$1" | tr '\r\n' '  ' | sed -n 's/.*\([Rr]emainder\( is\|:\)\|[Nn]ext piece\( is\|:\)\|Left:\)[ ]*\(.*[^. ]\)[. ]*$/\4/p' | cut -d'|' -f1 | sed 's/[ ]*$//' | cut -c1-200
}

# empty_round_note WHY: the note left on the issue.
empty_round_note() {
  ern_say=$(printf '%s' "$1" | tr '\r\n' '  ' | cut -c1-300)
  ern_left=$(empty_round_left "$1")
  printf 'Nothing was built here: %s\n' "$ern_say"
  [ -z "$ern_left" ] || [ "$(empty_round_fault "$1")" = yes ] || printf 'Left: %s\n' "$ern_left"
}
