#!/bin/sh
# queue_note_post: a note the queue leaves directly on a pull request or
# issue (a batch closed, a change merged into a batch, held for your read,
# a conflict, an unstick, a refused change), through the same helper the
# standing logs use (note-post-lib.sh, #3324): the service, as the app,
# when this project is connected, else gh_write as before. A project that
# has not synced the template yet (no scripts/ci/note-post-lib.sh) keeps
# the old path, so this is never a hard dependency. Sourced by
# scripts/ci/merge-queue.sh; functions only, run from merge-queue.sh's own
# variables ($here).

# queue_note_post ISSUE BODY: prints the comment's link on success (gh's
# own -F body shape); returns the real exit code either way, so the
# caller's own `&&`/`||` still reads whether the note landed.
queue_note_post() {
  [ -n "${QUEUE_NOTE_POST_LOADED:-}" ] || { [ -f "$here/note-post-lib.sh" ] && . "$here/note-post-lib.sh" && QUEUE_NOTE_POST_LOADED=1; }
  if [ "${QUEUE_NOTE_POST_LOADED:-}" = 1 ]; then
    note_post "the merge queue" "$1" "$2"; qnp_rc=$?
    return $qnp_rc
  fi
  gh_write api -X POST "repos/{owner}/{repo}/issues/$1/comments" -f body="$2" --jq .html_url
}
