#!/bin/sh
# Serial mode: one pull request at a time. Sourced by
# scripts/ci/merge-queue.sh; functions only.

# required_parts_say (#2318): guarded, never fatal, so a test that sources
# this file alone, with no $here, is not testing it and must not fail.
[ -z "${here:-}" ] || [ ! -f "$here/required-parts-lib.sh" ] || . "$here/required-parts-lib.sh"

# sync_worktree BRANCH: never move a branch from outside its worktree. When
# the queue advances a branch on the remote, bring the worktree's files
# along, so the folder does not look full of edits it never made.
sync_worktree() {
  sw_path=$(worktree_of "$1")
  [ -n "$sw_path" ] || return 0
  git -C "$sw_path" pull -q --ff-only >/dev/null 2>&1 || echo "note: the worktree at $sw_path could not fast-forward; update it by hand before working there"
}

serial_one() {
  pr=$1; queue_step="landing #$pr: reading it"
  if [ "$(pr_already_merged "$pr")" = yes ]; then batch_line "$pr" "already on main" "it was merged earlier, by this queue or another run; nothing to merge now"; return 0; fi
  # Held: not merged, unless a person ran --serial with a reason.
  hw=$(pr_held "$pr")
  if [ -n "$hw" ] && { [ -n "$QUEUE_IN_DRAIN" ] || [ -z "$because" ]; }; then batch_line "$pr" "not merged" "$hw; remove the hold, or merge it with --serial $pr --because \"why\""; return 0; fi
  why=$(folder_blocks "$pr"); [ -n "$why" ] || why=$(migration_blocks "$pr"); [ -n "$why" ] || why=$(release_blocks "$pr")
  if [ -n "$why" ]; then batch_line "$pr" "refused" "$why"; return 0; fi
  if ! fetch_base "pull/$pr/head"; then
    batch_line "$pr" "not merged" "could not fetch $base; it is tried again next round"
    printf '%s\n' "$pr" >> "$flaky_dir/untried" 2>/dev/null || true
    return 0
  fi
  head=$(pr_field "$pr" 2)
  hb=$(pr_field "$pr" 1)
  merge_base=$(gitb merge-base "origin/$base" "$head")
  pr_classes=$(classify_paths "$(gitb diff --name-only "$merge_base" "$head")" "$rules")
  # A release's own quiet files (release_quiet_paths) are left out: main
  # moving only for them is not main moving at all, so a plugin release
  # never sends a green pull request through a second full run (#2915).
  main_classes=$(classify_paths "$(diff_names_quiet_filter "$(gitb diff --name-only "$merge_base" "origin/$base")")" "$rules")
  # Whether this pull request's own run must prove its test parts, read
  # fresh from its current files and labels rather than trusted from any
  # one CI run's own say-so (#2318): a later run for the same commit, after
  # the pull request's labels changed, must not let a part the files still
  # call for stand skipped.
  pr_own=$(own_run_decide "$pr_classes" "$rules")
  pr_full=$(full_run_decide "$hb" "$(pr_field "$pr" 8)" "$pr_classes")
  # A conflict with main is said as one, with its files, instead of
  # "updated" round after round while nothing can merge.
  if [ "$(mergeable_word "$(pr_field "$pr" 5)")" = CONFLICTING ] || ! gitb merge-tree --write-tree origin/"$base" "$head" >/dev/null 2>&1; then
    files=$(gitb merge-tree --write-tree --name-only origin/"$base" "$head" 2>/dev/null | sed -n '2,$p' | sed '/^$/,$d')
    if [ "$(mergeable_word "$(pr_field "$pr" 5)")" = CONFLICTING ] || [ -n "$files" ]; then
      batch_line "$pr" "not merged" "$(conflict_line "$files")"
      notify_conflict "$pr" "$files" main
      return 0
    fi
  fi
  queue_step="landing #$pr: reading its checks"
  if [ "$(pr_rollup "$head")" != green ]; then
    run=$(latest_run "$hb"); run_id=${run%%	*}
    run_status=$(printf '%s' "$run" | cut -f2)
    rate_stop
    why="not green yet, nothing merged"
    code=2
    if [ -n "$run_id" ] && [ "$run_status" != completed ] && [ -n "$run_status" ]; then
      # Re-run (gh_write run rerun --failed): the old attempt's red checks still
      # show on the commit for a few seconds while the new attempt starts.
      # A run that is not completed is pending, whatever its old checks say.
      code=2; msg="its run is $run_status (a new attempt)"
    elif [ -n "$run_id" ]; then
      code=0; msg=$(diagnose "$run_id") || code=$?
      case $code in
        1) record_flaky "$pr" "$run_id" failed; why="$msg" ;;
        3) why="$msg" ;;
        4)
          # A job cancelled before a runner took it is not a failure:
          # re-run it and wait, rather than give up.
          gh_write run rerun "$run_id" >/dev/null 2>&1 || true
          # A drain on a CI runner does not hold it for the re-run: the run's
          # end starts a drain of its own (queue/wait.sh).
          if [ -n "$QUEUE_IN_DRAIN" ] && [ "$(drain_wait_where)" = end ]; then batch_line "$pr" "waiting" "$msg; re-ran it, and a drain starts again when it finishes"; return 0; fi
          batch_line "$pr" "waiting" "$msg; re-ran it and waiting for the result"
          if wait_for_run "$pr" "$hb"; then rm -f "$flaky_dir/pr-$pr.tsv"; serial_one "$pr"; return 0; fi
          return 0 ;;
      esac
    fi
    # Run by hand on a pull request whose checks are still running,
    # --serial waits for them and merges, once, rather than leaving its
    # caller to wait and run it again. A red run is said, never waited on;
    # a drain moves on and comes back next round.
    if [ -z "$QUEUE_IN_DRAIN" ] && [ -z "${serial_waited:-}" ] && { [ "$code" = 0 ] || [ "$code" = 2 ]; }; then
      serial_waited=1
      batch_line "$pr" "waiting" "its checks are still running; waiting for them (up to ${QUEUE_WAIT_MINUTES:-60} minutes), then merging"
      if wait_for_run "$pr" "$hb"; then rm -f "$flaky_dir/pr-$pr.tsv" 2>/dev/null; serial_one "$pr"; return 0; fi
    fi
    batch_line "$pr" "waiting" "$why"
    return 0
  fi
  queue_step="landing #$pr: deciding whether main moved under it"
  nr=$(needs_rerun "$pr_classes" "$main_classes" "$(rerun_free_classes "$rules")")
  ms=""; [ "$nr" = yes ] && ms=$(main_wait_state "$(gitb rev-parse origin/"$base" 2>/dev/null)")
  # "none" reads plainly in the log: no check was ever found for main's own
  # head, so none is waited on (#3073).
  ms_say=$ms; [ "$ms" != none ] || ms_say="not running, and no run was ever found for it; it is brought in now instead of waiting on one"
  merged_why="main moved only outside its classes"
  [ "$nr" = yes ] && merged_why="main moved in its classes, but it merges cleanly and main is green; the full run on main is the gate"
  # A rush one tested on main plus those ahead, now landed: that run is its result.
  if [ "${QUEUE_CHAIN_PROVEN:-}" = yes ]; then nr=no; merged_why="tested on main plus the rush change ahead of it, which has landed; it merges on that result"; fi
  # Bounded (#3305): one run of main's check waited on past
  # QUEUE_MAIN_WAIT_MINUTES (45) is not waited on again; the change is brought in.
  if [ "$ms" = pending ] && [ -s "$flaky_dir/mainwait-run" ]; then
    ms_since="$flaky_dir/mainwait-since-$(cat "$flaky_dir/mainwait-run")"; [ -f "$ms_since" ] || date +%s > "$ms_since" 2>/dev/null || true
    if [ $(( $(date +%s) - $(cat "$ms_since" 2>/dev/null || echo 0) )) -gt $(( ${QUEUE_MAIN_WAIT_MINUTES:-45} * 60 )) ]; then
      ms=none; ms_say=none; say "Main's own check (run $(cat "$flaky_dir/mainwait-run")) has been waited on over ${QUEUE_MAIN_WAIT_MINUTES:-45} minutes; not waiting on it again."
    fi
  fi
  rerun_say=$(rerun_decision "$nr" "$ms" "${QUEUE_RERUN:-green-main}")
  # Main's own check is in flight, or was just started for it: wait for it
  # instead of running this pull request through CI again, so a green
  # change is never sent back through its checks for main's sake (#2973).
  if [ "$rerun_say" = wait ]; then
    # Whose check is said: main's, never the change's own (#3152). A drain
    # on a runner ends here; main's own check finishing starts the next one
    # (queue-drain.yml), so the promise is kept without anyone waiting.
    ms_word="still running"; [ "$ms" = pending ] || ms_word="just starting"
    ms_run=$(cat "$flaky_dir/mainwait-run" 2>/dev/null | tr -d '\r')
    batch_line "$pr" "waiting" "main's own check is $ms_word${ms_run:+ (run $ms_run)}; this lands when it passes"
    return 0
  fi
  if [ "$rerun_say" = update ]; then
    if [ -n "$QUEUE_IN_DRAIN" ]; then
      ib=$(update_inflight_block "$pr")
      if [ -n "$ib" ]; then batch_line "$pr" "waiting" "$ib"; return 0; fi
    fi
    queue_step="landing #$pr: bringing it up to date with $base"
    if ! gh_write api -X PUT "repos/{owner}/{repo}/pulls/$pr/update-branch" >/dev/null 2>"$gh_err"; then
      rate_stop
      case "$(cat "$gh_err" 2>/dev/null)" in
        *onflict*) batch_line "$pr" "not merged" "$(conflict_line "$(gitb merge-tree --write-tree --name-only origin/"$base" "$head" 2>/dev/null | sed -n '2,$p' | sed '/^$/,$d')")" ;;
        *) batch_line "$pr" "not merged" "GitHub refused to update the branch: $(head -n 1 "$gh_err" 2>/dev/null)" ;;
      esac
      return 0
    fi
    sync_worktree "$hb"
    # Main brought template changes in: derive the known-hashes list in the
    # branch's own worktree, commit it there and push, so the run sees it.
    kr_note=""; kr_path=$(worktree_of "$hb")
    if [ -n "$kr_path" ]; then
      kr_line=$(known_refresh "$kr_path" "$head")
      # The same for the shipped manifest (#3083): it goes stale the same
      # way, in the same worktree, so it is refreshed alongside and pushed
      # with it, never left for an agent to notice by hand.
      mr_line=$(manifest_refresh "$kr_path" "$head")
      kr_both=$(printf '%s\n%s' "$kr_line" "$mr_line" | sed '/^$/d' | tr '\n' ';' | sed 's/;/; /g; s/; $//')
      if [ -n "$kr_both" ]; then
        if git -C "$kr_path" push -q origin "HEAD:$hb" >/dev/null 2>&1; then kr_note="; $kr_both"; else kr_note="; $kr_both, but the push was refused, so push it from its worktree"; fi
      fi
    fi
    update_inflight_record "$pr" "$head"
    batch_line "$pr" "updated" "main moved in its classes (PR: ${pr_classes:-none}; main: ${main_classes:-none}) and main is ${ms_say:-not known to be green}, so CI runs again$kr_note"
    # Run by hand, --serial waits for that run and merges, rather than
    # leaving its caller to loop; once only, so a main that keeps moving
    # is said, not chased. A drain moves on and comes back next round.
    if [ -z "$QUEUE_IN_DRAIN" ] && [ -z "${serial_refreshed:-}" ]; then
      serial_refreshed=1
      sleep 20
      rm -f "$flaky_dir/pr-$pr.tsv" 2>/dev/null
      if wait_for_run "$pr" "$hb"; then serial_one "$pr"; fi
    fi
    return 0
  fi
  head_branch=$hb
  why=$(migration_blocks "$pr")
  if [ -n "$why" ]; then batch_line "$pr" "refused" "$why"; return 0; fi
  rq=$(required_on "$head")
  # The same for the required check alone: by hand, wait for it once.
  if [ "$rq" = pending ] && [ -z "$QUEUE_IN_DRAIN" ] && [ -z "${serial_waited:-}" ]; then
    serial_waited=1
    batch_line "$pr" "waiting" "the required check \"${QUEUE_SUMMARY_CHECK:-CI passed}\" is still running; waiting for it, then merging"
    wait_required "$head" >/dev/null 2>&1 || true
    rq=$(required_on "$head")
  fi
  if [ "$rq" != passed ]; then
    batch_line "$pr" "waiting" "the required check \"${QUEUE_SUMMARY_CHECK:-CI passed}\" is $rq on its head commit; GitHub refuses the merge until it passes"
    return 0
  fi
  # "Green" is not enough when a part its own files call for was skipped
  # (#2318): the required check can pass with fewer parts than the current
  # diff calls for, when an earlier push ran them and a later one (after
  # the labels changed) did not. Checked only for the classes whose own run
  # must prove its parts here; every other pull request runs its parts in
  # the batch, current with main, which proves them on its own.
  if [ "$pr_own" = yes ] || [ "$pr_full" = yes ]; then
    rp_miss=$(required_parts_say "$pr_classes" "$rules" "$(check_lines "$head")")
    if [ -n "$rp_miss" ]; then
      batch_line "$pr" "not merged" "$(printf '%s\n' "$rp_miss" | head -n 1). Green with a needed part skipped is not green."
      return 0
    fi
  fi
  # A template main would hold that its list lacks (a clean merge of two
  # changes to one template) is added on the branch first, never by hand.
  queue_step="landing #$pr: checking the known template list"
  kh_line=$(known_heal "$head" "origin/$base" "$hb")
  if [ -n "$kh_line" ]; then batch_line "$pr" "waiting" "$kh_line"; return 0; fi
  queue_step="landing #$pr: recording its checks"
  record_flaky "$pr" "" passed
  queue_step="landing #$pr: waiting for a quiet main"
  wait_quiet_main
  queue_step="landing #$pr: merging it"
  gh_write api -X PUT "repos/{owner}/{repo}/pulls/$pr/merge" -f merge_method=squash -f commit_title="$(serial_title "$(pr_field "$pr" 3)" "$pr" "${because:-alone}")" >/dev/null 2>"$gh_err" || { rate_stop; batch_line "$pr" "not merged" "GitHub refused the merge: $(head -n 1 "$gh_err" 2>/dev/null)$(workflow_wait_note "$gh_err")"; return 0; }
  batch_line "$pr" "merged serially" "$merged_why"; ci_dispatch "$base"; serial_landed_note; settle_merged "$pr"
  tidy_worktree "$head_branch"
}

