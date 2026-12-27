#!/bin/sh
# A batch's run is waited for by nobody (#4379). Sourced by queue/batch.sh and scripts/ci/merge-queue.sh; functions only.
#
# A drain on a CI runner that sat in the batch's own wait held one of the machines the batch's test parts need: with
# six machines and eight parts a batch took two rounds, 22 to 27 minutes where its longest part is 13. So a drain on a
# runner that has asked for the batch's run leaves the batch open and ends, holding nothing. The run's own finish
# starts the next drain (queue-drain.yml's workflow_run, for a batch's run however it was started), which finds the
# batch through the settling every drain does (old_batch_settle): green is landed, red is halved (old_batch_red), a
# run that was only stopped is started again. A finish that is missed is found by the frequent schedule (queue/due.sh,
# drain_due_reason), within one of its ten-minute steps. A drain run by hand in a terminal, and a halving, which is
# one process asking for its halves one after the other, still wait as they did.

# batch_wake_ends: "yes" when this queue run ends once the batch's run is asked for. QUEUE_BATCH_WAKE=end or wait
# chooses; otherwise a run on GitHub Actions (GITHUB_ACTIONS, so a drain a workflow_run will start again) that is not a
# halving. Pure.
batch_wake_ends() {
  case "${QUEUE_BATCH_WAKE:-}" in end) echo yes; return 0 ;; wait) echo no; return 0 ;; esac
  [ -z "${QUEUE_HALVING:-}" ] && [ -n "${GITHUB_ACTIONS:-}" ] && echo yes || echo no
}

# batch_leave_for_wake: ends this queue run with the batch open and its run going, when batch_wake_ends says so; else
# returns 0 at once. Each member says it waits for its batch; the batch gets one note, which is what tells the next drain
# that this batch was left for a wake, so a red one is halved rather than only closed. Does not return when it leaves
# (exit 0).
batch_leave_for_wake() {
  [ "$(batch_wake_ends)" = yes ] || return 0
  echo "Batch #${batch_pr:-?}'s full run is asked for. This run ends here and holds no machine; the run's own finish starts the next drain, which lands the batch or, if it is red, halves it."
  # What the woken drain, another process on another machine, cannot know: when the run was asked for (for Cost's run
  # length) and when each member turned ready (for the wait counted from ready to landed).
  # How long the batch took to put together (queue/gather-time.sh): the woken drain lands it, and says it with the run's length.
  blw_gather=$(tr -d '\r' < "$flaky_dir/batch-gather.seconds" 2>/dev/null); case "$blw_gather" in ''|*[!0-9]*) blw_gather=0 ;; esac
  blw_ready=$(awk -F'\t' -v m=" $(printf '%s' "${carried:-}" | cut -f1 | tr '\n' ' ') " 'index(m, " " $1 " ") > 0' "$flaky_dir/ready.tsv" 2>/dev/null || true)
  # A half of a red batch also carries what is still to run after it (#4413), so the next queue, another process on
  # another machine, reads it from here: the chain (queue/halve.sh, halving_advance) and the failing test, if known.
  blw_half=""
  if [ -n "${QUEUE_HALF_CHAIN:-}" ]; then
    blw_half="<!-- merge-queue:halving $(printf '%s' "$QUEUE_HALF_CHAIN" | tr -cd '0-9,|:sib') -->
<!-- merge-queue:halving-why $(printf '%s' "${QUEUE_HALF_WHY:-}" | tr -d '<>\r\n' | cut -c1-200) -->
"
  fi
  queue_note_post "${batch_pr:-0}" "${blw_half}<!-- merge-queue:wake -->
<!-- merge-queue:started ${bt_run_begin:-$(date +%s)} -->
<!-- merge-queue:gathered ${blw_gather:-0} -->
<!-- merge-queue:ready
$blw_ready
-->
The queue has asked for this batch's one full run and stepped aside, so every machine is the run's. When the run finishes, the next queue run lands the batch, or, if it is red, finds the change that broke it." >/dev/null 2>&1 || true
  for blw_pr in $(printf '%s' "${carried:-}" | cut -f1); do batch_line "$blw_pr" "waiting" "its batch's checks are running; the queue lands it when they pass"; done
  : > "$flaky_dir/batch.state" 2>/dev/null || true
  : > "$flaky_dir/batch.members" 2>/dev/null || true
  : > "$flaky_dir/now" 2>/dev/null || true
  : > "$flaky_dir/batch.left" 2>/dev/null || true # the drain that started this ends after its round, never a second round of reading every change (#4812)
  [ -z "${QUEUE_HALVING:-}" ] || : > "$flaky_dir/half.left" 2>/dev/null || true # a half left for a wake: the queue that asked for it reads this and ends (queue/halve.sh)
  exit 0
}

