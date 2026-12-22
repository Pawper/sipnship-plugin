#!/bin/sh
# An issue the builder asked for by name keeps its place until it is done
# (#1930). "Start this next" is a request on the drive issue, "Queue request:
# start-next #N by LOGIN". The drive answers it once, when the issue starts,
# and that answer spends the request; but an issue that lands a part and goes
# back to Ready with work left is still the one the builder asked for. So the
# plan reads the requests themselves, answered or not: every open Ready issue
# one names leads the next round, bundled by the files it shares like any other issue,
# and says what is left. Pure; sourced by plan.sh and the plugin's tests.

# asked_issues COMMENTS
# COMMENTS are the drive issue's comments, one "at<TAB>login<TAB>body" a line,
# oldest first. The issue numbers any start-next request names, space
# separated, each once. A request is the exact form, left by the App or by the
# person it names, as work_requests reads it. Nothing when none was made.
asked_issues() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' '
    $3 !~ /^Queue request: start-next #[0-9]+ by [A-Za-z0-9][A-Za-z0-9-]*(: .*)?$/ { next }
    {
      split($3, w, " "); n = w[4]; who = w[6]; sub(/^#/, "", n); sub(/:$/, "", who)
      if ($2 != who && $2 !~ /\[bot\]$/) next
      if (!(n in seen)) { seen[n] = 1; out = out (out == "" ? "" : " ") n }
    }
    END { if (out != "") print out }'
}

# ASKED_AWK: asked_line as an awk function, used below and by the plan (plan-ready-lib.sh, #3955). No apostrophe may appear in it.
ASKED_AWK='
  function asked_line(say,   f) {
    if (say ~ /^left\t/) { split(say, f, "\t"); return "A part of this landed. Left: " f[2] ". It is still first in the next round, so you do not need to ask again." }
    if (say == "partly") return "A part of this landed. What is left is being confirmed. It is still first in the next round, so you do not need to ask again."
    return "You asked for this one, so it is first in the next round."
  }
'

# asked_line SAY
# The plain line a kept request carries, from left_comments_say's output for
# the issue: that a part landed, what is left, and that it is still first.
# An issue nothing landed on says only that it is first.
asked_line() {
  AL_SAY=$1 awk "$ASKED_AWK"'BEGIN { print asked_line(ENVIRON["AL_SAY"]) }'
}

# asked_ready ASKED READY
# ASKED is asked_issues' output, READY the numbers of the Ready issues the
# plan is placing (space separated): the asked ones among them, in READY's order.
asked_ready() {
  printf '%s\n' "$2" | tr ' ' '\n' | awk -v a=" $1 " 'NF && index(a, " " $1 " ") { out = out (out == "" ? "" : " ") $1 } END { if (out != "") print out }'
}

# asked_now COMMENTS
# The issues a "Start now" on one issue still waits on: each "Queue request:
# start-now #N by LOGIN" (N above 0) with no "Queue answer: start-now #N: ..."
# after it, space separated. The plan leads its proposal with them, so the
# published round is reshaped before anything starts (#2101).
asked_now() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' '
    $3 ~ /^Queue answer: start-now #[0-9]+: / { n = $3; sub(/^Queue answer: start-now #/, "", n); sub(/:.*/, "", n); delete owed[n]; next }
    $3 ~ /^Queue request: start-now #[1-9][0-9]* by [A-Za-z0-9][A-Za-z0-9-]*(: .*)?$/ {
      split($3, w, " "); n = w[4]; who = w[6]; sub(/^#/, "", n); sub(/:$/, "", who)
      if ($2 != who && $2 !~ /\[bot\]$/) next
      if (!(n in owed)) order[++c] = n; owed[n] = 1
    }
    END { for (i = 1; i <= c; i++) if (order[i] in owed) { out = out (out == "" ? "" : " ") order[i]; delete owed[order[i]] } if (out != "") print out }'
}

