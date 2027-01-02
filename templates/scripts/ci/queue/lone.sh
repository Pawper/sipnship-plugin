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

# lone_split ROWS FREE [ASKED]: ROWS one pick a line, "number<TAB>lone<TAB>classes",
# lone "yes" or "no", classes separated by spaces; FREE the rerun-free
# classes. Prints "alone N" then "rest N N..." when the first lone change goes
# ahead of the rest, with "after" as a third line when its classes meet the
# rest's (the rest then wait for the next pass), and nothing when no change in
# the round is lone. A lone change always goes first, alone, before any batch
# is built (#5063): it used to stay in the batch, which refused it, when the
# classes met, and never got its turn while anything else was green. "rest"
# is empty when nothing else is left. Another lone change is left for a later
# pass, as the batch would refuse it. ASKED are the changes asked to land next: when the first of the pick is one of
# them and is not lone, it keeps its place and every lone change waits a pass, "wait N..." and "rest N..." (#7464). Pure.
lone_split() {
  ls_rows=$(printf '%s\n' "$1" | tr -d '\r' | sed '/^$/d')
  ls_lone=$(printf '%s\n' "$ls_rows" | awk -F'\t' '$2 == "yes" { print $1; exit }')
  [ -n "$ls_lone" ] || return 0
  ls_rest=$(printf '%s\n' "$ls_rows" | awk -F'\t' '$2 != "yes" && $1 != "" { printf "%s ", $1 }' | sed 's/ $//')
  ls_first=$(printf '%s\n' "$ls_rows" | awk -F'\t' 'NR == 1 && $2 != "yes" { print $1 }')
  case " $(printf '%s ' ${3:-}) " in *" ${ls_first:-none} "*)
    printf 'wait %s\nrest %s\n' "$(printf '%s\n' "$ls_rows" | awk -F'\t' '$2 == "yes" { printf "%s ", $1 }' | sed 's/ $//')" "$ls_rest"; return 0 ;;
  esac
  ls_lc=$(printf '%s\n' "$ls_rows" | awk -F'\t' -v l="$ls_lone" '$1 == l { print $3; exit }')
  ls_rc=$(printf '%s\n' "$ls_rows" | awk -F'\t' '$2 != "yes" { printf "%s ", $3 }')
  printf 'alone %s\nrest %s\n' "$ls_lone" "$ls_rest"
  # When the rest's classes meet the lone change's, they wait for the next pass: its run may still be asked for.
  if [ -n "$ls_rest" ] && [ "$(needs_rerun "$ls_lc" "$ls_rc" "$2")" != no ]; then printf 'after\n'; fi
}

# lone_split_said ALONE REST [AFTER]: the drain's line for a round split this way.
lone_split_said() {
  lss_n=$(printf '%s\n' $2 | sed '/^$/d' | wc -l | tr -d ' ')
  lss_rest=$(printf '#%s ' $2 | sed 's/ $//')
  if [ "$lss_n" = 0 ]; then printf '#%s changes which machines a build asks for, so it lands alone.\n' "$1"; return 0; fi
  if [ "$lss_n" = 1 ]; then lss_who="$lss_rest goes"; else lss_who="the other $lss_n ($lss_rest) go"; fi
  if [ -n "${3:-}" ]; then
    printf '#%s changes which machines a build asks for, so it lands alone first; %s in the next pass, since they touch the same parts and must not move main under its checks.\n' "$1" "$lss_who"
  else
    printf '#%s changes which machines a build asks for, so it lands alone first; %s straight after it, without waiting for its checks, since they touch different parts.\n' "$1" "$lss_who"
  fi
}

# lone_asked: the changes asked to land next, in the order asked (queue/rush-levels.sh); none where there are no requests.
lone_asked() { ! command -v rush_asked >/dev/null 2>&1 || rush_asked land-next; }

# lone_waits_said WAITING ASKED: the drain's line for each lone change that waits a pass for one asked to land next.
lone_waits_said() {
  for lws_pr in $1; do printf '#%s changes which machines a build asks for, so it lands on its own; it waits one pass, since #%s was asked to land next.\n' "$lws_pr" "$2"; done
}

# alone_refused PRS WT: the changes among PRS (two or more) that a batch refuses
# because each must land alone, as " N N", for the batch's pairing to leave out (#5063).
alone_refused() {
  [ "$(printf '%s\n' $1 | grep -c .)" -gt 1 ] || return 0
  for ar_pr in $1; do [ -z "$(runs_on_blocks "$ar_pr" "$2")" ] || printf ' %s' "$ar_pr"; done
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
  rl_hold=$(shared_hold "$2")
  if [ -n "$rl_hold" ]; then
    # A change to shared code that shares a file with an earlier member waits for the next batch (queue/shared-batch.sh).
    rl_keep=$(printf '%s\n' $2 | grep -vxF "$(printf '%s\n' $rl_hold)" | tr '\n' ' '); rl_keep=${rl_keep% }
    rl_said=$(for rl_h in $rl_hold; do shared_hold_said "$rl_h"; printf '%s\n' "$rl_h" >> "$flaky_dir/untried" 2>/dev/null || true; done)
    say "round ${round:-1}: $(printf '%s' "$rl_said" | tr '\n' ' ')"
    round_land_now "$(printf '%s\n' $rl_keep | grep -c .)" "$rl_keep"
    round_out=$(printf '%s\n%s\n' "$round_out" "$rl_said")
    return 0
  fi
  round_land_now "$@"
}