# old_batch_woken BP: whether batch BP was left for a wake (batch_leave_for_wake's note). "no" when it cannot be read,
# so an unread batch is settled the way every other open batch is.
old_batch_woken() {
  [ -n "$(old_batch_wake_note "$1")" ]
}

# old_batch_stopped_tries BP: how many times the queue started this batch's stopped parts again, counted from its notes
# (a drain runs on another machine each time, so a file would be lost).
old_batch_stopped_tries() {
  obt_n=$(gh api "repos/{owner}/{repo}/issues/$1/comments?per_page=100" --jq '[.[].body | split("<!-- merge-queue:wake-rerun -->") | length - 1] | add // 0' 2>/dev/null | tr -cd '0-9')
  echo "${obt_n:-0}"
}

# old_batch_red BP BM SHA: batch BP, left for a wake, ended red. Sets members and in_run as old_batch_settle does when
# its stopped parts are started again (it stays open, and its run's finish wakes the queue again), or settled when it
# was closed. A real failure closes it and halves its members (batch_red, which ends its own process, so it runs in a
# subshell here) exactly as the run that waited for it would have; a run only ever stopped is closed and its members
# are tried again, unhalved, after QUEUE_CANCEL_RETRIES starts (default 2).
old_batch_red() {
  obr_ref=$(gh api "repos/{owner}/{repo}/pulls/$1" --jq .head.ref 2>/dev/null | tr -d '\r')
  obr_lines=$(check_lines "$3" 2>/dev/null) || obr_lines=""
  obr_roll=$(rest_rollup_named "$obr_lines" "${QUEUE_SUMMARY_CHECK:-CI passed}")
  obr_tries=$(old_batch_stopped_tries "$1")
  obr_note=$(old_batch_wake_note "$1"); obr_chain=$(halving_note_field "$obr_note" halving); obr_why=$(halving_note_field "$obr_note" halving-why)
  rm -f "$flaky_dir/half.chain-taken" 2>/dev/null || true
  case "$(batch_cancel_step "$obr_roll" "$obr_tries" "${QUEUE_CANCEL_RETRIES:-2}")" in
    retry)
      obr_run=$(latest_run "$obr_ref"); obr_id=${obr_run%%	*}
      if [ -n "$obr_id" ] && gh_write run rerun "$obr_id" --failed >/dev/null 2>&1; then
        queue_note_post "$1" "<!-- merge-queue:wake-rerun -->
A part of this batch's run was stopped with nothing wrong found (try $((obr_tries + 1)) of ${QUEUE_CANCEL_RETRIES:-2}); the queue started it again and steps aside until it finishes." >/dev/null 2>&1 || true
        members="$members $2 $1"; in_run="$in_run $1"
        say "round $round: a part of batch #$1 was stopped, nothing wrong found; started it again (try $((obr_tries + 1)))."
        return 0
      fi ;;
    stopped)
      close_pr "$1" "The batch's checks were stopped before they finished, even after $obr_tries re-run(s), and no check ever failed: nothing was wrong with it. Closed so the next batch starts clean; its members are tried again, not halved."
      settled="$settled $1"; return 0 ;;
    *) # a failure no member reaches is tried once more before the batch is closed (queue/batch-land.sh)
      if command -v line_again >/dev/null 2>&1 && line_again "$1" "$3" >&2; then members="$members $2 $1"; in_run="$in_run $1"; return 0; fi # the line runs it again (queue/line-batch.sh)
      if command -v batch_second_try >/dev/null 2>&1 && batch_second_try "$1" "$obr_ref" "$2"; then members="$members $2 $1"; in_run="$in_run $1"; return 0; fi ;;
  esac
  ! command -v turn_red_heir >/dev/null 2>&1 || turn_red_heir "$1" "$2"; close_pr "$1" "$(batch_closed_say "$obr_lines" "${QUEUE_SUMMARY_CHECK:-CI passed}" "$(line_statuses "$3")")$(! command -v batch_second_said >/dev/null 2>&1 || batch_second_said "$1")"
  settled="$settled $1 $2"
  obr_carried=$(for obr_m in $2; do printf '%s\t%s\n' "$obr_m" "$(gh api "repos/{owner}/{repo}/pulls/$obr_m" --jq .title 2>/dev/null | tr -d '\r\t')"; done)
  say "round $round: batch #$1 went red; finding the change that broke it."
  # A half of an earlier halving goes on with what its note says is still to run (#4413): batch_red hands the chain to
  # the halves it starts; when it ends without (a single change, a red main), the chain goes on here, the half red.
  obr_rc=0; (branch=$obr_ref; batch_pr=$1; batch_sha=$3; carried=$obr_carried; QUEUE_HALF_CHAIN=$obr_chain; QUEUE_HALF_WHY=$obr_why; batch_red "$obr_ref" "$obr_carried" "") || obr_rc=$?
  # A half of one change that went red alone is the change that broke the batch (batch_red holds it): the halves after it
  # are not suspects, so the chain stops and they go back into the round with every other green change, which chooses the
  # next batch as any round does and lands a change that must land alone first (#5151).
  if [ -n "$obr_chain" ] && [ ! -f "$flaky_dir/half.chain-taken" ] && [ "$(printf '%s\n' $2 | grep -c .)" -eq 1 ]; then
    obr_rest=$(printf '%s' "$obr_chain" | sed 's/sib://g; s/[|,]/ /g')
    say "round $round: #$2 went red alone, so it is the change that broke the batch. The other $(printf '%s\n' $obr_rest | grep -c .) ($(printf '%s' "$obr_rest" | sed 's/\([0-9][0-9]*\)/#\1/g')) are not suspected and go into the next batch together, chosen with every other green change; no halves follow."
  elif [ -n "$obr_chain" ] && [ ! -f "$flaky_dir/half.chain-taken" ]; then
    halving_advance "$obr_chain" 1 "$obr_why"
  fi
  return 0
}

