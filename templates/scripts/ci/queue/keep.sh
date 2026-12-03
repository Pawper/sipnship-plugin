#!/bin/sh
# The machines kept for landing follow the need now (#2906). Run by queue-drain.yml's ten-minute schedule
# when no drain is owed: it reads the same counts a drain reads at each round (runner_labels_keep in runs.sh),
# sets the labels the same way, and publishes the state so the Machines list says which free machines are
# kept. A drain that holds the queue's lock keeps the machines itself each round, so this leaves it alone.
#
# Usage: sh scripts/ci/queue/keep.sh   (GH_TOKEN, GH_REPO; QUEUE_MERGE_TOKEN when the queue has its own)
here=$(cd "$(dirname "$0")/.." && pwd)
tab=$(printf '\t')
flaky_dir=${QUEUE_DIR:-.scratch/queue}; mkdir -p "$flaky_dir" 2>/dev/null || true
log_file=$flaky_dir/log
. "$here/queue/state.sh"; . "$here/batch-lib.sh"; . "$here/queue/runs.sh"
# No machine works for something that has ended, whether or not a drain holds the lock (#3659).
sh "$here/cancel-ended-runs.sh" 2>/dev/null || true
if gh api "repos/{owner}/{repo}/git/ref/queue/lock" >/dev/null 2>&1; then echo "A drain is running; it keeps the machines itself."; exit 0; fi
KEEP_LINE_STUCK=yes; export KEEP_LINE_STUCK # no drain is owed, so a line of green changes is not moving (#3642)
runner_labels_keep
sh "$here/publish-state.sh" >/dev/null 2>&1 || true
exit 0
