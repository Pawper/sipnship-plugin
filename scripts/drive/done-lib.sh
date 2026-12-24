#!/bin/sh
# A goal a round finds already done (the pull request merged by hand, the
# issue closed, a release already published) is dropped from the approved
# list the first time, with one line saying so; without this it is carried
# from the same static proposal and reply and skipped again on every tick
# after (#2052). goal-done.sh (production) writes the record this reads;
# this file is the pure half, covered by tests/run.sh.

# drop_done_goals GOALS DONE
# GOALS are approval.sh's approved goal lines; DONE the lines already
# recorded as done (goal-done.sh writes .scratch/drive/done.tsv, one exact
# goal line per line). Prints GOALS with every line DONE already names
# removed; passes GOALS through unchanged when DONE is empty.
drop_done_goals() {
  [ -n "$2" ] || { printf '%s\n' "$1"; return 0; }
  printf '%s\n' "$1" | awk -v done="$(printf '%s\n' "$2" | tr -d '\r')" '
    BEGIN { n = split(done, a, "\n"); for (i = 1; i <= n; i++) if (a[i] != "") skip[a[i]] = 1 }
    NF && !($0 in skip)'
}

# done_change_forgotten RECORDED_SHA RECORDED_AT HEAD_SHA NEEDS CLAIMED NOW
# "yes" when a done goal naming a change is to be derived again (#5257): the
# change still needs it (NEEDS "yes": red or conflicting), nobody is on it
# (CLAIMED empty), and either its head moved since the record or the agent sent
# has had GOAL_AGAIN_SECONDS (1800) and is gone. No record is an old one.
done_change_forgotten() {
  if [ "$4" != yes ] || [ -n "$5" ]; then echo no
  elif [ "$1" != "$3" ] || [ "$(( $6 - ${2:-0} ))" -ge "${GOAL_AGAIN_SECONDS:-1800}" ]; then echo yes
  else echo no; fi
}

# forget_done_changes APPROVED
# For each approved fix-pr or merge-main goal that done.tsv would drop, read the
# change (REST) and take the record out when done_change_forgotten says so. A
# change that is closed, or cannot be read, keeps its record. Needs idle-lib.sh.
forget_done_changes() {
  [ -s .scratch/drive/done.tsv ] || return 0
  printf '%s\n' "$1" | grep -E '^(fix-pr|merge-main) [0-9]+' | while IFS= read -r fd_goal; do
    tr -d '\r' < .scratch/drive/done.tsv | FD_GOAL=$fd_goal awk '$0 == ENVIRON["FD_GOAL"] { f = 1 } END { exit !f }' || continue
    fd_pr=$(printf '%s\n' "$fd_goal" | awk '{ sub(/\t.*/, ""); print $2 }')
    fd_read=$(gh api "repos/{owner}/{repo}/pulls/$fd_pr" --jq '[.state, .head.sha, (.mergeable | tostring), ([(.body // "") | scan("(?i)(?:closes|fixes|resolves) #([0-9]+)") | .[0]] | join(" "))] | join("|")' 2>/dev/null | tr -d '\r')
    [ "${fd_read%%|*}" = open ] || continue
    fd_sha=$(printf '%s' "$fd_read" | cut -d'|' -f2)
    fd_needs=no
    if [ "$(dropped_at "$(dropped_heads)" "$fd_pr" "$fd_sha")" = yes ]; then fd_needs=yes  # dropped from a batch: it needs repair again (#5731)
    elif [ "$(printf '%s' "$fd_read" | cut -d'|' -f3)" = false ]; then fd_needs=yes
    elif [ "$(gh api "repos/{owner}/{repo}/commits/$fd_sha/check-runs?per_page=100" --jq 'if any(.check_runs[]; .status != "completed") then "pending" elif any(.check_runs[]; .conclusion == "failure" or .conclusion == "timed_out") then "red" else "green" end' 2>/dev/null | tr -d '\r')" = red ]; then fd_needs=yes; fi
    [ "$fd_needs" = yes ] || continue
    fd_rec=$(cat .scratch/drive/done-head.tsv 2>/dev/null | tr -d '\r' | FD_GOAL=$fd_goal awk '{ s = $0; sub(/^[^\t]*\t[^\t]*\t/, "", s) } s == ENVIRON["FD_GOAL"] { last = $0 } END { print last }')
    fd_claimed=$(idle_claimed "$fd_pr $(printf '%s' "$fd_read" | cut -d'|' -f4)")
    [ "$(done_change_forgotten "$(printf '%s' "$fd_rec" | cut -f1)" "$(printf '%s' "$fd_rec" | cut -f2)" "$fd_sha" "$fd_needs" "$fd_claimed" "$(date +%s)")" = yes ] || continue
    tr -d '\r' < .scratch/drive/done.tsv | FD_GOAL=$fd_goal awk '$0 != ENVIRON["FD_GOAL"]' > .scratch/drive/done.tsv.new && mv .scratch/drive/done.tsv.new .scratch/drive/done.tsv
  done
}
