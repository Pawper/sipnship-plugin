# Sourced by merge-queue.sh before anything else: copy the queue and start it again from the copy.
# Run from a copy. sh reads a script as it goes, so an agent switching the
# checkout to another branch mid-drain could change the queue under itself.
# The copy holds scripts/ci and the worktree scripts it calls.
if [ -z "$QUEUE_FROM_COPY" ]; then
  # Git Bash's /tmp is one folder for every process of an account: with several runners on a computer it is one
  # runner's own temporary folder, emptied when that runner starts or ends a job. On a runner, everything this run
  # keeps for a while goes in this runner's own, which nothing else empties (#7326).
  case "${TMPDIR:-/tmp}" in /tmp|/tmp/) [ -z "${RUNNER_TEMP:-}" ] || { TMPDIR=$RUNNER_TEMP; ! command -v cygpath >/dev/null 2>&1 || TMPDIR=$(cygpath -m "$RUNNER_TEMP"); export TMPDIR; } ;; esac
  qc=$(mktemp -d "${TMPDIR:-/tmp}/sipnship.XXXXXX" 2>/dev/null || echo "${TMPDIR:-/tmp}/queue-$$")
  mkdir -p "$qc/ci/queue" && { for f in "$here"/* "$here"/queue/*; do if [ -f "$f" ]; then case "$f" in "$here"/queue/*) cp "$f" "$qc/ci/queue/" 2>/dev/null || true ;; *) cp "$f" "$qc/ci/" 2>/dev/null || true ;; esac; fi; done; }
  for f in worktrees.sh worktrees-lib.sh; do if [ -f "$here/../$f" ]; then cp "$here/../$f" "$qc/"; fi; done
  QUEUE_FROM_COPY=1; export QUEUE_FROM_COPY
  exec sh "$qc/ci/merge-queue.sh" "$@"
fi
