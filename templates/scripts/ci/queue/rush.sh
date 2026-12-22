#!/bin/sh
# Rush changes: "land this next" reserves the machines.
# Sourced by scripts/ci/merge-queue.sh; functions only.

# --- Rush changes: "land this next" reserves the machines ---
# At every tick a land-now request is open, the queue cancels the running
# and queued checks of every other pull request (never a batch's run, a
# rush test head's or a run on main; rush_cancel_pick), notes each as
# paused in rush.paused for the published state, and leaves the machines
# to the rush ones. The rush list is a chain: each one after the first is
# tested on a test head of main plus those ahead of it, built as the batch
# builds its members, so it merges on that result once they have landed.
# When the list is empty, every paused check is re-run once, oldest first.

# rush_keep: the open pull requests never paused: batches and test heads. Ends non-zero when they cannot be read,
# so a failed read never leaves a batch's own run unprotected.
rush_keep() {
  rk_out=$(gh api "repos/{owner}/{repo}/pulls?state=open&per_page=100" --jq '.[] | select((.body // "") | (contains("<!-- merge-queue:batch -->") or contains("<!-- merge-queue:rush -->") or startswith("One integration run for the pull requests below"))) | .number' 2>/dev/null) || return 1
  printf '%s' "$rk_out" | tr -d '\r' | tr '\n' ' '
}

# rush_pause_others KEEP [WHAT [FOR]]: cancel and note every other pull request's checks, for FOR (the first of
# KEEP when not given), the rushed change WHAT says why. Each pause is also remembered on GitHub (rush_pause_record).
# The batch's own pull request is always kept; when the open pull requests cannot be read, nothing is paused.
rush_pause_others() {
  rp_for=${3:-$(printf '%s\n' $1 | awk 'NF { print; exit }')}
  if ! rp_keep=$(rush_keep); then say "rush: the open pull requests could not be read, so nothing is paused at this tick."; return 0; fi
  rp_keep="$1 $rp_keep $(rush_batch_pr)"
  rp_runs=$(for rp_s in in_progress queued; do gh api "repos/{owner}/{repo}/actions/runs?status=$rp_s&per_page=100" --jq '.workflow_runs[] | [.id, .status, .event, .head_branch, ((.pull_requests[0].number // "") | tostring), .head_sha] | @tsv' 2>/dev/null || true; done | tr -d '\r')
  rush_cancel_pick "$rp_runs" "$base" "$rp_keep" | while IFS="$tab" read -r rp_run rp_pr rp_head; do
    [ -n "$rp_run" ] || continue
    grep -qx "$rp_run" "$flaky_dir/rush.cancelled" 2>/dev/null && continue
    if gh_write api -X POST "repos/{owner}/{repo}/actions/runs/$rp_run/cancel" >/dev/null 2>&1; then
      printf '%s\n' "$rp_run" >> "$flaky_dir/rush.cancelled"
      printf '%s\t%s\t%s\t%s\t%s\n' "$rp_pr" "$rp_run" "$(date +%s)" "${rp_head:--}" "$rp_for" >> "$flaky_dir/rush.paused"
      rush_pause_record "$rp_pr" "$rp_run" "$rp_head" "$rp_for"
      say "$(rush_paused_say "$rp_pr" "$rp_run" "$rp_for" "${2:-which goes first}")"
    fi
  done
  return 0
}

# rush_machines RUSH: one row a build machine (never the sign-off place) in
# rush.machines, for the published state. Free only when GitHub lists no job on it.
rush_machines() {
  rm_runners=$(build_runners 2>/dev/null | cut -f2,3)
  if [ -z "$rm_runners" ]; then : > "$flaky_dir/rush.machines"; return 0; fi
  rm_jobs=$(gh api "repos/{owner}/{repo}/actions/runs?status=in_progress&per_page=50" --jq '.workflow_runs[].id' 2>/dev/null | tr -d '\r' | while read -r rm_id; do
    [ -n "$rm_id" ] || continue
    gh api "repos/{owner}/{repo}/actions/runs/$rm_id/jobs?filter=latest&per_page=100" --jq '.jobs[] | select(.status != "completed" and (.runner_name // "") != "") | "\(.runner_name)\t\(.run_id)\t\([.steps[]? | select(.status == "in_progress") | .name] | first // "")"' 2>/dev/null
  done | tr -d '\r')
  rm_wait=""
  for rm_p in $1; do
    rm_sha=$(pr_field "$rm_p" 2 || true)
    if reads_have runs "$rm_sha" 2>/dev/null; then reads_count_queued "$rm_sha"; rm_q=$re_n; else rm_q=$(gh api "repos/{owner}/{repo}/commits/$rm_sha/check-runs?per_page=100" --jq '[.check_runs[] | select(.status == "queued")] | length' 2>/dev/null | tr -d '\r'); fi
    if [ "${rm_q:-0}" -gt 0 ] 2>/dev/null; then rm_wait=$rm_p; break; fi
  done
  runner_rows "$rm_runners" "$rm_jobs" "$(cat "$flaky_dir/rush.cancelled" 2>/dev/null)" "$rm_wait" > "$flaky_dir/rush.machines"
  return 0
}

