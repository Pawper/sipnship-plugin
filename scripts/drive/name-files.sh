#!/bin/sh
# What the agent sent to name a held issue's files ends with (#3759): the files it found are written as
# the first line of the issue's own text, "Touches: PATH PATH", the one place the plan and the service
# read, so the next look places the issue; or, when it cannot tell, that is recorded instead. Either way
# the plan remembers it looked, until the issue changes, and proposes no second agent for it.
#
# Usage, from the project root:
#   sh "$CLAUDE_PLUGIN_ROOT/scripts/drive/name-files.sh" ISSUE PATH [PATH ...]   write the first line; REST only
#   sh "$CLAUDE_PLUGIN_ROOT/scripts/drive/name-files.sh" ISSUE --cannot-tell     leave the issue as it is and record that
# A path has a slash or an extension (a folder ends in a slash). Needs gh signed in.
here=$(dirname "$0")
. "$here/bundle-lib.sh"; . "$here/guess-lib.sh"; . "$here/name-files-lib.sh"
usage() { echo "usage: name-files.sh ISSUE PATH [PATH ...] | name-files.sh ISSUE --cannot-tell" >&2; exit 1; }
case "${1:-}" in ''|*[!0-9]*) usage ;; esac
issue=$1; shift
[ $# -gt 0 ] || usage
command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1 || { echo "gh is not available or not signed in" >&2; exit 1; }
if [ "$1" = "--cannot-tell" ]; then
  sh "$here/goal-seen.sh" name-files-stuck "$issue"
  exit $?
fi
paths="$*"
[ -n "$(listed_files "Touches: $paths")" ] || { echo "no path in \"$paths\": a path has a slash or a file extension, and a folder ends in a slash" >&2; exit 1; }
body=$(gh api "repos/{owner}/{repo}/issues/$issue" --jq '.body // ""' 2>/dev/null) || { echo "could not read issue $issue" >&2; exit 1; }
mkdir -p .scratch/drive
touches_first_line "$body" "$paths" > ".scratch/drive/name-files-$issue.md"
gh api -X PATCH "repos/{owner}/{repo}/issues/$issue" -F "body=@.scratch/drive/name-files-$issue.md" >/dev/null || { echo "could not write the first line of issue $issue" >&2; exit 1; }
echo "issue $issue now names its files on its first line: $paths"
sh "$here/goal-seen.sh" name-files-wide "$issue"  # placed by the new first line; if the hold stays, the files named were still too wide, and the plan says that, not that an agent is at work
