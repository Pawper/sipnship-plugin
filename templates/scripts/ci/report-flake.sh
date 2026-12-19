#!/bin/sh
# Main went green again: when the red-main issue still open holds exactly one
# red run, the very next run on main cleared it with no fix. Record that on the
# issue as a flake, naming the test, before CI closes it; the audit counts the
# "Flaky test:" lines (flaky-audit.sh).
#   sh scripts/ci/report-flake.sh GREEN_RUN_ID
# Needs GH_TOKEN and GH_REPO; REST only.
here=$(dirname "$0")
. "$here/flake-lib.sh"
# The note goes out as SipNShip where the project is connected (#4248, specs/041-one-app-voice); a project without ci-note.sh keeps the plain post.
if [ -f "$here/ci-note.sh" ]; then . "$here/ci-note.sh"; else ci_note() { gh api "repos/$repo/issues/$1/comments" -f body="$2"; }; fi
repo=${GH_REPO:-$(gh repo view --json nameWithOwner -q .nameWithOwner 2>/dev/null)}
server=${GITHUB_SERVER_URL:-https://github.com}
url="$server/$repo/actions/runs/$1"
for n in $(gh api "repos/$repo/issues?labels=ci-red&state=open&per_page=20" --jq '.[].number' 2>/dev/null | tr -d '\r'); do
  text=$(gh api "repos/$repo/issues/$n" --jq '.body' 2>/dev/null; gh api "repos/$repo/issues/$n/comments?per_page=100" --jq '.[].body' 2>/dev/null)
  [ "$(flake_decision "$text")" = yes ] || continue
  ci_note "$n" "$(flake_note "$text" "$url")" >/dev/null && echo "Recorded the flake on #$n."
done
