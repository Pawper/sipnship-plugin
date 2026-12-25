#!/bin/sh
# Can an agent started from here run a build's commands? The drive runs this before it claims a unit or publishes a
# round as started (#5347). It prints "ok", or "held:", "waits:" and "detail:" lines (commands-access-lib.sh). It
# runs the kinds of command a build needs, bounded, and changes nothing. COMMANDS_ACCESS_CHECK=off prints ok
# without probing; it also makes one bounded read-only signed call to the remote (push_probe), so a push that cannot
# sign in holds the drive before any agent starts (#5855); COMMANDS_ACCESS_PUSH=off skips that call; COMMANDS_ACCESS_PROBE="cmd;cmd" names other commands to run (the plugin's own tests).
#
# Usage, from the project root: sh "$CLAUDE_PLUGIN_ROOT/scripts/drive/commands-access.sh"
here=$(dirname "$0")
[ -f "$here/../../templates/scripts/ci/git-bounded-lib.sh" ] && . "$here/../../templates/scripts/ci/git-bounded-lib.sh"
. "$here/commands-access-lib.sh"
if [ "${COMMANDS_ACCESS_CHECK:-}" = off ]; then echo ok; exit 0; fi
secs=${COMMANDS_ACCESS_SECONDS:-20}
if [ -n "${COMMANDS_ACCESS_PROBE:-}" ]; then
  r=$(IFS=';'; set -f; commands_probe "$secs" $COMMANDS_ACCESS_PROBE)
  [ "$r" = ok ] && [ "${COMMANDS_ACCESS_PUSH:-}" != off ] && r=$(push_probe "$secs")
  commands_access_report "$r"
  exit 0
fi
# The package install and the one-file test command both run through node's launchers; the rest is git and sh.
r=$(commands_probe "$secs" 'node --version' 'npx --version' 'git --version')
[ "$r" = ok ] && [ "${COMMANDS_ACCESS_PUSH:-}" != off ] && r=$(push_probe "$secs")
commands_access_report "$r"
