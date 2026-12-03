#!/bin/sh
# The mock check: a pull request that changes a UI file mapped in
# scripts/ci/mocks.txt changes its mock too (either file of a light and
# dark pair, or its generator), or says why not in its body, written
# exactly so: "Mock: unchanged, <reason>" (read from SPEC_TEXT or PR_TEXT).
# A new UI file in a mapped folder that no line names fails until a line
# maps it or an "unmocked PATH" line declares it.
# Usage: SPEC_TEXT="..." sh scripts/ci/mock-check.sh BASE HEAD
#    or: sh scripts/ci/mock-check.sh --stale   (screens whose mock is older
#        than their UI by more than stale-after commits; the brief reads it)
# The work is one Node program (mock-check.mjs); the shell it replaced is kept
# as mock-check-shell.sh and runs when node is not on the machine.
here=$(dirname "$0")
rules_lib="$here/rules-lib.sh"
if [ -f "$rules_lib" ]; then . "$rules_lib"; if [ "${1:-}" != --stale ] && rule_skip screen-mock; then exit 0; fi; fi
if [ -f "$here/mock-check.mjs" ] && command -v node >/dev/null 2>&1; then
  exec node "$here/mock-check.mjs" "$@"
fi
exec sh "$here/mock-check-shell.sh" "$@"
