#!/bin/sh
# Fail when a pull request does not close an issue, names a leftover that is
# not an open issue, or names one that only repeats what it closes: one change
# closes its issue (the rules are written out in closes-check-shell.sh).
# Usage: PR_BODY="..." sh scripts/ci/closes-check.sh
# The work is one Node program (closes-check.mjs); the shell it replaced is
# kept as closes-check-shell.sh and runs when node is not on the machine.
here=$(dirname "$0")
rules_lib="$here/rules-lib.sh"
if [ -f "$rules_lib" ]; then . "$rules_lib"; if rule_skip one-change-closes-its-issue; then exit 0; fi; fi
if [ -f "$here/closes-check.mjs" ] && command -v node >/dev/null 2>&1; then
  exec node "$here/closes-check.mjs"
fi
exec sh "$here/closes-check-shell.sh"
