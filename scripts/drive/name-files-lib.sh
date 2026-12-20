#!/bin/sh
# A ready change held because its files are not known is not left waiting for
# somebody to notice: the plan proposes one cheap agent to name them (#3759),
# remembers it did, and says in plain words that an agent is on it.
# Pure: takes text, prints text. tests/run.sh covers it.

# name_files_goals ROUND LIMIT BUSY FACTS FILE
# ROUND is the plan's own lines at the point plan.sh calls this: after
# apply_units and dispatch_area_holds, so a held issue reads
# "hold N<TAB>TITLE<TAB>Its files are not known..." (or "...Its area is not
# known...") with a space after "hold". Every line stays. The first such hold
# whose issue has no agent on it is followed by one goal line,
# "name-files N<TAB>TITLE<TAB>WHY", and no other, so a round starts at most one
# of these agents; none when the round's own dispatch lines plus BUSY (the
# agents already working) have used LIMIT, the builder's limit on agents.
#
# FILE holds what the drive recorded (name-files.sh and goal-seen.sh write it),
# one "KIND<TAB>N<TAB>UPDATED_AT" per line, the last line for an issue winning.
# FACTS are the board's lines ("issue<TAB>N<TAB>TITLE<TAB>LABELS<TAB>UPDATED").
# An issue whose record carries the issue's own updated time has been looked at
# and has not changed since, so no goal follows it again and its hold is put in
# plain words for the person: KIND name-files is an agent working on it, KIND
# name-files-stuck is one that could not tell. A change to the issue, which
# moves its updated time, makes it a candidate again.
name_files_goals() {
  { [ ! -f "${5:-}" ] || tr -d '\r' < "$5" | sed 's/^/S\t/'; printf '%s\n' "$4" | tr -d '\r' | sed 's/^/F\t/'; printf '%s\n' "$1" | sed 's/^/R\t/'; } | awk -F'\t' -v limit="${2:-0}" -v busy="${3:-0}" -v now="${6:-$(date +%s)}" '
    $1 == "S" && ($2 == "name-files" || $2 == "name-files-stuck" || $2 == "name-files-wide") { kind[$3] = $2; seen[$3] = $4; at[$3] = $5 }
    $1 == "F" && $2 == "issue" { upd[$3] = $6 }
    $1 == "R" && length($0) > 2 { n++; r[n] = substr($0, 3); if (r[n] ~ /^dispatch /) d++ }
    END {
      room = limit + 0 - busy - d
      for (i = 1; i <= n; i++) {
        split(r[i], f, "\t")
        if (f[1] ~ /^hold [0-9]+$/ && f[3] ~ /^Its (files are|area is) not known/) {
          num = substr(f[1], 6)
          # An agent recorded as at work for more than an hour is gone (it died or was never started): the record lapses.
          if ((num in seen) && kind[num] == "name-files" && at[num] != "" && now - at[num] > 3600) delete seen[num]
          if ((num in seen) && seen[num] == upd[num]) {
            if (kind[num] == "name-files-stuck") why = "An agent read this and could not tell which parts of the app it touches; it is placed once its text says so, and looked at again when it changes"
            else if (kind[num] == "name-files-wide") why = "An agent named files for this, but they are still too wide to place it; it is placed once its text names narrower files, and looked at again when it changes"
            else why = "An agent is working out which parts of the app this touches, so it can be placed; there is nothing for you to do"
            out[++o] = f[1] "\t" f[2] "\t" why
            continue
          }
          if (room > 0 && !goal) { goal = "name-files " num "\t" f[2] "\tAn agent works out which parts of the app it touches" }
        }
        out[++o] = r[i]
      }
      # A round whose only proposal is this agent ends by saying a proposal is ready, as for every other goal added late.
      for (i = 1; i <= o; i++) {
        if (goal != "" && out[i] ~ /^stop: (nothing to propose|everything left waits|work is in flight)/) out[i] = "stop: proposal ready for approval"
        print out[i]
      }
      if (goal != "") print goal
    }'
}

# touches_first_line BODY PATHS
# BODY with "Touches: PATHS" as its first line, the line plan.sh and the
# service read (listed_files). A first line that already begins "Touches:" is
# replaced, so a line naming only folders too wide to place is mended; any
# other first line stays as the second.
touches_first_line() {
  printf 'Touches: %s\n' "$2"
  printf '%s\n' "$1" | tr -d '\r' | awk 'NR == 1 { s = $0; sub(/^[ \t]+/, "", s); if (s ~ /^Touches:/) next } { print }'
}

# name_files_busy SNAPSHOT SKIP [FILE NOW]
# How many agents are at work that a file-naming agent must fit beside, within the builder's limit: the snapshot's In
# progress issues except SKIP's numbers (space separated; the ones the plan reads as held for the owner's read or with
# nobody on them), and, with FILE (the drive's record) and NOW, the file-naming agents still at work: an issue whose
# last record is "name-files", recorded under an hour ago, and still Ready (an issue being named is not In progress).
name_files_busy() {
  { [ ! -f "${3:-}" ] || tr -d '\r' < "$3" | sed 's/^/S\t/'; printf '%s\n' "$1" | tr -d '\r'; } | awk -F'\t' -v skip=" $(printf '%s' "$2" | tr '\n' ' ') " -v now="${4:-$(date +%s)}" '
    $1 == "S" && ($2 == "name-files" || $2 == "name-files-stuck" || $2 == "name-files-wide") { kind[$3] = $2; at[$3] = $5 }
    $1 == "issue" { if ($4 == "in-progress" && index(skip, " " $2 " ") == 0) n++; state[$2] = $4 }
    END { for (k in kind) if (kind[k] == "name-files" && at[k] != "" && now - at[k] <= 3600 && state[k] == "ready") n++; print n + 0 }'
}
