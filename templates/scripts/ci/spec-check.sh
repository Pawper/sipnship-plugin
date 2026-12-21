#!/bin/sh
# Fail when a change touches a source root (src/ by default; one folder per
# line in scripts/ci/spec-roots.txt) without belonging to a spec: the pull
# request names its spec ("Spec: specs/<feature>" in the body, read from
# SPEC_TEXT) or changes a feature folder under specs/. Warn when it touches
# more than one spec folder. The spec is written before building; a pull
# request names it, and touches it only when the design changes.
# Usage: git diff --name-only BASE HEAD | SPEC_TEXT="..." sh scripts/ci/spec-check.sh
#    or: SPEC_TEXT="..." sh scripts/ci/spec-check.sh BASE HEAD
# The work is one Node program (spec-check.mjs); the shell it replaced is kept
# as spec-check-shell.sh and runs when node is not on the machine.
here=$(dirname "$0")
rules_lib="$here/rules-lib.sh"
if [ -f "$rules_lib" ]; then . "$rules_lib"; if rule_skip spec; then exit 0; fi; fi
if [ -f "$here/spec-check.mjs" ] && command -v node >/dev/null 2>&1; then
  exec node "$here/spec-check.mjs" "$@"
fi
exec sh "$here/spec-check-shell.sh" "$@"
