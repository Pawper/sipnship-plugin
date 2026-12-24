#!/bin/sh
# The design check, in one CI step: the generated design files are current,
# no UI file gained a literal colour, size or font, and every screen pair
# the change touches references the same type roles on both platforms (the
# rules and config files are written out in design-check-shell.sh).
# Usage: sh scripts/ci/design-check.sh BASE HEAD      (CI; SPEC_TEXT or
#        PR_TEXT holds the pull request title and body)
#    or: sh scripts/ci/design-check.sh                (the working tree
#        against origin/main, by hand)
# The work is one Node program (design-check.mjs); the shell it replaced is
# kept as design-check-shell.sh and runs when node is not on the machine.
here=$(dirname "$0")
rules_lib="$here/rules-lib.sh"
if [ -f "$rules_lib" ]; then . "$rules_lib"; if rule_skip design; then exit 0; fi; fi
if [ -f "$here/design-check.mjs" ] && command -v node >/dev/null 2>&1; then
  exec node "$here/design-check.mjs" "$@"
fi
exec sh "$here/design-check-shell.sh" "$@"
