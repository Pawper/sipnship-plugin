#!/bin/sh
# An issue paused on purpose is started by nobody (#3663, #3794). The mark is the one label the queue's pause and
# resume already use, "queue:paused", here on an issue: the plan leaves the issue out of every round and says so, and
# claim.sh, the door every starter passes, refuses it. Resuming takes the label off. Only paused_issue_why calls gh.
PAUSE_LABEL=queue:paused
PAUSED_ISSUE_WHY="Paused on purpose: no agent starts it until it is resumed"

# issue_paused LABELS (comma separated): "yes" when the pause label is among them.
issue_paused() {
  case ",$(printf '%s' "$1" | tr -d '\r' | tr 'A-Z' 'a-z')," in *",$PAUSE_LABEL,"*) echo yes ;; *) echo no ;; esac
}

# paused_issue_why ISSUE: why ISSUE is refused when it carries the mark, or nothing. A read that fails holds nothing.
paused_issue_why() {
  pi_marks=$(gh api "repos/{owner}/{repo}/issues/$1" --jq '[.labels[]?.name] | join(",")' 2>/dev/null) || return 0
  [ "$(issue_paused "$pi_marks")" != yes ] || echo "$PAUSED_ISSUE_WHY"
}

# paused_ready_holds FACTS: the plan's hold line for each paused Ready issue of FACTS (board-now.sh's lines). No call.
paused_ready_holds() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v l=",$PAUSE_LABEL," -v why="$PAUSED_ISSUE_WHY" '
    $1 == "issue" { have = "," tolower($4) ","; if (index(have, l) && have ~ /,(state: ?)?ready,/) print "hold\t" $2 "\t" $3 "\t" why }'
}
