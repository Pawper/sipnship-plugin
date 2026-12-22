#!/bin/sh
# Fail when a change leaves two numbered files with the same number, or
# adds a task with a running number instead of an issue number.
#
# Usage: sh scripts/ci/numbering-check.sh BASE HEAD
#
# Numbered kinds come from .claude/numbering.txt ("KIND GLOB"). Task files
# come from scripts/ci/task-files.txt, one path per line; empty means no
# task-file check. Runs in CI on every pull request, so a batch that
# merged two pull requests which each took 0022 fails before it reaches main.
# The work is one Node program (numbering-check.mjs); the shell it replaced is
# kept as numbering-check-shell.sh and runs when node is not on the machine.
here=$(dirname "$0")
rules_lib="$here/rules-lib.sh"
if [ -f "$rules_lib" ]; then . "$rules_lib"; if rule_skip numbering; then exit 0; fi; fi
if [ -f "$here/numbering-check.mjs" ] && command -v node >/dev/null 2>&1; then
  exec node "$here/numbering-check.mjs" "$@"
fi
exec sh "$here/numbering-check-shell.sh" "$@"
