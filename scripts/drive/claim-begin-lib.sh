#!/bin/sh
# A claim's one seat (#5565). Sourced by claim.sh.

# claim_begin SCRIPT ISSUE TOKEN FIXPR: "begin TOKEN" is the check, then the claim's one seat: a file in the
# repository's own git folder, which every worktree shares and which only one caller can make (lock_take, in
# hooks/scripts/lock-lib.sh, sourced by claim.sh; never mkdir). Two agents given one token both passed the check,
# since each read the claim as its own. A seat left as a folder by an earlier version still counts as taken.
claim_begin() {
  [ -n "$3" ] || { echo "usage: claim.sh ISSUE begin TOKEN [fix PR]" >&2; return 2; }
  bg_out=$(sh "$1" "$2" check "$3" ${4:+fix "$4"}) || { printf '%s\n' "$bg_out"; return 1; }
  bg_dir=$(git rev-parse --git-common-dir 2>/dev/null)/sipnship-begun
  bg_seat=$bg_dir/$2-$(printf '%s' "$3" | tr -c 'A-Za-z0-9._-' '_')
  if mkdir -p "$bg_dir" 2>/dev/null && ! lock_take "$bg_seat" && [ -e "$bg_seat" ]; then
    echo "taken: an agent already began on it with this claim, so a second one would build the same work twice"; return 1
  fi
  printf '%s\n' "$bg_out"
}