# asked_kept COMMENTS FILE
# asked_issues and asked_cancelled over what this look read, joined with what earlier looks read (#5366). A look reads
# only the newest comments of the drive issue, and a full drive issue is replaced by an empty one, so a request left
# there alone is forgotten hours later although it was answered "stays first in line". FILE keeps the numbers, in the
# order asked, until the builder cancels one (a cancelled answer this look read); an issue that closed stays listed and
# is never placed, since only Ready issues are. At most the last fifty. Prints them space separated, and writes FILE.
asked_kept() {
  ak_old=""; [ ! -f "$2" ] || ak_old=$(tr -d '\r' < "$2" | tr '\n' ' ')
  ak_all=$(printf '%s %s\n' "$ak_old" "$(asked_issues "$1")" | awk '{ for (i = 1; i <= NF; i++) if ($i ~ /^[0-9]+$/ && !($i in s)) { s[$i] = 1; a[++n] = $i } } END { for (i = (n > 50 ? n - 49 : 1); i <= n; i++) out = out (out == "" ? "" : " ") a[i]; print out }')
  ak_all=$(asked_cancelled "$1" "$ak_all")
  mkdir -p "$(dirname "$2")" 2>/dev/null
  printf '%s\n' "$ak_all" | tr ' ' '\n' | sed '/^$/d' > "$2" 2>/dev/null || true
  [ -z "$ak_all" ] || printf '%s\n' "$ak_all"
}

# asked_cancelled COMMENTS ASKED
# ASKED without the issues whose request the builder cancelled: a "Queue
# answer: start-next #N: cancelled" (the service leaves it when Cancel is
# pressed on the card) after the last request for N ends that request (#2101).
asked_cancelled() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v asked="$2" '
    $3 ~ /^Queue request: start-next #[0-9]+ by / { n = $3; sub(/^Queue request: start-next #/, "", n); sub(/ .*/, "", n); gone[n] = 0; next }
    $3 ~ /^Queue answer: start-next #[0-9]+: cancelled$/ { n = $3; sub(/^Queue answer: start-next #/, "", n); sub(/:.*/, "", n); gone[n] = 1 }
    END { k = split(asked, a, " "); for (i = 1; i <= k; i++) if (!gone[a[i]]) out = out (out == "" ? "" : " ") a[i]; if (out != "") print out }'
}

# freed_note COMMENTS N TITLE AFTER AUTO
# With Auto Drive off, a landing that frees work the builder asked for says so once (#5121): which piece can start now,
# and that one press starts it. COMMENTS are the drive issue's comments, "at<TAB>login<TAB>body" a line; N the issue,
# TITLE its title, AFTER the title of the change that landed, AUTO the word on or off. Prints the note, or nothing when
# Auto Drive is on (it starts the piece itself) or the note for N was already posted. The last line is the marker that
# makes it once; the plain words above it carry no number.
freed_note() {
  [ "${5:-off}" = off ] || return 0
  printf '%s\n' "$1" | tr -d '\r' | grep -qF "freed-note: $2 -->" && return 0
  printf '"%s" can start now, since "%s" has landed. Auto Drive is off, so nothing starts by itself: one press on Start now starts it.\n<!-- freed-note: %s -->\n' "$3" "$4" "$2"
}

# not_started_why N REASONS
# The reason a "not started" answer gives for issue N, from the plan's hold lines (hold_reasons' output, "hold<TAB>N<TAB>TITLE<TAB>WHY"):
# the title of the change the plan really holds N behind, never another (#5121). Prints "it waits for "TITLE"", or nothing
# when the plan holds N for no change that must land.
not_started_why() {
  printf '%s\n' "$2" | tr -d '\r' | awk -F'\t' -v n="$1" '
    $1 == "hold" && $2 == n && match($4, /^Waits for "/) { w = substr($4, RSTART + RLENGTH); sub(/" to land.*$/, "", w); print "it waits for \"" w "\""; exit }'
}