# rush_build_head PR AHEAD NAME: main, then each one ahead, then PR, merged
# in order with merge commits as the batch merges its members, pushed to
# NAME and opened as a draft so CI tests it. Prints the draft's number.
rush_build_head() {
  fetch_base || return 1
  rb_c=$(git rev-parse "origin/$base") || return 1
  rb_refs=""
  for rb_p in $2 $1; do
    rb_h=$(fetch_pr_head "$rb_p") || return 1
    rb_out=$(gitb merge-tree --write-tree "$rb_c" "$rb_h" 2>/dev/null) || return 1
    rb_c=$(git commit-tree "$(printf '%s\n' "$rb_out" | head -n 1)" -p "$rb_c" -p "$rb_h" -m "Merge #$rb_p into the rush test head $3") || return 1
    rb_refs="$rb_refs$(carried_refs "$(gh api "repos/{owner}/{repo}/pulls/$rb_p" --jq '.body // ""' 2>/dev/null)" "$rb_p" | grep -v '^Closes ')
"
  done
  git push -q origin "$rb_c:refs/heads/$3" 2>/dev/null || return 1
  rb_body=$(printf '%s\nThe rush test head for #%s: main plus%s plus it, merged in that order. The queue opened it so #%s is tested behind those ahead of it and merges on this result once they land; it is never merged itself.\n\n%s\n' "$RUSH_MARKER" "$1" "$(printf ' #%s' $2)" "$1" "$(printf '%s' "$rb_refs" | awk 'NF && !seen[$0]++')")
  gh_write api -X POST "repos/{owner}/{repo}/pulls" -f base="$base" -f head="$3" -f title="Rush test head: #$1 on main plus$(printf ' #%s' $2)" -f body="$rb_body" -F draft=true --jq .number 2>/dev/null | tr -d '\r'
}

# rush_heads RUSH: a test head for each one with others ahead of it; a test
# head whose own pull request left the list, or one of whose members ahead
# neither landed nor stays in the list, is closed with a comment.
rush_heads() {
  touch "$flaky_dir/rush.heads"
  rush_chain "$1" | while IFS="$tab" read -r rh_pr rh_ahead; do
    [ -n "$rh_ahead" ] || continue
    rh_name=$(rush_head_name "$rh_pr" "$rh_ahead")
    awk -F'\t' -v n="$rh_name" '$2 == n { f = 1 } END { exit !f }' "$flaky_dir/rush.heads" && continue
    if rh_num=$(rush_build_head "$rh_pr" "$rh_ahead" "$rh_name") && [ -n "$rh_num" ]; then
      printf '%s\t%s\t%s\t%s\n' "$rh_pr" "$rh_name" "$rh_num" "$rh_ahead" >> "$flaky_dir/rush.heads"
      say "rush: testing #$rh_pr on main plus$(printf ' #%s' $rh_ahead) (test head #$rh_num)."
    else
      say "rush: #$rh_pr could not be built on main plus$(printf ' #%s' $rh_ahead); its agent merges the one ahead in before its turn."
    fi
  done
  awk -F'\t' 'NF >= 3 && $5 != "closed"' "$flaky_dir/rush.heads" | while IFS="$tab" read -r rh_pr rh_name rh_num rh_ahead; do
    rh_end=""
    case " $1 " in *" $rh_pr "*) ;; *) rh_end="#$rh_pr has left the rush list" ;; esac
    for rh_a in $rh_ahead; do
      [ -z "$rh_end" ] || break
      case " $1 " in *" $rh_a "*) continue ;; esac
      [ "$(gh api "repos/{owner}/{repo}/pulls/$rh_a" --jq .merged 2>/dev/null)" = true ] || rh_end="#$rh_a ahead of it did not land, so #$rh_pr is tested again without it"
    done
    [ -n "$rh_end" ] || continue
    queue_note_post "$rh_num" "Closed by the queue: $rh_end." >/dev/null 2>&1 || true
    if gh_write api -X PATCH "repos/{owner}/{repo}/pulls/$rh_num" -f state=closed >/dev/null 2>&1; then ! command -v cancel_branch_runs >/dev/null 2>&1 || cancel_branch_runs "$rh_name" "its test pull request #$rh_num was closed" </dev/null; fi # its run goes with it (#3659)
    awk -F'\t' -v OFS='\t' -v n="$rh_name" '$2 == n { $5 = "closed" } { print }' "$flaky_dir/rush.heads" > "$flaky_dir/rush.heads.new" && mv "$flaky_dir/rush.heads.new" "$flaky_dir/rush.heads"
  done
  return 0
}

