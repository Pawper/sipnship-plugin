#!/bin/sh
# Run this checkout's own merge queue with the installed plugin's worktree
# tidy, for a checkout whose copy of the tidy is an older one. A queue run from
# such a checkout is refused (hooks: older_tidy), because the old tidy can move
# folders that are not the project's own, and every release can be newer than
# what the project last took. Nothing in the project is written: the queue
# already runs from a temporary copy of itself, and this makes that copy, with
# the two tidy scripts taken from the plugin.
#
# It is named merge-queue.sh so that every rule about a queue command (the batch
# rule, the request budget, no run without a sign-in) holds for it too.
#
# Usage, from the checkout: sh newer-tidy/merge-queue.sh [the queue's own options]
plugin=$(cd "$(dirname "$0")/../../.." && pwd)
root=$(git rev-parse --show-toplevel 2>/dev/null) || { echo "Run this from the project's checkout." >&2; exit 2; }
here="$root/scripts/ci"
grep -q 'QUEUE_FROM_COPY' "$here/merge-queue.sh" 2>/dev/null || { echo "This checkout has no queue that runs from a copy of itself (scripts/ci/merge-queue.sh); bring it current first." >&2; exit 2; }
qc=$(mktemp -d "${TMPDIR:-/tmp}/sipnship.XXXXXX") && mkdir -p "$qc/ci/queue" || { echo "No temporary folder for the queue's copy." >&2; exit 2; }
# The same files the queue copies for itself, and all or nothing: a queue with a file missing is not the project's.
for f in "$here"/* "$here"/queue/*; do
  [ -f "$f" ] || continue
  case "$f" in "$here"/queue/*) to="$qc/ci/queue/" ;; *) to="$qc/ci/" ;; esac
  cp "$f" "$to" || exit 2
done
cp "$plugin/templates/scripts/worktrees.sh" "$plugin/templates/scripts/worktrees-lib.sh" "$qc/" || exit 2
QUEUE_FROM_COPY=1; export QUEUE_FROM_COPY
exec sh "$qc/ci/merge-queue.sh" "$@"
