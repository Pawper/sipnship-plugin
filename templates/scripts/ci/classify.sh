#!/bin/sh
# Print the change classes for a set of paths, space separated.
# Usage: git diff --name-only BASE HEAD | sh scripts/ci/classify.sh
#    or: sh scripts/ci/classify.sh BASE HEAD
here=$(dirname "$0")
. "$here/lib.sh"

if [ $# -ge 2 ]; then
  # A diff that cannot be read fails here, never reads as a change that
  # touched nothing: an empty list would run no test part at all.
  paths=$(git diff --name-only "$1" "$2") || { echo "classify: the change $1..$2 could not be read (git diff failed)." >&2; exit 1; }
else
  paths=$(cat)
fi
classify_paths "$paths" "$(cat "$here/classes.txt")"
echo