# rush_proof PR SHA: "green<TAB>yes" when its last test head is green and
# main plus SHA is the very tree that head tested.
rush_proof() {
  rf_l=$(awk -F'\t' -v p="$1" '$1 == p && $5 != "closed" { l = $3; n = $2 } END { print l " " n }' "$flaky_dir/rush.heads" 2>/dev/null || true)
  rf_name=${rf_l#* }; rf_l=${rf_l%% *}
  [ -n "$rf_l" ] || return 0
  rf_sha=$(gh api "repos/{owner}/{repo}/pulls/$rf_l" --jq .head.sha 2>/dev/null | tr -d '\r')
  [ -n "$rf_sha" ] || return 0
  rf_same=""
  if fetch_base "+refs/heads/$rf_name:refs/queue/$rf_name" && rf_t=$(gitb merge-tree --write-tree "origin/$base" "$2" 2>/dev/null); then
    [ "$(printf '%s\n' "$rf_t" | head -n 1)" = "$(git rev-parse "$rf_sha^{tree}" 2>/dev/null)" ] && rf_same=yes
  fi
  printf '%s\t%s\n' "$(pr_rollup "$rf_sha")" "$rf_same"
}

# rush_resume [PRS]: start the paused checks again once, oldest first, by the newest-run-on-current-head rule
# (rush_resume_one): every paused change, or only those of PRS. A change whose restart could not be made keeps its
# row and its ref and is tried again at the next tick; only those started again, or found closed or merged, go.
rush_resume() {
  [ -s "$flaky_dir/rush.paused" ] || return 0
  ru_done=""
  # With no list the rush has ended; a change kept waiting for a batch's run starts again with the batch (queue/turn.sh).
  if [ -n "${1:-}" ]; then ru_rows=$(cat "$flaky_dir/rush.paused"); else ru_rows=$(awk -F'\t' '$6 != "batch"' "$flaky_dir/rush.paused"); fi
  for ru_pr in $(rush_reruns "$ru_rows"); do
    if [ -n "${1:-}" ]; then case " $1 " in *" $ru_pr "*) ;; *) continue ;; esac; fi
    rush_resume_one "$ru_pr"; if [ "${ro_out:-}" = done ]; then ru_done="$ru_done $ru_pr"; fi
  done
  [ -n "$ru_done" ] || return 0
  ru_d=" $ru_done "
  awk -F'\t' -v d="$ru_d" 'index(d, " " $1 " ")' "$flaky_dir/rush.paused" >> "$flaky_dir/rush.resumed"
  awk -F'\t' -v d="$ru_d" 'index(d, " " $1 " ") { print $2 }' "$flaky_dir/rush.paused" > "$flaky_dir/rush.runs-done"
  awk -F'\t' -v d="$ru_d" '!index(d, " " $1 " ")' "$flaky_dir/rush.paused" > "$flaky_dir/rush.paused.new"; mv "$flaky_dir/rush.paused.new" "$flaky_dir/rush.paused"
  { cat "$flaky_dir/rush.cancelled" 2>/dev/null || true; } | { grep -vxF -f "$flaky_dir/rush.runs-done" || true; } > "$flaky_dir/rush.cancelled.new"
  mv "$flaky_dir/rush.cancelled.new" "$flaky_dir/rush.cancelled"
  [ -s "$flaky_dir/rush.paused" ] || : > "$flaky_dir/rush.machines"
  rush_paused_clear "$ru_done"
  return 0
}

# rush_since_mark RUSH: write the epoch second each one of RUSH first
# entered the rush list (rush-since-PR), read by rush_overdue; never moves
# a mark already there. No network call: pure file bookkeeping.
rush_since_mark() {
  for rsm_p in $1; do
    [ -n "$rsm_p" ] || continue
    [ -f "$flaky_dir/rush-since-$rsm_p" ] || { mkdir -p "$flaky_dir" 2>/dev/null || true; date +%s > "$flaky_dir/rush-since-$rsm_p" 2>/dev/null || true; }
  done
}

