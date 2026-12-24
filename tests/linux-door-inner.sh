#!/bin/sh
# The half of tests/linux-door.sh that runs inside the machine's Linux. It never
# is run by hand: the door starts it with the folder it was given as the
# working folder. Needs only sh, tar, git and mktemp, which the door checked.
#
#   sh inner.sh TAR NAMES PLUGIN_DIR
#
#   TAR         the working tree as a tar file, beside this script
#   NAMES       a file with a line "N NAME" for each block, N the number its result is framed with
#   PLUGIN_DIR  where the plugin sits in the tree ("." when it is the root)
#
# The copy lives in a folder of its own under the machine's temp folder and is
# removed when this ends, however it ends. Each block's output is framed:
#   @@door-begin N
#   ...the block's own output...
#   @@door-end N EXITCODE

here=$(pwd)
tar_file=$here/$1
names_file=$here/$2
plugin_dir=$3
[ ! -f "$here/path.sh" ] || . "$here/path.sh" # the same Node the look found
runner=sh
command -v bash >/dev/null 2>&1 && runner=bash

d=$(mktemp -d) || exit 97
trap 'cd /; rm -rf "$d"' EXIT
trap 'exit 130' INT TERM HUP
cd "$d" || exit 97
tar -x -f "$tar_file" || exit 97
# Some blocks read the tree as a repository: give the copy one, in its own folder.
git init -q . >/dev/null 2>&1 || exit 97
git add -A >/dev/null 2>&1
git -c user.name=door -c user.email=door@example.invalid commit -q -m "the working tree, copied" >/dev/null 2>&1

n=0
while IFS= read -r line || [ -n "$line" ]; do
  n=${line%% *}; name=${line#* }
  [ -n "$name" ] || continue

  printf '@@door-begin %s\n' "$n"
  case "$name" in
    # "!COMMAND": one script of the working tree, run from the tree's root (the quick checks before a push).
    '!'*) ( cd "$d" && SIPNSHIP_TEST_PLACE=usual timeout -k 5 600 sh -c "${name#!}" ) 2>&1 ;;
    *) ( cd "$d/$plugin_dir" && SIPNSHIP_TEST_PLACE=usual timeout -k 5 600 "$runner" tests/run.sh --block "$name" ) 2>&1 ;;
  esac
  rc=$?
  printf '\n@@door-end %s %s\n' "$n" "$rc"
done < "$names_file"
