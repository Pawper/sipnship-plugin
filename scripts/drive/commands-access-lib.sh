#!/bin/sh
# Helpers for the drive's check that an agent it starts can run a build's commands (specs/025-drive-wake, #5347).
# A tick woken under a session whose permissions refuse the package install and the test runners would claim a
# unit, set it In progress, publish the round as started and start an agent that can build nothing. The probe
# runs the same kinds of command by script before anything is claimed. Everything here is pure except
# commands_probe, which runs the commands it is given.
# git_bounded comes from git-bounded-lib.sh; this stands in when only this file is sourced.
type git_bounded >/dev/null 2>&1 || git_bounded() { gb_s=$1; shift; if command -v timeout >/dev/null 2>&1; then GIT_TERMINAL_PROMPT=0 GCM_INTERACTIVE=never timeout -k 5 "$gb_s" git "$@"; else GIT_TERMINAL_PROMPT=0 GCM_INTERACTIVE=never git "$@"; fi; }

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

# push_probe SECONDS
# Can a push sign in? Makes one bounded, read-only call to the remote with git itself, from the current checkout
# (COMMANDS_ACCESS_REMOTE names the remote, default origin; no prompt is ever shown). Prints "ok", or "denied push",
# or "denied push-header" when the checkout also holds a stored sign-in header (only its presence is looked at, the
# value is never read out). A checkout with no remote is ok: there is nothing to sign in to.
push_probe() {
  pp_secs=$1; pp_remote=${COMMANDS_ACCESS_REMOTE:-origin}
  git remote get-url "$pp_remote" >/dev/null 2>&1 || { echo ok; return 0; }
  git_bounded "$pp_secs" ls-remote --exit-code "$pp_remote" HEAD >/dev/null 2>&1
  pp_rc=$?
  # 2 is "no such ref": the remote answered and signed us in.
  case $pp_rc in 0|2) echo ok; return 0 ;; esac
  if git config --get-regexp 'extraheader' >/dev/null 2>&1; then echo "denied push-header"; else echo "denied push"; fi
}

# commands_access_report PROBE
# PROBE is commands_probe's answer. Prints "ok" or, when denied, "held:" (the approval's line, plain words), "waits:"
# (the Work tab's line) and "detail:" (the secondary line naming the command that was refused).
commands_access_report() {
  case "$1" in ok*|'') echo ok; return 0 ;; esac
  case "$1" in
    "denied push-header")
      echo "held: no agent can be started from here yet, because pushes are being refused on this computer"
      echo "waits: This round's work waits: pushes are refused on this computer, because the sign-in stored in this folder's Git settings no longer works"
      echo "detail: the remote refused a read-only call while a stored sign-in header is set in this folder's Git settings (its value is not shown); nothing was claimed and nothing was set In progress"
      return 0 ;;
    "denied push")
      echo "held: no agent can be started from here yet, because pushes are being refused on this computer"
      echo "waits: This round's work waits: pushes are refused on this computer, so a build could not be sent back"
      echo "detail: the remote refused a read-only signed call; nothing was claimed and nothing was set In progress"
      return 0 ;;
  esac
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
