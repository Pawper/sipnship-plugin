#!/bin/sh
# node_cases SAY FILE PATTERN
# Runs the cases of one node:test FILE whose names match PATTERN, as one line
# of the block that sources this: "ok SAY (N cases)" when none failed, else a
# FAIL with the failing cases named. A machine without node skips it.
. "$root/tests/node-run-lib.sh"
node_cases() {
  if ! command -v node >/dev/null 2>&1; then printf 'skip  node is not on this machine\n'; return 0; fi
  nc_log=$(mktemp)
  node_run "$nc_log" --test-reporter tap --test-name-pattern "$3" "$2"
  nc_out=$(cat "$nc_log")
  nc_fail=$(printf '%s\n' "$nc_out" | sed -n 's/^# fail \([0-9]*\).*/\1/p' | tr -d '\r')
  nc_pass=$(printf '%s\n' "$nc_out" | sed -n 's/^# pass \([0-9]*\).*/\1/p' | tr -d '\r')
  eq "$1 (${nc_pass:-0} cases)" "0" "${nc_fail:-1}"
  [ "${nc_fail:-1}" = 0 ] || printf '%s\n' "$nc_out" | grep -E '^not ok' | head -n 10
  # A file that leaves a program running fails here, named with the file; the program has been ended.
  eq "$1: no program is left running by $(basename "$2")" "" "$node_run_left"
  return 0
}