# rush_tick RUSH: the rush list as asked, at every tick. Marks when each
# one first entered the list (rush_since_mark), and clears those marks once
# the list is empty: a rush that cannot land does not pause the rest
# forever (#3073).
# NEXT, the Land next changes, are kept from being paused, and with no Land now standing they pause the rest only
# while they would otherwise wait for a machine (rush_next_tick, queue/rush-levels.sh). Land now on several is one
# batch of only them now, never a chain of test heads: a head left from before is closed.
# Before anything is paused, a rushed change that is itself paused (for someone else's rush, before it was pressed)
# has its own checks started again. A rushed change past QUEUE_RUSH_WAIT_MINUTES since it was asked for (the mark
# outlives runs and resumes, rush_since_sync) pauses no one any more until it lands or its request ends.
rush_tick() {
  printf '%s\n' $1 | sed '/^$/d' > "$flaky_dir/rush.list"
  rush_paused_load
  rush_since_sync "$1 ${2:-}"
  [ -z "$(printf '%s' "$1 ${2:-}" | tr -d ' \n')" ] || rush_resume "$(printf '%s ' $1 ${2:-})"
  rt_fresh_now=$(rush_fresh "$1"); rt_fresh_next=$(rush_fresh "${2:-}")
  if [ -z "$(printf '%s' "$rt_fresh_now" | tr -d ' \n')" ]; then
    [ -s "$flaky_dir/rush.heads" ] && rush_heads ""
    rush_next_tick "$rt_fresh_next" "$1 ${2:-}"
    return 0
  fi
  rush_since_mark "$1"
  rush_pause_others "$1 ${2:-}" "which lands now" "$(printf '%s\n' $rt_fresh_now | awk 'NF { print; exit }')"
  rush_heads "$(printf '%s\n' $1 | awk 'NF { print; exit }')"
  rush_machines "$1"
  return 0
}

# The queue's own steps for the three ways to rush. Read whenever the queue's folder is known: a queue missing it
# would stop at every round, so it stops here at once, saying which file.
[ -z "${here:-}" ] || . "$here/queue/rush-levels.sh"
# While a batch is in its run, the rest wait their turn (queue/turn.sh, spec 009, "A batch goes first").
[ -z "${here:-}" ] || . "$here/queue/turn.sh"; [ -z "${here:-}" ] || . "$here/queue/turn-after.sh"

# rush_stuck SINCE NOW [MINUTES]: "yes" once a rush change has stood,
# unlanded, for MINUTES (default 60, "one full check's time") or longer
# since SINCE (epoch seconds); nothing while SINCE is empty or the bound
# has not passed. A rush that cannot land does not pause the rest forever
# (#3073). Pure.
rush_stuck() {
  [ -n "${1:-}" ] && [ -n "${2:-}" ] || return 0
  awk -v s="$1" -v n="$2" -v m="${3:-60}" 'BEGIN { if (n - s >= m * 60) print "yes" }'
}

# rush_overdue PR: "yes" when PR has stood as the rush landing longer than
# QUEUE_RUSH_WAIT_MINUTES (default 60, one full check's time), read from
# the mark rush_tick left when it first entered the rush list.
rush_overdue() {
  [ -n "${1:-}" ] || return 0
  rush_stuck "$(cat "$flaky_dir/rush-since-$1" 2>/dev/null)" "$(date +%s)" "${QUEUE_RUSH_WAIT_MINUTES:-60}"
}

# rush_round_gate: called once a drain round, after $open and $rush_now are
# set (merge-queue.sh). While a rush stands and is not overdue, narrows
# $open to it and says so, once; once it has stood longer than one full
# check's time, it stops pausing the rest instead: $rush_now is cleared, so
# the round and its pick treat this round as rush-free, and the rush's own
# row keeps saying why it is still waiting (#3073).
rush_round_gate() {
  [ -n "$(printf '%s' "$rush_now" | tr -d ' ')" ] || { last_rush_overdue=""; return 0; }
  rg_first=$(printf '%s' "$rush_now" | awk '{print $1}')
  if [ "$(rush_overdue "$rg_first")" = yes ]; then
    [ "$rg_first" = "${last_rush_overdue:-}" ] || say "round $round: a rush change (#$rg_first) has not landed within ${QUEUE_RUSH_WAIT_MINUTES:-60} minutes; the rest go on without it, and it lands with them once it can."
    last_rush_overdue=$rg_first
    rush_now=""
    return 0
  fi
  open=$(rush_only "$open" "$rush_now")
  [ "$rush_now" = "${last_rush:-}" ] || say "round $round: a rush change is landing ($(printf '#%s ' $rush_now)); the others are paused until it has."
  last_rush=$rush_now
  last_rush_overdue=""
}