# tidy_worktree BRANCH: remove the worktree of a branch that just merged,
# when it is clean. The branch itself is kept. Quiet when there is none.
tidy_worktree() {
  [ -n "$1" ] && [ -f "$here/../worktrees.sh" ] || return 0
  sh "$here/../worktrees.sh" prune --apply --branch "$1" 2>/dev/null | grep -E '^(removed|skipped)' || true
}

# serial_as_batch WHY READY: a --serial that other green changes are ready to
# land with is not refused and dropped: one afternoon that refusal reached only
# the terminal that ran it, and nothing landed. They land together now as one
# batch, said in the log and on the Queue tab (queue_notice, queue/lock.sh).
serial_as_batch() {
  sab_all=$(printf '%s\n' $prs $2 | sed '/^$/d' | sort -n -u | tr '\n' ' ' | sed 's/ $//')
  sab_line="Asked to land $(printf '#%s ' $prs | sed 's/ $//') alone, but $(printf '%s' "$1" | sed 's/;.*//'); so they land together now, as one batch: $(printf '#%s ' $sab_all | sed 's/ $//')."
  say "$sab_line"; queue_notice "$sab_line"
  sh "$0" --batch --base "$base" $sab_all 2>&1 | tee -a "$log_file" || true
  exit 0
}

# queue_serial: the --serial mode, run by merge-queue.sh once the lock is taken.
queue_serial() {
  # The rule lives here, not only in a hook on the command line: a script
  # that wraps the queue hides the call from the hook. Run by a drain or a
  # batch, the choice was already made.
  if [ -z "$QUEUE_IN_DRAIN" ] && [ -z "$because" ]; then
    s_ready=$(ready_others "$(printf '%s ' $prs)")
    why=$(serial_refusal "$s_ready" "$because")
    if [ -n "$why" ]; then serial_as_batch "$why" "$s_ready"; fi
  fi
  [ -n "$because" ] || { [ -n "$QUEUE_IN_DRAIN" ] && because=drain; }
  s_begin=$(gitb ls-remote origin "refs/heads/$base" 2>/dev/null | cut -f1)
  for pr in $prs; do serial_one "$pr"; done
  if [ -z "$QUEUE_IN_DRAIN" ]; then main_gate_now; deploy_if_due "$s_begin"; fi
  exit 0
}
