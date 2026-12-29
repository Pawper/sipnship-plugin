#!/bin/sh
# What a look proposes for landing when it ran short of time (#4225). Sourced by plan.sh; functions only.

# landing_unread ROUND
# For a look that ran short of time before it read the open batch or when each green change turned green: the merge and
# merge-batch goals are dropped, because a change already in the running batch would be landed by hand a second time, and one
# "landing" line says why. The next look proposes the landing. A round with no such goal comes back as it was (#4225).
landing_unread() {
  printf '%s\n' "$1" | awk '
    /^merge(-batch)? / { for (i = 2; i <= NF; i++) prs = prs (prs == "" ? "" : " ") $i; next }
    function say() { if (prs != "") { print "landing " prs ": green, but this look ran short of time before it read the queue'"'"'s open batch, so no landing is proposed now; the next look proposes it if it is not already landing"; prs = "" } }
    /^stop:/ { say() }
    { print }
    END { say() }'
}

# merge_main_unread ROUND
# For a look that ran short of time before it read the open batch: a merge-main goal becomes a waiting line, because the
# batch may already carry the change and the agent's claim would turn it away, a start spent for nothing (#6834).
# A round with no merge-main goal comes back as it was.
merge_main_unread() {
  printf '%s\n' "$1" | awk -F'\t' '/^merge-main / { split($1, a, " "); print "busy " a[2] "\t" $2 "\tthis look ran short of time before it read the queue'"'"'s open batch, which may already carry it, so bringing main into it waits for the next look"; next } { print }'
}
