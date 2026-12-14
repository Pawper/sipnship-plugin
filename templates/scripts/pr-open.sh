#!/bin/sh
# Open a pull request through REST, with the body read from a file, and
# print its address. gh pr create goes through GraphQL, whose secondary
# limit on concurrent calls trips first when many agents work at once;
# REST has its own budget. A body in a file also keeps the Bash call short
# enough for the task window.
#
# Usage: sh scripts/pr-open.sh "TITLE" BODY_FILE [BASE] [HEAD]
#   PR_LABELS=ci:full,queue:paused puts those labels on it as it opens.
#   BASE defaults to main; HEAD to the current branch.
set -e
here=$(cd "$(dirname "$0")" && pwd)
. "$here/pr-lib.sh"
title=$1; body_file=$2; base=${3:-main}; head=${4:-$(git rev-parse --abbrev-ref HEAD)}
[ -n "$title" ] && [ -n "$body_file" ] || { echo 'Usage: sh scripts/pr-open.sh "TITLE" BODY_FILE [BASE] [HEAD]' >&2; exit 2; }
[ -f "$body_file" ] || { echo "No such body file: $body_file (write it under .scratch/)" >&2; exit 2; }
[ "$head" != HEAD ] || { echo "Detached HEAD; name the head branch as the fourth argument." >&2; exit 2; }
stray=$(pr_stray_closers "$(cat "$body_file")")
if [ -n "$stray" ]; then
  echo "The body would close an issue by accident. GitHub closes #N after close, fix or resolve in any form, anywhere in the text:" >&2
  printf '  %s\n' "$stray" >&2
  echo 'Reword each as "files #N" or "see #N"; only a line starting "Closes #N" should close an issue. Nothing was opened.' >&2
  exit 2
fi
git ls-remote --exit-code --heads origin "$head" >/dev/null 2>&1 || { echo "The branch $head is not on origin yet; push it first." >&2; exit 2; }
out=$(gh api -X POST "repos/{owner}/{repo}/pulls" -f base="$base" -f head="$head" -f title="$title" -F body=@"$body_file" --jq '"\(.number)\t\(.html_url)"' 2>&1) || {
  case "$out" in
    *"A pull request already exists"*) echo "A pull request for $head already exists:"; gh api "repos/{owner}/{repo}/pulls?head={owner}:$head&state=open" --jq '.[] | "#\(.number) \(.html_url)"'; exit 0 ;;
    *"rate limit"*|*"secondary"*) echo "GitHub refused the call for its rate limit; wait 90 seconds and run it again, never at once." >&2; exit 1 ;;
    *) printf '%s\n' "$out" >&2; exit 1 ;;
  esac
}
pr_num=${out%%	*}
# Labels given in PR_LABELS (comma separated, e.g. PR_LABELS=ci:full,queue:paused) go on in the first call after it
# opens. A run reads the live labels when it classifies (#4491), so one added late is seen too; this keeps it early.
if [ -n "${PR_LABELS:-}" ]; then
  set --; ifs=$IFS; IFS=,
  for l in $PR_LABELS; do set -- "$@" -f "labels[]=$l"; done
  IFS=$ifs
  gh api -X POST "repos/{owner}/{repo}/issues/$pr_num/labels" "$@" >/dev/null 2>&1 || echo "Labels $PR_LABELS could not be set; add them by hand (a run reads them live)." >&2
fi
# A body that says "Queue: hold" is held the moment it opens, label or no: the label is added here, so the line
# and the label never disagree and the queue cannot land it unread.
if [ "$(pr_body_held "$(cat "$body_file")")" = yes ]; then
  if gh api -X POST "repos/{owner}/{repo}/issues/$pr_num/labels" -f 'labels[]=queue:hold' >/dev/null 2>&1; then
    echo "Its body says Queue: hold, so queue:hold is on it and the queue will not land it unread."
    # The hold's record, so a read that later lets it go is kept and not held again as a new design (#3543).
    # Posted as SipNShip, naming the agent, where the project is connected; with the builder's own sign-in only where it
    # is not, or the service refuses (#4246). note_post says so itself on the next note when it fell back.
    hold_note='Held for you to read, as its text asks, so it waits for your read before it goes into your project.
<!-- sipnship-design-held -->'
    if [ -f "$here/ci/note-post-lib.sh" ]; then
      ( . "$here/ci/note-post-lib.sh"; note_post "the agent that opened it" "$pr_num" "$hold_note" ) >/dev/null 2>&1 || true
    else
      gh api -X POST "repos/{owner}/{repo}/issues/$pr_num/comments" -f body="$hold_note" >/dev/null 2>&1 || true
    fi
  else
    echo "Its body says Queue: hold but queue:hold could not be set; set it by hand." >&2
  fi
fi
echo "Opened pull request #$pr_num: ${out#*	}"
