#!/bin/sh
# For the nightly audit: a change green on every check and not held that has sat open for more
# than GREEN_STUCK_MINUTES (default 20) is one line, "#PR: green for N minutes and not landed."
# The queue lands a green, unheld change within minutes, so one sitting longer means a drain did
# not land it and nothing retried (#2398). REST only (the pulls list and each head's check runs);
# prints nothing when all is well or GitHub cannot be asked. Needs gh signed in.
# GREEN_SAY_LEFT=yes also prints "left #PR why" for each open change it does not count, for the
# scheduled pass's own line (queue/due.sh).
here=$(dirname "$0")
. "$here/lib.sh"
. "$here/waiting-hold-lib.sh"

limit=${GREEN_STUCK_MINUTES:-20}
now=${GREEN_STUCK_NOW:-$(date -u +%s)}

# The Queue wake workflow's own job is a check run on the very head it looks at, in progress while it looks
# (#4455): it counts neither for nor against green, in the wake and the nightly line alike. GREEN_IGNORE_CHECKS is a space-separated list of job names.
ignore=${GREEN_IGNORE_CHECKS:-notice}

# green_since CHECKS: CHECKS is one "STATUS<TAB>CONCLUSION<TAB>COMPLETED_AT[<TAB>NAME]" line a check run. Prints the epoch the
# last one finished when every run completed and none failed, nothing otherwise (no run at all is not green).
# A cancelled run beside a passed summary check is one a newer run left behind: the queue lands past it
# (rest_rollup_named), so it never counts against green here either.
green_since() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v ign="$ignore" -v sum="${QUEUE_SUMMARY_CHECK:-CI passed}" '
    NF >= 3 {
      if ($4 != "" && index(" " ign " ", " " $4 " ")) next
      n++
      if ($1 == "completed" && $2 == "cancelled" && $4 != sum) { canc = 1; next }
      if ($1 != "completed" || ($2 != "success" && $2 != "skipped" && $2 != "neutral")) bad = 1
      if ($4 == sum && $2 == "success") sumok = 1
      if ($3 > last) last = $3
    }
    END { if (n > 0 && !bad && (!canc || sumok)) print last }' | while read -r gs_t; do date -u -d "$gs_t" +%s 2>/dev/null; done
}

# A paused change waits for a person, so it is never counted as waiting (#4455).
paused=$(gh api "repos/{owner}/{repo}/issues?state=open&labels=queue:paused&per_page=100" --jq '.[] | select(.pull_request) | .number' 2>/dev/null | tr -d '\r')
all_pairs=$(open_pr_pairs)
say_left() { [ "${GREEN_SAY_LEFT:-}" != yes ] || printf 'left #%s %s\n' "$1" "$2"; }
if [ "${GREEN_SAY_LEFT:-}" = yes ]; then
  printf '%s\n' "$all_pairs" | awk -F'\t' -v paused="$paused" 'BEGIN { n = split(paused, p, "\n"); for (i = 1; i <= n; i++) if (p[i] != "") skip[p[i]] = 1 } $1 != "" && ($1 in skip) { print "left #" $1 " is paused"; next } $2 == "held" { print "left #" $1 " is held" }'
fi
pairs=$(printf '%s\n' "$all_pairs" | awk -F'\t' -v paused="$paused" 'BEGIN { n = split(paused, p, "\n"); for (i = 1; i <= n; i++) if (p[i] != "") skip[p[i]] = 1 } $2 == "free" && !($1 in skip) { print $1 }')
[ -n "$pairs" ] || exit 0
for gs_pr in $pairs; do
  gs_sha=$(gh api "repos/{owner}/{repo}/pulls/$gs_pr" --jq '.head.sha' 2>/dev/null | tr -d '\r')
  [ -n "$gs_sha" ] || { say_left "$gs_pr" "could not be read"; continue; }
  gs_runs=$(gh api "repos/{owner}/{repo}/commits/$gs_sha/check-runs?per_page=100" --jq '.check_runs[] | [.status, (.conclusion // ""), (.completed_at // ""), .name] | @tsv' 2>/dev/null)
  gs_at=$(green_since "$gs_runs")
  [ -n "$gs_at" ] || { say_left "$gs_pr" "has a check that has not passed"; continue; }
  gs_min=$(( (now - gs_at) / 60 ))
  [ "$gs_min" -gt "$limit" ] || { say_left "$gs_pr" "turned green only minutes ago"; continue; }
  printf '#%s: green for %s minutes and not landed.\n' "$gs_pr" "$gs_min"
done
exit 0
