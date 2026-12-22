#!/bin/sh
# Can an agent started from here run a build's commands? The drive runs this before it claims a unit or publishes a
# round as started (#5347). It prints "ok", or "held:", "waits:" and "detail:" lines (commands-access-lib.sh). It
# runs the kinds of command a build needs, bounded, and changes nothing. COMMANDS_ACCESS_CHECK=off prints ok
# without probing; COMMANDS_ACCESS_PROBE="cmd;cmd" names other commands to run (the plugin's own tests).
#
# Usage, from the project root: sh "$CLAUDE_PLUGIN_ROOT/scripts/drive/commands-access.sh"
here=$(dirname "$0")
. "$here/commands-access-lib.sh"
if [ "${COMMANDS_ACCESS_CHECK:-}" = off ]; then echo ok; exit 0; fi
secs=${COMMANDS_ACCESS_SECONDS:-20}
if [ -n "${COMMANDS_ACCESS_PROBE:-}" ]; then
  commands_access_report "$(IFS=';'; set -f; commands_probe "$secs" $COMMANDS_ACCESS_PROBE)"
  exit 0
fi
# The package install and the one-file test command both run through node's launchers; the rest is git and sh.
commands_access_report "$(commands_probe "$secs" 'node --version' 'npx --version' 'git --version')"
