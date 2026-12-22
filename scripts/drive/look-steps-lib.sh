#!/bin/sh
# The look's steps beside the plan and the approval, each bounded and timed (specs/030-plugin-wake, #5378). Sourced
# by wake-check.sh. Unbounded, the steps before the plan could run past the time a tick allows, and the tick then
# ended the look with no "start:" or "nothing:" line at all.
#
# The steps before the plan share WAKE_PRE_SECONDS (120); each also has a limit of its own, and each is given at least
# WAKE_STEP_FLOOR (10) seconds, so a slow step early on never stops a later one from being tried. A step stopped is
# said in one line and the look goes on: the next look takes it up again. Where each look's seconds went is kept in
# .scratch/drive/look-times.txt, "SECONDS<TAB>STEP" a line, and the step it is in in wake-step.txt.

# look_begin: the look's clock and times file start, and fd 3 is the look's own output, so a step run inside $(...) can
# still say it was stopped.
look_begin() {
  LOOK_T0=$(date +%s); LOOK_TIMES=.scratch/drive/look-times.txt
  mkdir -p .scratch/drive 2>/dev/null; : > "$LOOK_TIMES" 2>/dev/null || true
  exec 3>&1
}

# look_allow LIMIT SPENT: the seconds a step with LIMIT of its own is given, SPENT seconds into the look. Pure.
look_allow() {
  la_left=$(( ${WAKE_PRE_SECONDS:-120} - $2 ))
  [ "$la_left" -ge "${WAKE_STEP_FLOOR:-10}" ] || la_left=${WAKE_STEP_FLOOR:-10}
  [ "$la_left" -lt "$1" ] || la_left=$1
  echo "$la_left"
}

# look_mark STEP SINCE: keeps how long STEP took, from SINCE (a time in seconds).
look_mark() { printf '%s\t%s\n' "$(( $(date +%s) - $2 ))" "$1" >> "$LOOK_TIMES" 2>/dev/null || true; }

# look_step STEP LIMIT SCRIPT [ARGS...]: runs SCRIPT under its share of the time, its output as its own. With no
# `timeout` on the machine it runs unbounded, as before. STEP is said to a person when it is stopped.
look_step() {
  ls_name=$1; ls_secs=$(look_allow "$2" "$(( $(date +%s) - LOOK_T0 ))"); shift 2
  echo "$ls_name (allowed $ls_secs seconds)" > .scratch/drive/wake-step.txt 2>/dev/null
  ls_at=$(date +%s); ls_rc=0
  if command -v timeout >/dev/null 2>&1; then timeout -k 5 "$ls_secs" sh "$@" 3>&- || ls_rc=$?; else sh "$@" 3>&- || ls_rc=$?; fi
  look_mark "$ls_name" "$ls_at"
  case "$ls_rc" in 124|137) echo "cut: $ls_name did not finish in $ls_secs seconds, so the look went on without it; the next look takes it up" >&3 ;; esac
}

# look_slow_line TIMES SECONDS: nothing while the look has taken no more than LOOK_SLOW_SECONDS (60); past that, one
# line with its seconds and the three longest steps of TIMES. Pure. It only says, and stops nothing.
look_slow_line() {
  [ "$2" -gt "${LOOK_SLOW_SECONDS:-60}" ] || return 0
  lsl=$(printf '%s\n' "$1" | sort -t "$(printf '\t')" -k1,1nr | head -n 3 | awk -F'\t' 'NF == 2 { s = s (s == "" ? "" : ", ") $2 " " $1 "s" } END { print s }')
  printf 'look: %s seconds so far; the longest steps were %s\n' "$2" "$lsl"
}
