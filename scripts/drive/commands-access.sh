#!/bin/sh
# Can an agent started from here run a build's commands? The drive runs this before it claims a unit or publishes a
# round as started (#5347). It prints "ok", or "held:", "waits:" and "detail:" lines (commands-access-lib.sh). It
# runs the kinds of command a build needs, bounded, and changes nothing. COMMANDS_ACCESS_CHECK=off prints ok
# without probing; it also makes one bounded read-only signed call to the remote (push_probe), so a push that cannot
# sign in holds the drive before any agent starts (#5855); COMMANDS_ACCESS_PUSH=off skips that call; COMMANDS_ACCESS_PROBE="cmd;cmd" names other commands to run (the plugin's own tests).
#
# The probe runs in the planning session, so it also reads what agents of this kind of session were refused (#6148).
#
# Usage, from the project root: sh "$CLAUDE_PLUGIN_ROOT/scripts/drive/commands-access.sh"
#   ... merge            only: may an agent whose step is a claim and a merge be started here? "ok" or the held lines
#   ... agents           what is known of this kind of session's agents: "ok", "build", "merge" or "unknown"
#   ... record ok|WHY    keep what a probe agent could run ("ok"), or what an agent said it was refused
here=$(dirname "$0")
[ -f "$here/../../templates/scripts/ci/git-bounded-lib.sh" ] && . "$here/../../templates/scripts/ci/git-bounded-lib.sh"
. "$here/commands-access-lib.sh"
case "${1:-}" in
  agents) commands_agents_state; exit 0 ;;
  record)
    if [ "${2:-}" = ok ]; then commands_record ok; echo recorded; exit 0; fi
    scope=$(commands_refused_scope "${2:-}")
    [ -n "$scope" ] || { echo "not recorded: the reason names no refused command"; exit 1; }
    commands_record "$scope"; echo recorded; exit 0 ;;
esac
if [ "${COMMANDS_ACCESS_CHECK:-}" = off ]; then echo ok; exit 0; fi
need=build; [ "${1:-}" != merge ] || need=merge
if commands_agents_held "$need"; then commands_access_report "denied agents"; exit 0; fi
[ "$need" = build ] || { echo ok; exit 0; }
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