# drain_settle_new_halves: a red batch's half left for a wake while the drain settled open batches (batch_half_run, the
# half.left mark) is a batch in its run the drain's own reading of the open batches never saw. It is read and settled now,
# as any open batch is, so its members and itself are the drain's in-run batches and the pass ends before any round
# merges or batches anything under it (#5151). Nothing when no half was left.
drain_settle_new_halves() {
  [ -f "$flaky_dir/half.left" ] || return 0
  rm -f "$flaky_dir/half.left" 2>/dev/null || true
  turn_open_batches
  for dsn_b in $turn_batches; do
    case " $settled $members $in_run " in *" $dsn_b "*) continue ;; esac
    batch_close_held "$dsn_b" || old_batch_settle "$dsn_b"
  done
  return 0
}

# halving_note_field NOTE NAME: the value of the "<!-- merge-queue:NAME VALUE -->" line in a wake note, or nothing.
halving_note_field() {
  printf '%s\n' "$1" | sed -n "s/^<!-- merge-queue:$2 \\(.*\\) -->\$/\\1/p" | head -n 1 | tr -d '\r'
}

# halving_after_landing BP: batch BP, left for a wake, landed green. When it was a half of a red batch, the halves still
# to run (its note's chain) go on from here: the next is asked for and this queue ends its part, or a lone sibling is
# named the culprit with no run (queue/halve.sh, halving_advance). Nothing for any other batch.
halving_after_landing() {
  hal_note=$(old_batch_wake_note "$1")
  hal_chain=$(halving_note_field "$hal_note" halving)
  [ -n "$hal_chain" ] || return 0
  say "round $round: batch #$1, a half of a red batch, landed green; going on to the halves still to run."
  halving_advance "$hal_chain" 0 "$(halving_note_field "$hal_note" halving-why)"
}

# old_batch_wake_note BP: the body of the note batch_leave_for_wake left on BP, or nothing. The note never changes, so
# a run that has found it reads it once, for whether the batch was left for a wake and for what the note holds (#6229);
# one not found is asked for again. The file is this process's own ($$), also inside $(...).
old_batch_wake_note() {
  obwn_f=${flaky_dir:+$flaky_dir/wake-note.$$-$1}
  [ -z "$obwn_f" ] || [ ! -s "$obwn_f" ] || { cat "$obwn_f"; return 0; }
  obwn=$(gh api "repos/{owner}/{repo}/issues/$1/comments?per_page=100" --jq '[.[] | select(.body | contains("<!-- merge-queue:wake -->"))][0].body // ""' 2>/dev/null | tr -d '\r') || obwn=""
  [ -n "$obwn" ] || return 0
  [ -z "$obwn_f" ] || printf '%s\n' "$obwn" > "$obwn_f" 2>/dev/null || true
  printf '%s\n' "$obwn"
}

