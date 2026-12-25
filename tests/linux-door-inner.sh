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
if [ -f "$here/common" ]; then
  # The repository itself (door_history): its objects are read where they are.
  common=$(cat "$here/common")
  case "$common" in [A-Za-z]:*) common=$(wslpath -u "$common") ;; esac
  [ -d "$common/objects" ] || exit 97
  printf '%s\n' "$common/objects" > .git/objects/info/alternates
  cp "$here/refs" .git/packed-refs && cp "$here/index" .git/index && cp "$here/head" .git/HEAD || exit 97
  git config core.filemode false
  git config core.autocrlf "$(cat "$here/autocrlf")"
  [ ! -s "$here/origin" ] || git config remote.origin.url "$(cat "$here/origin")"
  git rev-parse -q --verify HEAD >/dev/null || exit 97
  # A tool that may be missing here, or would reach out from here: a script that calls one has not been checked.
  mkdir "$d.tools" || exit 97
  trap 'cd /; rm -rf "$d" "$d.tools"' EXIT
  for t in gh curl npm npx pnpm corepack; do
    printf '#!/bin/sh\n: > "$DOOR_MARK"\nexit 127\n' > "$d.tools/$t"
  done
  chmod +x "$d.tools"/*
else
  git add -A >/dev/null 2>&1
  git -c user.name=door -c user.email=door@example.invalid commit -q -m "the working tree, copied" >/dev/null 2>&1
fi

n=0
while IFS= read -r line || [ -n "$line" ]; do
  n=${line%% *}; name=${line#* }
  [ -n "$name" ] || continue

  printf '@@door-begin %s\n' "$n"
  t0=$(date +%s)
  DOOR_MARK=$d.tools/used.$n
  case "$name" in
    # "!COMMAND": one script of the working tree, run from the tree's root (the quick checks before a push).
    '!'*) ( cd "$d" && { [ ! -d "$d.tools" ] || { PATH=$d.tools:$PATH; export PATH DOOR_MARK; }; } &&
             { [ ! -f "$here/env.sh" ] || . "$here/env.sh"; } && SIPNSHIP_TEST_PLACE=usual timeout -k 5 600 sh -c "${name#!}" ) </dev/null 2>&1 ;;
    *) ( cd "$d/$plugin_dir" && SIPNSHIP_TEST_PLACE=usual timeout -k 5 600 "$runner" tests/run.sh --block "$name" ) 2>&1 ;;
  esac
  rc=$?
  [ ! -f "$DOOR_MARK" ] || rc=98
  printf '\n@@door-end %s %s %s\n' "$n" "$rc" "$(( $(date +%s) - t0 ))"
done < "$names_file"
