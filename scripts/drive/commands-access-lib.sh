#!/bin/sh
# Helpers for the drive's check that an agent it starts can run a build's commands (specs/025-drive-wake, #5347).
# A tick woken under a session whose permissions refuse the package install and the test runners would claim a
# unit, set it In progress, publish the round as started and start an agent that can build nothing. The probe
# runs the same kinds of command by script before anything is claimed. Everything here is pure except
# commands_probe, which runs the commands it is given.

# commands_probe SECONDS COMMAND...
# Prints "ok" when every command ends cleanly within SECONDS seconds, else "denied" and the first command word that
# did not. Each command is one string run with sh -c, output dropped.
commands_probe() {
  cp_secs=$1; shift
  for cp_cmd in "$@"; do
    if command -v timeout >/dev/null 2>&1; then timeout -k 5 "$cp_secs" sh -c "$cp_cmd" >/dev/null 2>&1; else sh -c "$cp_cmd" >/dev/null 2>&1; fi \
      || { echo "denied ${cp_cmd%% *}"; return 0; }
  done
  echo ok
}

# commands_access_report PROBE
# PROBE is commands_probe's answer. Prints "ok" or, when denied, "held:" (the approval's line, plain words), "waits:"
# (the Work tab's line) and "detail:" (the secondary line naming the command that was refused).
commands_access_report() {
  case "$1" in ok*|'') echo ok; return 0 ;; esac
  echo "held: no agent can be started from here yet, because this session cannot run a build's commands"
  echo "waits: This round's work needs a session that can run commands; it starts from the next one that can"
  echo "detail: the probe could not run ${1#denied }; nothing was claimed and nothing was set In progress"
}

# hold_no_commands GOALS ACCESS
# GOALS are approved goal lines; ACCESS is commands_access_report's output. With access fine the goals print
# unchanged. Otherwise every goal whose agent builds (dispatch, start-next, start-now) is dropped and one "held:"
# line takes its place. Goals whose whole step is git plumbing (merge-main, fix) still go.
hold_no_commands() {
  case "$2" in ok*|'') printf '%s\n' "$1"; return 0 ;; esac
  hnc_why=$(printf '%s\n' "$2" | sed -n 's/^held: //p' | head -n 1)
  printf '%s\n' "$1" | awk -v why="$hnc_why" '
    /^(dispatch|start-next|start-now) / { held++; next }
    NF > 0 { print }
    END { if (held) print "held: " held " goal(s) not started, " why }'
}

# hold_no_commands_for_builds GOALS HERE
# The approval's one call: when a goal builds (dispatch, start-next, start-now), probe the session once (HERE's
# commands-access.sh) and hold those goals if it cannot run a build's commands; nothing is probed otherwise.
hold_no_commands_for_builds() {
  if printf '%s\n' "$1" | grep -qE '^(dispatch|start-next|start-now) '; then
    hold_no_commands "$1" "$(sh "$2/commands-access.sh")"
  else
    printf '%s\n' "$1"
  fi
}