# old_batch_land_for BP BM SHA: old_batch_land, plus what the run that waited for the batch did after a green one and
# old_batch_land does not (#4379), when BP was left for a wake. Prints only the merge commit's sha, as old_batch_land
# does (everything else goes to standard error); returns its status. Nothing is added for any other batch.
#   - a quiet main first (wait_quiet_main): a run on main in flight is not cancelled by this merge;
#   - the batch's run length for Cost (batch-run.seconds), counted from when the run was asked for, read from the note;
#   - each member's ready time restored from the note, then settle_merged for each: its issue put back, its wait
#     from ready to landed written (timing_landed).
# Already done by old_batch_land itself: the members still free (batch_members_open), the merge at the checked head,
# main's own check skipped when the batch's run proved the same tree, each member's note and worktree, the waiting
# changes started again. Done by the drain's own end for every landing: the release tag, the deploy gate and deploy.
old_batch_land_for() {
  if ! command -v old_batch_woken >/dev/null 2>&1 || ! old_batch_woken "$1"; then old_batch_land "$1" "$2" "$3"; return $?; fi
  olf_note=$(old_batch_wake_note "$1")
  ! command -v wait_quiet_main >/dev/null 2>&1 || wait_quiet_main batch >&2
  olf_rc=0; olf_sha=$(old_batch_land "$1" "$2" "$3") || olf_rc=$?
  [ "$olf_rc" -eq 0 ] || return "$olf_rc"
  ! command -v batch_flake_record >/dev/null 2>&1 || batch_flake_record "$1" >&2
  olf_began=$(printf '%s\n' "$olf_note" | sed -n '/^<!-- merge-queue:started /{s/[^0-9]//gp;q;}')
  case "$olf_began" in ''|*[!0-9]*) ;; *) printf '%s\n' "$(( $(date +%s) - olf_began ))" > "$flaky_dir/batch-run.seconds" 2>/dev/null || true ;; esac
  olf_gathered=$(printf '%s\n' "$olf_note" | sed -n '/^<!-- merge-queue:gathered /{s/[^0-9]//gp;q;}')
  case "$olf_gathered" in ''|*[!0-9]*) ;; *) printf '%s\n' "$olf_gathered" > "$flaky_dir/batch-gather.seconds" 2>/dev/null || true ;; esac
  printf '%s\n' "$olf_note" | sed -n '/^<!-- merge-queue:ready/,/^-->/{/^<!--/d;/^-->/d;/./p;}' >> "$flaky_dir/ready.tsv" 2>/dev/null || true
  for olf_m in $2; do settle_merged "$olf_m" >&2; done
  printf '%s\n' "$olf_sha"
}

# batch_ring_unstarted BP: batch BP's head waits for the line and, QUEUE_RING_MINUTES (5) after the batch opened, has no
# "CI part: " status at all: the line never heard of it (#4982; the service lost the pull request's events). Rings for it
# once, by an edit of the batch's body that adds a note nobody sees (the service reads any event on the pull request, and an
# edit shows no label, no comment and changes no setting). The note holds the time, which is also the record: no sooner than
# ten minutes later does a pass ring again. Nothing for a batch with a part started or a word given; never fatal.
batch_ring_unstarted() {
  [ "$(turn_line_waits "$1")" = yes ] || return 0
  bru_sha=$(gh api "repos/{owner}/{repo}/pulls/$1" --jq .head.sha 2>/dev/null | tr -d '\r')
  [ -n "$bru_sha" ] && [ "$(gh api "repos/{owner}/{repo}/commits/$bru_sha/statuses?per_page=100" --jq '[.[] | select(.context | startswith("CI part: "))] | length' 2>/dev/null | tr -d '\r')" = 0 ] || return 0
  bru_now=$(date -u +%s)
  [ "$(batch_unread_made "$(gh api "repos/{owner}/{repo}/pulls/$1" --jq .created_at 2>/dev/null | tr -d '\r')" "$bru_now" "${QUEUE_RING_MINUTES:-5}")" = yes ] || return 0
  bru_body=$(gh api "repos/{owner}/{repo}/pulls/$1" --jq '.body // ""' 2>/dev/null | tr -d '\r') || return 0
  bru_at=$(printf '%s\n' "$bru_body" | sed -n 's/^<!-- merge-queue:ring \([0-9][0-9]*\) -->$/\1/p' | tail -n 1)
  [ -z "$bru_at" ] || [ $(( bru_now - bru_at )) -ge "${QUEUE_RING_AGAIN_SECONDS:-600}" ] || return 0
  bru_new=$(printf '%s\n' "$bru_body" | grep -v '^<!-- merge-queue:ring ' || true; printf '<!-- merge-queue:ring %s -->' "$bru_now")
  gh_write api -X PATCH "repos/{owner}/{repo}/pulls/$1" -f body="$bru_new" >/dev/null 2>&1 || return 0
  say "round ${round:-?}: batch #$1 has waited for the line with none of its checks started; the line is asked to look at it once, and again after ten minutes if it is still not started."
}
