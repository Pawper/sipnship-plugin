#!/bin/sh
# What putting a batch together costs, said in the queue's log, and the reads
# that cost it nothing when nothing changed (#4334). Sourced by
# scripts/ci/merge-queue.sh; functions only. No time here ever fails anything:
# a slow gathering is a figure for Cost, never a gate.
#
#   gather_begin       the batch's gathering starts now
#   gather_done        the batch's run is asked for: say and keep how long it took
#                      (.scratch/queue/batch-gather.seconds, read like batch-run.seconds)
#   gather_lap_reset   a drain round starts reading the board
#   gather_lap WHAT    say how long the reading since the last lap took
#   pr_rollup_kept NUM SHA   pr_rollup, except that a paused or held change whose head
#                      once read green is not read again: nothing about it can change
#                      under the same head, and it lands on no request

gather_begin() { g_start=$(date +%s); }

gather_done() {
  gd_s=$(( $(date +%s) - ${g_start:-$(date +%s)} ))
  printf '%s\n' "$gd_s" > "$flaky_dir/batch-gather.seconds" 2>/dev/null || true
  echo "  timing: the batch was gathered in ${gd_s}s, from taking main to asking for its run"
}

gather_lap_reset() { gl_t=$(date +%s); }

gather_lap() {
  gl_now=$(date +%s)
  say "  timing: $1 took $((gl_now - ${gl_t:-$gl_now}))s"
  gl_t=$gl_now
}

pr_rollup_kept() {
  case ",$(pr_field "$1" 8)," in
    *,[Qq]ueue:[Pp]aused,*|*,[Qq]ueue:[Hh]old,*|*,[Hh]old,*) ;;
    *) pr_rollup "$2"; return 0 ;;
  esac
  prk_f="$flaky_dir/held-green.txt"
  if grep -qx "$2" "$prk_f" 2>/dev/null; then echo green; return 0; fi
  prk_r=$(pr_rollup "$2")
  if [ "$prk_r" = green ]; then printf '%s\n' "$2" >> "$prk_f" 2>/dev/null || true; fi
  printf '%s\n' "$prk_r"
}
