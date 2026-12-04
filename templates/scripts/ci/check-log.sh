#!/bin/sh
# Run one check and keep what it printed, so a failing run can say why.
#   sh scripts/ci/check-log.sh COMMAND [ARGS...]
# The output goes to the job's log as usual and also to
# $RUNNER_TEMP/check.log, which each check overwrites: the checks job stops
# at its first failure, so the file holds the failed check's own lines.
# "Say what failed" (failure-report.sh job) reads them into the annotation
# and the job summary, which the report job and the merge queue then read
# back even though the run was cancelled before they started. The exit code
# is the check's own.
#
# Side by side (checks-local.sh --ci sets CHECK_LOG_KEEP): each check's output
# and exit are kept in CHECKS_DONE by its command line, never in the shared
# check.log. A later step with the same command finds it kept and shows it,
# writing check.log as if it had run there, instead of running it again.
log="${RUNNER_TEMP:-.scratch}/check.log"
mkdir -p "$(dirname "$log")" 2>/dev/null || true
if [ -n "${CHECKS_DONE:-}" ] && [ -d "$CHECKS_DONE" ]; then
  kept="$CHECKS_DONE/$(printf '%s\n' "$@" | cksum | tr ' ' _)"
  if [ -n "${CHECK_LOG_KEEP:-}" ]; then
    "$@" > "$kept.out" 2>&1
    code=$?
    echo "$code" > "$kept.rc.part" && mv "$kept.rc.part" "$kept.rc"
    cat "$kept.out"
    exit "$code"
  fi
  # Only a whole kept result is shown: with no exit code, or one that is not
  # a number (cut off as it was kept), the check runs here itself.
  rc=$(cat "$kept.rc" 2>/dev/null)
  case "$rc" in
    ''|*[!0-9]*) ;;
    *) cp "$kept.out" "$log"
       cat "$log"
       echo "(This check ran side by side with the others, in the step \"Run the quick checks side by side\"; its result is shown here.)"
       exit "$rc" ;;
  esac
fi
"$@" > "$log" 2>&1
code=$?
cat "$log"
exit "$code"