# round_land_now N PICK: round_land for the pick that goes ahead.
round_land_now() {
  rl_split=""; : > "$flaky_dir/child.status" 2>/dev/null || true
  [ "$1" -lt 2 ] || rl_split=$(lone_split "$(lone_rows "$2")" "$(rerun_free_classes "$rules")" "$(lone_asked)")
  rl_wait=$(printf '%s\n' "$rl_split" | sed -n 's/^wait //p'); rl_said=""
  if [ -n "$rl_wait" ]; then # what is left holds no lone change: it lands as any round does
    rl_rest=$(printf '%s\n' "$rl_split" | sed -n 's/^rest //p'); rl_said=$(lone_waits_said "$rl_wait" "${rl_rest%% *}")
    say "round ${round:-1}: $(printf '%s' "$rl_said" | tr '\n' ' ')"
    printf '%s\n' $rl_wait >> "$flaky_dir/untried" 2>/dev/null || true
    set -- "$(printf '%s\n' $rl_rest | grep -c .)" "$rl_rest"; rl_split=""
  fi
  if [ -z "$rl_split" ]; then
    if [ "$1" -ge 2 ] || { command -v pressed_release_owed >/dev/null 2>&1 && pressed_release_owed "$2" >/dev/null; }; then round_out=$(land_child --batch --base "$base" $2) || true; else round_out=$(land_child --serial --base "$base" $2) || true; fi
    [ -z "$rl_said" ] || round_out=$(printf '%s\n%s\n' "$round_out" "$rl_said")
    return 0
  fi
  rl_alone=$(printf '%s\n' "$rl_split" | sed -n 's/^alone //p'); rl_rest=$(printf '%s\n' "$rl_split" | sed -n 's/^rest //p')
  rl_after=""; printf '%s\n' "$rl_split" | grep -qx after && rl_after=yes
  say "round ${round:-1}: $(lone_split_said "$rl_alone" "$rl_rest" "$rl_after")"
  rl_a=$(land_child --serial --base "$base" --because must-land-alone "$rl_alone") || true
  rl_b=""
  if [ -n "$rl_after" ] || [ -z "$rl_rest" ]; then :
  elif [ "$(printf '%s\n' $rl_rest | grep -c .)" -ge 2 ]; then rl_b=$(land_child --batch --base "$base" $rl_rest) || true
  else rl_b=$(land_child --serial --base "$base" $rl_rest) || true; fi
  round_out=$(printf '%s\n%s\n' "$rl_a" "$rl_b")
}

# land_child ARGS: one landing as a child of the drain, its output logged and
# returned, its exit status and the last step it reached kept as one
# "STATUS<TAB>STEP" line in child.status for the round's say (round_fates). A
# landing that printed nothing used to leave only "said nothing of it"; the
# status and step say where it ended and with what (#3153).
land_child() {
  rm -f "$flaky_dir/child.step" "$flaky_dir/child.rc" 2>/dev/null || true
  # Each line also reaches the run's log (stderr) as it is said, with its clock time, so a run cut off shows where its time went (#3694); the whole text still comes back below, unmarked.
  { lc_out=$({ sh "$0" "$@" 2>&1; echo $? > "$flaky_dir/child.rc"; } | while IFS= read -r lc_l || [ -n "$lc_l" ]; do printf '%s\n' "$lc_l"; printf 'live %s %s\n' "$(date +%T)" "$lc_l" >&2; done) || true
    lc_rc=$(cat "$flaky_dir/child.rc" 2>/dev/null); lc_rc=${lc_rc:-1}; [ -z "$lc_out" ] || printf '%s\n' "$lc_out"
    lc_step=$(cat "$flaky_dir/child.step" 2>/dev/null | tr -d '\r\n')
    printf '%s\t%s\n' "$lc_rc" "$lc_step" >> "$flaky_dir/child.status" 2>/dev/null || true
    # A landing never ends without a line: one that printed nothing says so for each change it held (#3209).
    [ -n "$lc_out" ] || land_child_silent "$lc_rc" "${lc_step:-starting}" "$@"; } | tee -a "$log_file"
}

# queue_child_exit: the exit trap of a queue run inside a drain's lock (a
# landing the drain started). It holds no lock, so queue_exit never runs for
# it, and a landing that ended under set -e ended with no word at all
# (#3153). It says a failing end and keeps the last step reached for
# land_child. Never fails itself.
queue_child_exit() {
  qx_rc=$?; qe_in=yes
  printf '%s\n' "${queue_step:-starting}" > "$flaky_dir/child.step" 2>/dev/null || true
  [ "$qx_rc" -eq 0 ] || echo "merge-queue.sh stopped (exit $qx_rc) during: ${queue_step:-starting}" >&2 2>/dev/null || true
  return 0
}

