#!/bin/sh
# A change that must land alone, and the rest of its round (#2868). Sourced
# by scripts/ci/merge-queue.sh; functions only.
#
# A change whose own diff moves a workflow's runs-on line lands alone
# (runs_on_blocks, queue/choose.sh). In a round of several it used to be
# refused from the batch and left for a drain in which it was the only green
# one. Now, when its classes and the rest's do not meet, it goes first, alone,
# and the rest go straight after it in the same round:
#   - landed at once (the usual case), the rest are built on top of it;
#   - sent through its checks again (main was red, or the classes policy),
#     the rest do not wait for that run: they move main only outside its
#     classes, so its run still counts when it lands later.
# serial_one decides its landing afresh either way, so the split only orders
# the round; it never lets an untested pair onto main. When the classes meet,
# the round is left as it was and the batch refuses it as before.

# lone_split ROWS FREE: ROWS one pick a line, "number<TAB>lone<TAB>classes",
# lone "yes" or "no", classes separated by spaces; FREE the rerun-free
# classes. Prints "alone N" then "rest N N..." when the first lone change goes
# ahead of the rest, and nothing when the round stays as it was: no lone
# change, nothing else to land, or its classes meet the rest's. Another lone
# change is left for a later round, as the batch would refuse it. Pure.
lone_split() {
  ls_rows=$(printf '%s\n' "$1" | tr -d '\r' | sed '/^$/d')
  ls_lone=$(printf '%s\n' "$ls_rows" | awk -F'\t' '$2 == "yes" { print $1; exit }')
  [ -n "$ls_lone" ] || return 0
  ls_rest=$(printf '%s\n' "$ls_rows" | awk -F'\t' '$2 != "yes" && $1 != "" { printf "%s ", $1 }' | sed 's/ $//')
  [ -n "$ls_rest" ] || return 0
  ls_lc=$(printf '%s\n' "$ls_rows" | awk -F'\t' -v l="$ls_lone" '$1 == l { print $3; exit }')
  ls_rc=$(printf '%s\n' "$ls_rows" | awk -F'\t' '$2 != "yes" { printf "%s ", $3 }')
  [ "$(needs_rerun "$ls_lc" "$ls_rc" "$2")" = no ] || return 0
  printf 'alone %s\nrest %s\n' "$ls_lone" "$ls_rest"
}

# lone_split_said ALONE REST: the drain's line for a round split this way.
lone_split_said() {
  lss_n=$(printf '%s\n' $2 | sed '/^$/d' | wc -l | tr -d ' ')
  lss_rest=$(printf '#%s ' $2 | sed 's/ $//')
  if [ "$lss_n" = 1 ]; then lss_who="$lss_rest goes"; else lss_who="the other $lss_n ($lss_rest) go"; fi
  printf '#%s changes which machines a build asks for, so it lands alone first; %s straight after it, without waiting for its checks, since they touch different parts.\n' "$1" "$lss_who"
}

# lone_rows PICK: lone_split's rows for the round's pick, read from git (the
# heads fetched as refs/queue/pr-N, as the batch and serial_one do). Nothing
# when main cannot be fetched, so the round goes on as it was.
lone_rows() {
  fetch_base >/dev/null 2>&1 || return 0
  for lr_pr in $1; do
    lr_head=$(fetch_pr_head "$lr_pr" 2>/dev/null) || { printf '%s\tno\t\n' "$lr_pr"; continue; }
    lr_mb=$(gitb merge-base "origin/$base" "$lr_head" 2>/dev/null)
    lr_cls=$(classify_paths "$(gitb diff --name-only "$lr_mb" "$lr_head" 2>/dev/null)" "$rules" | tr '\n' ' ' | sed 's/ *$//')
    lr_lone=no; [ -z "$(runs_on_blocks "$lr_pr")" ] || lr_lone=yes
    printf '%s\t%s\t%s\n' "$lr_pr" "$lr_lone" "$lr_cls"
  done
}

# round_land N PICK: land the round's pick, as a batch when two or more, else
# serially; a lone change whose classes stay clear of the rest's goes first,
# alone, and the rest straight after it. Sets round_out to what was said.
round_land() {
  rl_split=""
  [ "$1" -lt 2 ] || rl_split=$(lone_split "$(lone_rows "$2")" "$(rerun_free_classes "$rules")")
  if [ -z "$rl_split" ]; then
    if [ "$1" -ge 2 ]; then round_out=$(sh "$0" --batch --base "$base" $2 2>&1 | tee -a "$log_file") || true; else round_out=$(sh "$0" --serial --base "$base" $2 2>&1 | tee -a "$log_file") || true; fi
    return 0
  fi
  rl_alone=$(printf '%s\n' "$rl_split" | sed -n 's/^alone //p'); rl_rest=$(printf '%s\n' "$rl_split" | sed -n 's/^rest //p')
  say "round ${round:-1}: $(lone_split_said "$rl_alone" "$rl_rest")"
  rl_a=$(sh "$0" --serial --base "$base" --because must-land-alone "$rl_alone" 2>&1 | tee -a "$log_file") || true
  if [ "$(printf '%s\n' $rl_rest | grep -c .)" -ge 2 ]; then rl_b=$(sh "$0" --batch --base "$base" $rl_rest 2>&1 | tee -a "$log_file") || true; else rl_b=$(sh "$0" --serial --base "$base" $rl_rest 2>&1 | tee -a "$log_file") || true; fi
  round_out=$(printf '%s\n%s\n' "$rl_a" "$rl_b")
}
