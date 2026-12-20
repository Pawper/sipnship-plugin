#!/bin/sh
# For the nightly audit: every open issue still held behind the read of a design
# that has since landed or closed, one line each, "#N still waits on the read of its
# design (pull request #P), which has landed." A build held for its design carries the
# note the queue leaves on it ("this build waits on the read of its design (pull request
# #P)"); when the design lands the queue frees the build and marks that it said so
# ("sipnship-design-free-P"). A build with the note and no such mark, whose design pull
# request is no longer open, is a hold whose cause has ended and that nothing freed
# (a drain that never ran the look, a refused post). Named a night after, not left to
# sit. Only open issues in a State that waits or is ready are read, at most 100 a look.
# REST only; prints nothing when all is well or GitHub cannot be asked. Needs GH_REPO.
repo=${GH_REPO:-}
[ -n "$repo" ] || exit 0
for label in "state:ready" "state:blocked" "state:waiting-on-owner" \
             "state: ready" "state: blocked" "state: waiting on owner"; do
  numbers=$(gh api -X GET "repos/$repo/issues" -f state=open -f labels="$label" -f per_page=100 \
    --jq '.[] | select((.pull_request | not) and .comments > 0) | .number' 2>/dev/null | tr -d '\r') || continue
  for n in $numbers; do
    c=$(gh api "repos/$repo/issues/$n/comments?per_page=100" --jq '.[].body' 2>/dev/null | tr -d '\r') || continue
    pr=$(printf '%s\n' "$c" | grep -oE 'this build waits on the read of its design \(pull request #[0-9]+\)' | tail -n 1 | grep -oE '[0-9]+')
    [ -n "$pr" ] || continue
    printf '%s\n' "$c" | grep -q "sipnship-design-free-$pr" && continue
    state=$(gh api "repos/$repo/pulls/$pr" --jq 'if .merged then "merged" else .state end' 2>/dev/null | tr -d '\r')
    case "$state" in
      merged) printf '#%s still waits on the read of its design (pull request #%s), which has landed.\n' "$n" "$pr" ;;
      closed) printf '#%s still waits on the read of its design (pull request #%s), which was closed without landing.\n' "$n" "$pr" ;;
    esac
  done
done | awk '!seen[$0]++'
exit 0
