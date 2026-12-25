#!/bin/sh
# Hands an instruction from the dashboard to the coordinator session, as that turn's own added words
# (specs/040-instructions). At a prompt: the plugin gives the session the instructions this machine already
# picked up (console/instructions.js), marked with who sent them and when, once each, and only to the session
# in the project's main folder, so two sessions never both get one. The words go from a file to the session as
# JSON, never through this script's arguments or a shell.
#
# Only when this machine holds a repository token and has node. Prints nothing otherwise; always exits 0.
sn_home="${SIPNSHIP_HOME:-$HOME/.sipnship}"
[ -f "$sn_home/tokens.json" ] || exit 0
command -v node >/dev/null 2>&1 || exit 0
here=$(dirname "$0")
node "$here/../../console/cli.js" instruction hand 2>/dev/null
exit 0
