#!/bin/sh
# A change the queue dropped as the one that broke a batch needs repair until a new push (#5731). Its own narrower checks
# can stay green, so a look that reads only those lists it as waiting to land for ever. The queue says which it is on
# GitHub (templates/scripts/ci/queue/red.sh): refs/queue/redhold/PR points at the head commit it was proven red at, and
# refs/queue/redfree/PR/HEAD says what failed passed when it was run again. A push moves the head off that commit, which
# clears it with no bookkeeping. Sourced by pr-read-lib.sh, fix-owed.sh and done-lib.sh's caller; REST only.

# The words a fix-pr line carries for one: what the agent's brief and the person both read.
DROPPED_WORDS="the queue dropped it from a batch: the full run went red with it and green without it, so it needs a new push before it can land"

# dropped_heads: "NUMBER<TAB>SHA" for every change the queue holds as proven red, without those freed since. A read that
# fails says nothing is held, as for a project with no queue. The second read is made only when something is held.
dropped_heads() {
  dh_held=$(gh api "repos/{owner}/{repo}/git/matching-refs/queue/redhold/" --jq '.[] | "\(.ref)\t\(.object.sha)"' 2>/dev/null | tr -d '\r' | awk -F'\t' '$1 ~ /^refs\/queue\/redhold\/[0-9]+$/ { sub(/.*\//, "", $1); print $1 "\t" $2 }')
  [ -n "$dh_held" ] || return 0
  dh_free=$(gh api "repos/{owner}/{repo}/git/matching-refs/queue/redfree/" --jq '.[].ref' 2>/dev/null | tr -d '\r' | awk -F'/' '$1 == "refs" && NF == 5 { print $4 "\t" $5 }')
  dropped_without "$dh_held" "$dh_free"
}

# dropped_without HELD FREE: the lines of HELD ("NUMBER<TAB>SHA") that FREE does not name. Pure.
dropped_without() {
  { printf '%s\n' "$2" | sed 's/^/F	/'; printf '%s\n' "$1" | sed 's/^/H	/'; } | tr -d '\r' | awk -F'\t' '
    $1 == "F" && $2 != "" { free[$2 "\t" $3] = 1 }
    $1 == "H" && $2 != "" && !(($2 "\t" $3) in free) { print $2 "\t" $3 }'
}

# dropped_at HEADS NUMBER SHA: "yes" when HEADS (dropped_heads' lines) holds change NUMBER at its head SHA now. Pure.
dropped_at() {
  printf '%s\n' "$1" | awk -F'\t' -v n="$2" -v s="$3" '$1 == n && $2 == s && s != "" { f = 1 } END { print (f ? "yes" : "no") }'
}
