#!/bin/sh
# Main went green: close every open red-main issue, since the queue already
# judges main only by its newest commit's newest finished full check
# (main_red_issue, scripts/ci/queue/halve.sh) — an issue left open by an
# older or slower run is stale the moment a green run for the newest commit
# is seen, whichever finished first.
#   sh scripts/ci/report-green.sh RUN_ID [SHA]
# Needs GH_TOKEN and GH_REPO; REST only, retried a few times before giving
# up, and never swallowed quietly: "for n in $(gh issue list ...)" once hid
# a transient network error from the list call itself inside a step that
# still reported green, leaving a red-main issue open with no comment for
# over an hour while every green change waited behind it (#3117). The close
# itself (the PATCH and the comment after it) is retried the same way: main's
# second attempt went green, this script found the open issue, and a one-off
# network failure on the PATCH call alone (no retry) left it open with every
# machine free until a person closed it by hand (#3139).
here=$(dirname "$0")
# What main is doing is told even where the note helper is missing: the note then goes with the runner's own sign-in.
if [ -f "$here/ci-note.sh" ]; then . "$here/ci-note.sh"; else ci_note() { gh api "repos/$repo/issues/$1/comments" -f body="$2"; }; fi
repo=${GH_REPO:-$(gh repo view --json nameWithOwner -q .nameWithOwner 2>/dev/null)}
server=${GITHUB_SERVER_URL:-https://github.com}
run_id=$1; sha=${2:-}
url="$server/$repo/actions/runs/$run_id"
rg_err=$(mktemp "${TMPDIR:-/tmp}/report-green.XXXXXX" 2>/dev/null) || rg_err="${TMPDIR:-/tmp}/report-green.err.$$"

# A note that misread a green main is closed saying so, before the rest are closed as fixed.
[ ! -f "$here/gate.sh" ] || sh "$here/gate.sh" close-misread || true

rg_tries=0
while :; do
  if open=$(gh api "repos/$repo/issues?labels=ci-red&state=open&per_page=20" --jq '.[].number' 2>"$rg_err"); then break; fi
  rg_tries=$((rg_tries + 1))
  if [ "$rg_tries" -ge 3 ]; then
    echo "Could not read the open red-main issues after three tries ($(head -n 1 "$rg_err" 2>/dev/null | tr -d '\r')); nothing closed. The next green run tries again."
    rm -f "$rg_err" 2>/dev/null
    exit 1
  fi
  sleep 5
done
open=$(printf '%s\n' "$open" | tr -d '\r' | sed '/^$/d')
if [ -z "$open" ]; then echo "No open red-main issue."; rm -f "$rg_err" 2>/dev/null; exit 0; fi

# rg_retry CMD...: run a gh api call up to three times, 5s apart, the same
# shape as the list read above, so a one-off network failure on the close
# itself (or the comment after it) does not leave a green main looking red.
rg_retry() {
  rr_tries=0
  while :; do
    if "$@" >/dev/null 2>"$rg_err"; then return 0; fi
    rr_tries=$((rr_tries + 1))
    [ "$rr_tries" -ge 3 ] && return 1
    sleep 5
  done
}

for n in $open; do
  # Say "the same commit passed" only when this run's own SHA is the one the
  # issue named as red; a newer commit's green run still closes it (main is
  # judged by its newest commit alone), but is not the same commit passing.
  text=$(gh api "repos/$repo/issues/$n" --jq '.body' 2>/dev/null; gh api "repos/$repo/issues/$n/comments?per_page=100" --jq '.[].body' 2>/dev/null)
  note="Main is green again: $url."
  if [ -n "$sha" ] && printf '%s' "$text" | grep -qF "$sha"; then
    note="Main's commit $(printf '%s' "$sha" | cut -c1-7) was reported red, and the same commit passed: $url."
  fi
  if rg_retry gh api -X PATCH "repos/$repo/issues/$n" -f state=closed; then
    rg_retry ci_note "$n" "$note Closed by CI." || true
    echo "closed #$n"
  else
    echo "Could not close #$n after three tries ($(head -n 1 "$rg_err" 2>/dev/null | tr -d '\r')); close it by hand."
  fi
done
rm -f "$rg_err" 2>/dev/null
exit 0
