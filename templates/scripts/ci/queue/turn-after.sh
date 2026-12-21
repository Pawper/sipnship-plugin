#!/bin/sh
# A batch goes first, after its review (spec 009, "A batch goes first"): a restart GitHub keeps refusing is given up,
# a batch that hands on to another hands its waiting changes over, and a second queue run reads what the first stopped.
# Sourced by queue/rush.sh beside queue/turn.sh; functions only. Every function ends 0, on a failed read or write too.

# turn_refused PR KIND: PR's restart was refused (rush_resume_one, queue/rush-levels.sh). A change kept for a batch is
# given up after QUEUE_TURN_RESTART_TRIES refusals (3), or at once when its stop is older than a batch can hold anyone
# by ten minutes (the batch is long gone, and a queue run on another machine holds no count): sets ro_out to "done", so
# its row and ref go and the ordinary retry has it again. Said in the log, on the change and on the Queue tab.
turn_refused() {
  [ "${2:-}" = batch ] || return 0
  tf_file="$flaky_dir/turn.refused-$1"
  tf_at=$(awk -F'\t' -v p="$1" '$1 == p && $6 == "batch" { t = $3 } END { print t }' "$flaky_dir/rush.paused" 2>/dev/null || true)
  case "$tf_at" in ''|*[!0-9]*) tf_at=$(date +%s) ;; esac
  tf_n=$({ cat "$tf_file" 2>/dev/null || true; } | awk -v at="$tf_at" '$1 == at { print $2; exit }')
  case "$tf_n" in ''|*[!0-9]*) tf_n=0 ;; esac
  tf_n=$((tf_n + 1))
  if [ "$tf_n" -lt "${QUEUE_TURN_RESTART_TRIES:-3}" ] && [ $(( $(date +%s) - tf_at )) -lt $(( ($(turn_ceiling_minutes) + 10) * 60 )) ]; then
    printf '%s %s\n' "$tf_at" "$tf_n" > "$tf_file" 2>/dev/null || true
    return 0
  fi
  rm -f "$tf_file" 2>/dev/null || true
  ro_out=done
  printf '%s\t%s\n' "$1" "$(date +%s)" >> "$flaky_dir/turn.gave-up" 2>/dev/null || true
  say "#$1: GitHub keeps refusing to start its checks again after the batch, so the queue stops asking; it is retried like any other change."
  ! command -v queue_note_post >/dev/null 2>&1 || queue_note_post "$1" "GitHub would not start this change's checks again after the batch it waited for, so the queue has stopped asking. It is retried like any other change from here." >/dev/null 2>&1 || true
  return 0
}

# turn_red_heir BATCH MEMBERS: BATCH is about to be closed red. When it will be halved (two or more MEMBERS, halving on,
# main not already red), the changes waiting for it are handed to the halves instead of started seconds before the first
# half stops them again: turn_release_for keeps them for whichever batch opens next (turn_now).
turn_red_heir() {
  [ -s "$flaky_dir/rush.paused" ] && [ -z "${QUEUE_NO_HALVING:-}" ] || return 0
  [ "$(printf '%s\n' $2 | grep -c .)" -ge 2 ] || return 0
  ! command -v main_red_issue >/dev/null 2>&1 || [ -z "$(main_red_issue)" ] || return 0
  turn_handing=$1
  return 0
}

# turn_hand_refs BATCH: the changes handed over to BATCH have their refs on GitHub written again for it, so a queue run
# on another machine does not read them as waiting for the closed one and start them while BATCH runs.
turn_hand_refs() {
  th_old=" $(tr '\n' ' ' < "$flaky_dir/turn.handover" 2>/dev/null) "
  th_rows=$(awk -F'\t' -v h="$th_old" 'NF >= 6 && $6 == "batch" && index(h, " " $5 " ")' "$flaky_dir/rush.paused" 2>/dev/null || true)
  [ -n "$th_rows" ] || return 0
  rush_paused_clear "$(printf '%s\n' "$th_rows" | cut -f1 | tr '\n' ' ')"
  th_tab=$(printf '\t')
  printf '%s\n' "$th_rows" | while IFS="$th_tab" read -r th_pr th_run th_at th_head th_rest; do
    [ "$th_head" != - ] || th_head=""
    rush_pause_record "$th_pr" "$th_run" "$th_head" "$1-batch"
  done
  return 0
}

# turn_rows_again: read the waiting rows from GitHub's refs again, not only once at this run's start, so a change
# another queue run stopped since is left stopped by this run's retry. One read a drain round.
turn_rows_again() {
  command -v rush_paused_load >/dev/null 2>&1 || return 0
  rm -f "$flaky_dir/rush.refs-read" 2>/dev/null || true
  rush_paused_load
  return 0
}
