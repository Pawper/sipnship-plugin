#!/bin/sh
# Record that an approved goal turned out already done (the pull request
# merged by hand, the issue closed, a release already published), so
# approval.sh (drop_done_goals, done-lib.sh) never derives it as approved
# again from the same static proposal and reply, every tick after (#2052).
#
# Usage, from the project root: sh "$CLAUDE_PLUGIN_ROOT/scripts/drive/goal-done.sh" "GOAL LINE"
# GOAL LINE is the exact goal line approval.sh printed (a set-aside already
# settled by set-aside-lib.sh has its own, earlier check; this is for every
# other goal kind). Appends it to .scratch/drive/done.tsv. A goal naming a
# change also records the change's head commit and the time, so it can be
# forgotten when the change needs it again (forget_done_changes, #5257).
[ -n "${1:-}" ] || { echo "usage: goal-done.sh \"GOAL LINE\"" >&2; exit 1; }
mkdir -p .scratch/drive
printf '%s\n' "$1" >> .scratch/drive/done.tsv
# A dispatch also records when, for each of its issues, so the plan holds it until the issue changes after this and
# then forgets the record (done_holds in plan-holds-lib.sh, #5272).
case "$1" in
  "fix-pr "*|"merge-main "*)
    gd_pr=$(printf '%s\n' "$1" | awk '{ sub(/\t.*/, ""); print $2 }')
    case "$gd_pr" in
      ''|*[!0-9]*) ;;
      *) gd_sha=$(gh api "repos/{owner}/{repo}/pulls/$gd_pr" --jq .head.sha 2>/dev/null | tr -d '\r')
         printf '%s\t%s\t%s\n' "${gd_sha:--}" "$(date +%s)" "$1" >> .scratch/drive/done-head.tsv ;;
    esac ;;
  "dispatch "*)
    gd_now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
    for gd_n in $(printf '%s\n' "$1" | cut -f1 | sed 's/^dispatch //'); do
      case "$gd_n" in ''|*[!0-9]*) break ;; *) printf '%s\t%s\n' "$gd_n" "$gd_now" >> .scratch/drive/done-at.tsv ;; esac  # the numbers lead; a title follows
    done ;;
esac
echo "dropped from the approved list, not derived again: $1"
