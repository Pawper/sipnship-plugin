#!/bin/sh
# The system check: a change that adds a service, a key by name, a binding or a new place work runs
# says how the system changes: its spec declares a "System changes" list, or says
# "System: unchanged, <reason>" (the pull request body may carry that one line instead).
# Usage: SPEC_TEXT="..." sh scripts/ci/system-check.sh BASE HEAD
# The work is one Node program (system-check.mjs); with no node on the machine there is nothing
# it can read, so it says so and passes.
here=$(dirname "$0")
rules_lib="$here/rules-lib.sh"
if [ -f "$rules_lib" ]; then . "$rules_lib"; if rule_skip system-changes; then exit 0; fi; fi
if [ -f "$here/system-check.mjs" ] && command -v node >/dev/null 2>&1; then
  exec node "$here/system-check.mjs" "$@"
fi
echo "System check skipped: node is not on this machine."
exit 0
