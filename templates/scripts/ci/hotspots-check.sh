#!/bin/sh
# Fail when a pull request grows a source file past its size limit, and warn
# (as a comment on the pull request) when a file nears the limit or when
# two or more other open pull requests edit a file this one edits. The
# limits and the shrink-only list are scripts/ci/hotspots.txt; without the
# file this check always passes.
# Usage: sh scripts/ci/hotspots-check.sh BASE HEAD [PR_NUMBER]
# The comment is posted only inside GitHub Actions; run by hand it reads and posts nothing.
# HOTSPOTS_OTHERS names a file of "NUMBER<TAB>PATH" lines standing in for
# the other open pull requests (the tests use it); otherwise they are read
# over REST when a pull request number is given and gh is there.
# The work is one Node program (hotspots-check.mjs); the shell it replaced is
# kept as hotspots-check-shell.sh and runs when node is not on the machine.
here=$(dirname "$0")
rules_lib="$here/rules-lib.sh"
if [ -f "$rules_lib" ]; then . "$rules_lib"; if rule_skip small-files; then exit 0; fi; fi
if [ -f "$here/hotspots-check.mjs" ] && command -v node >/dev/null 2>&1; then
  exec node "$here/hotspots-check.mjs" "$@"
fi
exec sh "$here/hotspots-check-shell.sh" "$@"
