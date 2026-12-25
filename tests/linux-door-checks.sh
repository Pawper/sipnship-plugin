#!/bin/sh
# The quick checks before a push through the door to the machine's Linux (linux-door.sh); sourced by
# scripts/ci/checks-local.sh where the tree holds it. Also what gives the door's copy the repository's own history.

# door_history TOP DIR: leave in DIR what makes the copy the same repository: where its objects are (read there by the
# Linux, none copied), and its refs, its index, where HEAD stands and the settings a check's git reads.
door_history() {
  dh_common=$(cd "$1" && cd "$(git rev-parse --git-common-dir)" && { pwd -W 2>/dev/null || pwd; }) || return 1
  git -C "$1" for-each-ref --format='%(objectname) %(refname)' | sort -k 2 > "$2/refs" || return 1
  ( cd "$1" && cp "$(git rev-parse --git-path index)" "$2/index" ) || return 1
  if dh_head=$(git -C "$1" symbolic-ref -q HEAD); then dh_head="ref: $dh_head"
  else dh_head=$(git -C "$1" rev-parse HEAD) || return 1; fi
  printf '%s\n' "$dh_head" > "$2/head"
  printf '%s\n' "$dh_common" > "$2/common"
  git -C "$1" config --get core.autocrlf > "$2/autocrlf" || echo false > "$2/autocrlf"
  # An address that carries a name or a token stays here.
  git -C "$1" config --get remote.origin.url | grep -v '://[^/]*@' > "$2/origin" || :
}

# door_quote TEXT: TEXT as one quoted word of a shell, however many lines it has.
door_quote() { printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"; }

# checks_for_linux: whether this step is tried in the machine's Linux first. Not one that installs ("# In order:"), not
# the size check (it runs first and alone), and not one whose script reads installed packages: the copy has none, and a
# script that steps aside without them would pass there having checked nothing. Reads checks-local.sh's own variables.
checks_for_linux() {
  [ -n "$door" ] && [ "$ord" != 1 ] || return 1
  case "$cmds" in *hotspots-check.sh*) return 1 ;; esac
  for fl_f in $(printf '%s\n' "$cmds" | sed -n 's/^\(sh\|node\) \([^ ]*\).*$/\2/p'); do
    ! grep -v '^[[:space:]]*\(#\|//\)' "$fl_f" 2>/dev/null | grep -Eq 'node_modules|(^|[^A-Za-z0-9_-])npx([^A-Za-z0-9_-]|$)' || return 1
  done
  return 0
}

# checks_hold_for_linux: step n waits for the one trip to Linux instead of starting here.
checks_hold_for_linux() {
  printf '%s\n' "$name" > "$tmp/$n.name"; printf '%s' "$cmds" > "$tmp/$n.cmds"; echo "$nbody" > "$tmp/$n.nbody"
  linux_steps="$linux_steps $n"
}

# checks_in_linux: every held step in one trip to the machine's Linux (one copy of the tree), then here each step that
# did not pass there: no Linux, one that could not run, a difference of any kind. A pass there is the step's pass; this
# machine judges everything else, in its own words. The trip is bounded (CHECKS_LOCAL_LINUX_SECONDS, 90, and never more
# than a third of what the push can still wait).
checks_in_linux() {
  [ -n "$linux_steps" ] || return 0
  il_secs=${CHECKS_LOCAL_LINUX_SECONDS:-90}; il_room=$(( (hard - $(date +%s)) / 3 ))
  [ "$il_secs" -le "$il_room" ] || il_secs=$il_room
  il_dir=$tmp/linux; mkdir "$il_dir"
  if [ "$il_secs" -ge 10 ] && . "$door" && door_place >/dev/null && [ "${SIPNSHIP_DOOR_NODE:-no}" = yes ]; then
    for il_v in BASE CHECKS_HEAD SUITE_NO_ALONE SPEC_TEXT PR_TEXT PR_BODY; do
      eval "il_val=\${$il_v-}"; printf '%s=%s; export %s\n' "$il_v" "$(door_quote "$il_val")" "$il_v"
    done > "$il_dir/env.sh"
    il_count=0
    for il_i in $linux_steps; do
      il_cmd=$(awk 'NF { printf "%s{ %s; }", (k++ ? " && " : ""), $0 }' "$tmp/$il_i.cmds")
      [ "$(cat "$tmp/$il_i.nbody")" = 1 ] || il_cmd="unset SPEC_TEXT PR_TEXT PR_BODY; $il_cmd"
      printf '%s !%s\n' "$il_i" "$il_cmd" >> "$il_dir/names"; il_count=$((il_count + 1))
    done
    DOOR_INNER=$door_inner DOOR_HISTORY=yes DOOR_SECONDS=$il_secs door_try "$top" "$il_dir" "$il_count" || :
  fi
  il_passed=0
  for il_i in $linux_steps; do
    if [ "$(cat "$il_dir/$il_i.rc" 2>/dev/null)" = 0 ]; then
      cp "$il_dir/$il_i.log" "$tmp/$il_i.out"; cp "$il_dir/$il_i.secs" "$tmp/$il_i.secs" 2>/dev/null
      echo 0 > "$tmp/$il_i.rc"; il_passed=$((il_passed + 1))
    else
      nbody=$(cat "$tmp/$il_i.nbody"); date +%s > "$tmp/$il_i.t0"
      run_step "$il_i" "$(cat "$tmp/$il_i.name")" "$(cat "$tmp/$il_i.cmds")"
    fi
    [ "$(cat "$tmp/$il_i.nbody")" != 1 ] || : > "$tmp/$il_i.body"
  done
  [ "$il_passed" -eq 0 ] || printf '%s steps passed in the Linux on this machine.\n' "$il_passed"
  return 0
}
