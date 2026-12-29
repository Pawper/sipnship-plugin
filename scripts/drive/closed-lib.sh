#!/bin/sh
# A closed issue is never a running unit and never something another issue waits on (#2198). Closing does not always take
# its State label off, and a board read can still list an issue a minute after it closed, so the drive asks whether an
# issue is open before it reads its label. Sourced by plan.sh, approval.sh and closed-labels.sh.
# ISSUE_STATE_CMD (tests) names a command that prints an issue's state for the number it is given.

# issue_state_of N: open, closed, or nothing when GitHub cannot say (one REST call).
issue_state_of() {
  if [ -n "${ISSUE_STATE_CMD:-}" ]; then $ISSUE_STATE_CMD "$1"; return; fi
  gh api "repos/{owner}/{repo}/issues/$1" --jq .state 2>/dev/null | tr -d '\r'
}

# issue_states_read N...: "N<TAB>open" or "N<TAB>closed" for each, in one GraphQL read (#3876), lower case as REST says it;
# nothing for one GitHub did not answer, and nothing at all when the read fails.
issue_states_read() {
  isr_q=""; for isr_n in "$@"; do case "$isr_n" in ''|*[!0-9]*) ;; *) isr_q="$isr_q i$isr_n: issueOrPullRequest(number: $isr_n) { ... on Issue { number state } ... on PullRequest { number state } }" ;; esac; done
  [ -n "$isr_q" ] || return 0
  gh api graphql -F owner='{owner}' -F name='{repo}' -f query="query(\$owner:String!,\$name:String!){repository(owner:\$owner,name:\$name){$isr_q}}" \
    --jq '.data.repository | to_entries[] | .value | select(. != null and .number != null) | [(.number | tostring), (.state | ascii_downcase | if . == "merged" then "closed" else . end)] | @tsv' 2>/dev/null | tr -d '\r'
}

# closed_among NUMBERS: the numbers (one a line or space separated) that are closed. One that cannot be read is not closed.
# All of them in one read (issue_states_read); one call each only when that read cannot be made. Asked one at a time,
# six issues in progress held the approval 10 s (#6049).
closed_among() {
  ca_nums=$(printf '%s\n' "$1" | tr -d '\r'); ca_states=""
  [ -z "$ca_nums" ] || [ -n "${ISSUE_STATE_CMD:-}" ] || ca_states=$(issue_states_read $ca_nums)
  for ca_n in $ca_nums; do
    case "
$ca_states" in
      *"
$ca_n	closed"*) printf '%s\n' "$ca_n" ;;
      *"
$ca_n	"*) ;;
      *) if [ "$(issue_state_of "$ca_n")" = closed ]; then printf '%s\n' "$ca_n"; fi ;;
    esac
  done
  return 0
}

# facts_without_closed FACTS: the board facts without the lines of an In progress issue that has closed, so the rest of the
# plan reads the board as it is: nothing running, nothing waiting on it. Only In progress issues are asked about (a few calls).
facts_without_closed() {
  fc_gone=""; fc_nums=$(printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' '$1 == "issue" && tolower($4) ~ /(^|,)state: ?in[- ]progress(,|$)/ { print $2 }')
  # All of them in one read (issue_states_read, #3876); one call each only when that read cannot be made.
  fc_states=""; [ -z "$fc_nums" ] || [ -n "${ISSUE_STATE_CMD:-}" ] || fc_states=$(issue_states_read $fc_nums)
  for fc_n in $fc_nums; do
    case "
$fc_states" in
      *"
$fc_n	closed"*) fc_gone="$fc_gone $fc_n" ;;
      *"
$fc_n	"*) ;;
      *) if [ "$(issue_state_of "$fc_n")" = closed ]; then fc_gone="$fc_gone $fc_n"; fi ;;
    esac
  done
  [ -n "$fc_gone" ] || { printf '%s\n' "$1"; return 0; }
  # Closing takes the State label off: do it now for the ones met here, unless the plan runs dry.
  if [ "${PLAN_PUBLISH:-}" != no ]; then for fc_n in $fc_gone; do closed_unlabel "$fc_n" >&2; done; fi
  printf '%s\n' "$1" | awk -F'\t' -v gone="$fc_gone" 'BEGIN { n = split(gone, a, " "); for (i = 1; i <= n; i++) g[a[i]] = 1 } !($1 == "issue" && ($2 in g))'
}

# closed_labels_json LABELS: LABELS (one a line) with every State label dropped, as the body of the labels call. A closed issue
# carries none: closed is what says it is done.
closed_labels_json() {
  printf '%s\n' "$1" | tr -d '\r' | awk '
    function q(s) { gsub(/\\/, "\\\\", s); gsub(/"/, "\\\"", s); return "\"" s "\"" }
    NF && tolower($0) !~ /^state: ?/ { out = out (out == "" ? "" : ",") q($0) }
    END { print "{\"labels\":[" out "]}" }'
}

# closed_unlabel N: take the State label off a closed issue (REST); says what it did, in one line.
closed_unlabel() {
  # Labels that could not be read are not no labels: nothing is written over them (#3876).
  cu_raw=$(gh api "repos/{owner}/{repo}/issues/$1" --jq '.labels[].name' 2>/dev/null) || { echo "closed: could not read #$1's labels, so its State label is left for the next look."; return 0; }
  cu_labels=$(printf '%s\n' "$cu_raw" | tr -d '\r')
  closed_labels_json "$cu_labels" | gh api -X PUT "repos/{owner}/{repo}/issues/$1/labels" --input - >/dev/null 2>&1 \
    && echo "closed: #$1 is closed, so its State label is off." \
    || echo "closed: could not take the State label off #$1."
}

# closed_state_labels: the closed issues that still carry In progress, Ready, Waiting on owner or Blocked, "NUMBER<TAB>LABEL"
# a line, from the closed issue list (one REST call per label, newest first; none to read means nothing printed).
closed_state_labels() {
  for csl_l in "state:in-progress" "state:ready" "state:waiting-on-owner" "state:blocked" "state: in progress" "state: ready" "state: waiting on owner" "state: blocked"; do
    gh api -X GET "repos/{owner}/{repo}/issues" -f state=closed -f labels="$csl_l" -f per_page=100 --jq '.[] | select(.pull_request | not) | .number' 2>/dev/null | tr -d '\r' | sed "s/\$/	$csl_l/" | sed '/^	/d'
  done
}

# drop_closed_goals ROUND: the round without a "name-files N" or "dispatch N" goal for an issue that is closed now. A look
# that settled and closed an issue earlier in itself must not propose work on it in the same plan (#6680). Asked once,
# for the numbers those goals name; a number GitHub cannot say is kept.
drop_closed_goals() {
  dcg_nums=$(printf '%s\n' "$1" | awk -F'\t' '$1 ~ /^(name-files|dispatch) [0-9]+$/ { sub(/^[^ ]+ /, "", $1); print $1 }')
  [ -n "$dcg_nums" ] || { printf '%s\n' "$1"; return 0; }
  dcg_gone=$(closed_among "$dcg_nums" | tr '\n' ' ')
  [ -n "$dcg_gone" ] || { printf '%s\n' "$1"; return 0; }
  printf '%s\n' "$1" | awk -F'\t' -v gone="$dcg_gone" 'BEGIN { n = split(gone, a, " "); for (i = 1; i <= n; i++) g[a[i]] = 1 }
    { if ($1 ~ /^(name-files|dispatch) [0-9]+$/) { k = $1; sub(/^[^ ]+ /, "", k); if (k in g) next } print }'
}
