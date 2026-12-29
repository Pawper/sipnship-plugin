#!/bin/sh
# A change is read by another agent before it lands (specs/009-queue-requests, "A change is read by another agent before
# it lands", #5078). The drive's part: which readers a change gets, the one line a reading leaves on the change, and which
# findings stand. Sourced by the drive; functions only, no model, and only reading_comments calls gh.

# reading_rule_on
# Whether the rule "Another agent reads a change before it lands" is on here: off only when .claude/rules-off.txt names it.
reading_rule_on() {
  ! grep -Eq '^change-read([[:space:]]|$)' "${RULES_OFF_FILE:-.claude/rules-off.txt}" 2>/dev/null
}

# reading_wanted WHO PATHS
# Whether the change is one the builder chose to have read on Rules: WHO is agent or person, PATHS its changed files, one
# a line. Run from the project's root; the project's own rules-lib decides, and one that has no choice yet reads the
# changes agents build.
reading_wanted() (
  . "${QUEUE_RULES_LIB:-scripts/ci/rules-lib.sh}" || exit 1
  if command -v reading_asked >/dev/null 2>&1; then reading_asked "$1" "$2"; else [ "$1" != person ]; fi
)

# reading_readers FILES
# FILES: one line per changed file, "ADDED DELETED PATH" separated by tabs. Prints how the change is read:
#   one   - no code (only prose, a mock or a note): one reader asking both questions
#   first - a few lines to a file nothing else shares: the first reader only
#   both  - everything else: both readers
reading_readers() {
  printf '%s\n' "$1" | awk -F'\t' '
    NF < 3 { next }
    { n++; lines += $1 + $2 }
    $3 !~ /\.(md|txt|html|css|svg|png|json)$/ || $3 ~ /(^|\/)(package|tsconfig)[^\/]*\.json$/ { code = 1 }
    $3 ~ /^(packages\/core|plugin\/scripts|plugin\/hooks|plugin\/templates|scripts\/ci|\.github|design\/tokens)/ { shared = 1 }
    END {
      if (n == 0) { print "both"; exit }
      if (!code) print "one"
      else if (n == 1 && lines <= 20 && !shared) print "first"
      else print "both"
    }'
}

# reading_line HEAD STATE FINDINGS
# The one line a reading leaves as a comment on the change; STATE is reading, sound or sent-back, FINDINGS the standing count.
reading_line() {
  printf '<!-- sipnship-reading head=%s state=%s findings=%s -->\n' "$1" "$2" "$3"
}

# reading_comments PR
# The change's reading marks from those who may write to the repository, for reading_state; a mark from anyone else is
# not a reading. Run from the project's root; the project's own reader (reading_marks, rules-lib.sh) decides.
reading_comments() ( . "${QUEUE_RULES_LIB:-scripts/ci/rules-lib.sh}" && reading_marks "$1" )

# reading_state COMMENTS HEAD
# COMMENTS: what reading_comments printed. Prints the state of the latest reading of HEAD, or none.
# A reading of an earlier head says nothing about this one.
reading_state() {
  printf '%s\n' "$1" | awk -v head="$2" '
    /<!-- sipnship-reading / && index($0, "head=" head " ") {
      s = $0; sub(/.*state=/, "", s); sub(/ .*/, "", s); last = s
    }
    END { print (last == "" ? "none" : last) }'
}

# reading_holds STATE
# Whether the change is kept out of a batch: a standing finding, or a reading not finished. Exit 0 when held.
reading_holds() {
  case "$1" in reading | sent-back) return 0 ;; *) return 1 ;; esac
}

# reading_may_start BUILDER READER READINGS
# A reader is never the agent that built the change, and at most two readings are made of one change; a third goes to the
# builder as an ask. Prints ok, same-agent or ask.
reading_may_start() {
  if [ -n "$1" ] && [ "$1" = "$2" ]; then echo same-agent
  elif [ "${3:-0}" -ge 2 ]; then echo ask
  else echo ok
  fi
}

# reading_standing VERDICTS
# VERDICTS: one line per finding, "VERDICT<TAB>SENTENCE", VERDICT being refuted or stands. A finding the refuter showed
# wrong is dropped and never shown; prints the sentences of those it could not refute, one a line.
reading_standing() {
  printf '%s\n' "$1" | awk -F'\t' '$1 == "stands" && NF >= 2 { print $2 }'
}
