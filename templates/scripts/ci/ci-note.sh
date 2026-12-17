#!/bin/sh
# ci_note ISSUE BODY: a note a CI script leaves on an issue or pull request,
# through note-post-lib.sh (#4248, specs/041-one-app-voice): as SipNShip
# where the project is connected, with the runner's own sign-in otherwise,
# so no script writes a comment with gh directly. Prints the link; returns 1
# when nothing took it. Sourced; functions only.
ci_note_here=${here:-${top:+$top/scripts/ci}}; ci_note_here=${ci_note_here:-scripts/ci}
ci_note() {
  [ -n "${CI_NOTE_LOADED:-}" ] || { [ -f "$ci_note_here/note-post-lib.sh" ] && . "$ci_note_here/note-post-lib.sh" && CI_NOTE_LOADED=1; }
  if [ "${CI_NOTE_LOADED:-}" = 1 ]; then note_post "the merge queue" "$1" "$2"; return $?; fi
  gh api -X POST "repos/{owner}/{repo}/issues/$1/comments" -f body="$2" --jq .html_url
}