# land_child_silent STATUS STEP ARGS...: a "#N not tried" line for every pull
# request number among a landing's ARGS, saying how it ended, for a landing
# that printed nothing at all.
land_child_silent() {
  lcs_rc=$1; lcs_step=$2; shift 2
  for lcs_a in "$@"; do
    case "$lcs_a" in ''|*[!0-9]*) continue ;; esac
    printf '#%s not tried: the landing printed nothing and ended with exit status %s after the step "%s"\n' "$lcs_a" "$lcs_rc" "$lcs_step"
  done
}

# A lone change whose checks run again for its turn holds no batch (#5075).
# serial_one records a change it brings up to date (update_inflight_record:
# "number<TAB>old head<TAB>epoch"). While that change is lone and its checks
# are still running, a pass builds no batch from changes that share its
# classes: the batch would land first, move main in those classes, and send
# the lone change through its checks once more. Changes outside its classes
# still batch. The wait ends when its run goes red or green (it is no longer
# pending), or after QUEUE_TURN_BATCH_MINUTES (30), the time a batch's run is
# allowed: then the others batch and its turn comes on the next pass.

# lone_wait_hold ROWS LC FREE: the numbers among ROWS ("number<TAB>lone<TAB>classes")
# whose classes meet LC, the lone change's, one per line. FREE is the rerun-free
# classes. Pure.
lone_wait_hold() {
  printf '%s\n' "$1" | tr -d '\r' | sed '/^$/d' | while IFS=$(printf '\t') read -r lh_n lh_l lh_c; do
    [ -n "$lh_n" ] || continue
    [ "$(needs_rerun "$2" "$lh_c" "$3")" = no ] || printf '%s\n' "$lh_n"
  done
}

# lone_wait_active REC NOW LIMIT: "number<TAB>epoch" when REC (the last line of
# update-inflight.tsv) is younger than LIMIT seconds, else nothing. Pure.
lone_wait_active() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v now="$2" -v limit="$3" '
    $1 ~ /^[0-9]+$/ && $3 ~ /^[0-9]+$/ && now - $3 < limit { print $1 "\t" $3; exit }'
}

# lone_wait_say N CLOCK: the pass's one plain line.
lone_wait_say() {
  printf '#%s changes which machines a build asks for and its checks are running again for its turn alone (since %s); no batch is built from changes that touch the same parts until they finish.\n' "$1" "$2"
}

# lone_wait_pick: narrows $pick (and says so in $lone_wait_line) when a lone
# change's checks run for its turn. Reads the record, the change's checks and
# its classes; changes nothing when any of them cannot be read.
lone_wait_pick() {
  lone_wait_line=""
  [ -n "$(printf '%s' "$pick" | tr -d ' \n')" ] || return 0
  [ -z "${QUEUE_RUSH_ONLY:-}" ] || return 0 # a rush landing takes no hold
  lw_rec=$(tail -n 1 "$flaky_dir/update-inflight.tsv" 2>/dev/null || true)
  lw_act=$(lone_wait_active "$lw_rec" "$(date +%s)" $(( ${QUEUE_TURN_BATCH_MINUTES:-30} * 60 )))
  [ -n "$lw_act" ] || return 0
  lw_pr=$(printf '%s' "$lw_act" | cut -f1); lw_at=$(printf '%s' "$lw_act" | cut -f2); lw_old=$(printf '%s' "$lw_rec" | cut -f2)
  case " $(printf '%s ' $pick) " in *" $lw_pr "*) return 0 ;; esac # it is green: it goes first itself
  rm -f "$flaky_dir/pr-$lw_pr.tsv" 2>/dev/null
  lw_head=$(pr_field "$lw_pr" 2 || true)
  [ -n "$lw_head" ] || return 0
  [ "$lw_head" = "$lw_old" ] || [ "$(pr_rollup "$lw_head" || true)" = pending ] || return 0
  [ -n "$(runs_on_blocks "$lw_pr" 2>/dev/null)" ] || return 0
  lw_rows=$(lone_rows "$lw_pr $(printf '%s ' $pick)")
  lw_lc=$(printf '%s\n' "$lw_rows" | tr -d '\r' | awk -F'\t' -v l="$lw_pr" '$1 == l { print $3; exit }')
  lw_rest=$(printf '%s\n' "$lw_rows" | tr -d '\r' | awk -F'\t' -v l="$lw_pr" '$1 != l')
  lw_hold=$(lone_wait_hold "$lw_rest" "$lw_lc" "$(rerun_free_classes "$rules")" | grep -vxF "$(printf '%s\n' $(lone_asked))") # one asked to land next is never held back for it (#7464)
  [ -n "$lw_hold" ] || return 0
  pick=$(printf '%s\n' $pick | grep -vxF "$lw_hold" || true)
  lone_wait_line=$(lone_wait_say "$lw_pr" "$(date -d "@$lw_at" '+%-I:%M %p' 2>/dev/null || date -r "$lw_at" '+%-I:%M %p' 2>/dev/null)"); say "round ${round:-1}: $lone_wait_line"
}
