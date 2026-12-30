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
  why=$(folder_blocks "$pr"); [ -n "$why" ] || why=$(migration_blocks "$pr"); [ -n "$why" ] || why=$(release_blocks "$pr"); [ -n "$why" ] || why=$(ahead_blocks "$pr")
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
  pr_full=$(full_run_with_rules "$(full_run_decide "$hb" "$(pr_field "$pr" 8)" "$pr_classes" "$rules" "$(gh api "repos/{owner}/{repo}/pulls/$pr" --jq '.body // ""' 2>/dev/null)")" "$(pr_field "$pr" 8)" "$(gitb diff --name-only "$merge_base" "$head")") # a change to the rules gets a full run of its own (rules-edit-lib.sh)
  # A conflict with main is said as one, with its files, not "updated" round after round while nothing can merge.
  lists_only=""
  if [ "$(mergeable_word "$(pr_field "$pr" 5)")" = CONFLICTING ] || ! merge_tree_plain --write-tree origin/"$base" "$head" >/dev/null 2>&1; then
    files=$(merge_tree_plain --write-tree --name-only origin/"$base" "$head" 2>/dev/null | sed -n '2,$p' | sed '/^$/,$d')
    [ -z "$files" ] || ! joined_by_rules "$head" >/dev/null 2>&1 || { join_land "$pr" "$head" "$hb"; return 0; } # only lists that join line by line clash: GitHub's merge refuses it, so main's join goes on the branch (queue/join.sh)
    if [ "$(generated_lists_only "$files")" = yes ]; then
      # Only the generated lists conflict (#3837): that is no conflict for the change. The queue merges main into the
      # branch, takes main's copy of the lists, makes them again and pushes that (known_heal); the checks of the new
      # head then decide, here by hand or in the next round of a drain. The head as it stands is neither landed nor
      # updated nor waited on (GitHub starts no checks for a head that does not merge, so its checks are not read first).
      lists_only=yes
      queue_step="landing #$pr: taking main's generated lists"
      serial_heal "$pr" "$head" "$hb" || true
      return 0
    elif [ "$(mergeable_word "$(pr_field "$pr" 5)")" = CONFLICTING ] || [ -n "$files" ]; then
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
          signoff_restart "$run_id" || gh_write run rerun "$run_id" >/dev/null 2>&1 || true # a stopped sign-off: that job alone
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
  # Proven once (#3863): under "!prove-once" a change lands here only when the tests its files need passed on exactly
  # this head (its own full run, or a rush test head of the same tree: QUEUE_CHAIN_PROVEN). Otherwise it is never merged
  # on its quick checks, whoever called: it is told why and goes into a batch (queue_serial lands it as one at once; a
  # member a batch dropped waits for the next drain's batch, keeping the reason it was dropped: no second line). Read
  # before main-moved, so it is never updated for nothing.
  po_on=$(prove_once_on "$rules")
  ! lone_batched || return 0 # a lone code change has its full check before it lands (#6880, queue/lone-full-check.sh)
  if [ "$po_on" = yes ] && [ "${QUEUE_CHAIN_PROVEN:-}" != yes ]; then
    queue_step="landing #$pr: reading where its tests passed"
    po_miss=$(line_proof_missing "$pr_classes" "$rules" "$(check_lines "$head")" "$head" "$base"); [ -z "$po_miss" ] || ! command -v release_proof_waive >/dev/null 2>&1 || po_miss=$(release_proof_waive "$merge_base" "$head" "$(gitb rev-parse origin/"$base" 2>/dev/null)" "$po_miss") # a release of only its own files lands on main's proof (release-alone.sh)
    if [ -n "$po_miss" ]; then
      [ "${because:-}" = "dropped from batch" ] || batch_line "$pr" "not merged" "$(proof_refusal_say "$po_miss")"
      serial_unproven="${serial_unproven:-} $pr"; return 0
    fi
  fi
  ! command -v serial_server_copy >/dev/null 2>&1 || ! serial_server_copy "$pr" "$head" "$hb" "$merge_base" || return 0 # the plugin's copy of the server, right for what main will hold (#5252)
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
  po_policy=${QUEUE_RERUN:-green-main}; [ "$po_on" != yes ] || po_policy=classes # proven once: main moved in its classes is tested again (#3863)
  rerun_say=$(rerun_decision "$nr" "$ms" "$po_policy")
  # Main's own check is in flight or just started: wait for it, never a second run of this change for main's sake (#2973). Main's
  # check is said, not the change's (#3152); a drain on a runner ends here and main's check finishing starts the next (queue-drain.yml).
  if [ "$rerun_say" = wait ]; then
    ms_word="still running"; [ "$ms" = pending ] || ms_word="just starting"
    ms_run=$(cat "$flaky_dir/mainwait-run" 2>/dev/null | tr -d '\r')
    batch_line "$pr" "waiting" "main's own check is $ms_word${ms_run:+ (run $ms_run)}; this lands when it passes"
    return 0
  fi
  # Proven once (#5628): main moved in a change's classes but in none of its own files: a batch's full run on main's newest code is the proof "main moved" asks for, so it goes into a batch (alone if alone) and its checks are not run again.
  if [ "$rerun_say" = update ] && [ "$po_on" = yes ] && [ -z "$(serial_overlap "$(gitb diff --name-only "$merge_base" "$head")" "$(gitb diff --name-only "$merge_base" "origin/$base")")" ]; then batch_line "$pr" "batched" "main moved in its classes (PR: ${pr_classes:-none}; main: ${main_classes:-none}) in no file this change changes; a batch's full run on main's newest code proves it, so its own checks are not run again (rule: proven once, #5628)"
    serial_unproven="${serial_unproven:-} $pr"; return 0; fi
  if [ "$rerun_say" = update ]; then
    if [ -n "$QUEUE_IN_DRAIN" ]; then
      ib=$(update_inflight_block "$pr") || { say "#$pr: could not read whether another change is being brought up to date; going on as if none is (#4472)"; ib=""; }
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
    # The generated template lists, made in the branch's own worktree for
    # everything since main last made them (#3608), committed there and
    # pushed, so the run that follows sees them and the landing needs no
    # second run for them (known_heal below finds nothing left to make).
    kr_note=""; kr_path=$(worktree_of "$hb")
    if [ -n "$kr_path" ]; then
      kr_both=$(generated_refresh "$kr_path" "origin/$base" | sed '/^$/d' | tr '\n' ';' | sed 's/;/; /g; s/; $//')
      if [ -n "$kr_both" ]; then
        if git -C "$kr_path" push -q origin "HEAD:$hb" >/dev/null 2>&1; then kr_note="; $kr_both"; else kr_note="; $kr_both, but the push was refused, so push it from its worktree"; fi
      fi
    fi
    update_inflight_record "$pr" "$head"
    batch_line "$pr" "updated" "main moved in its classes (PR: ${pr_classes:-none}; main: ${main_classes:-none}) and main is ${ms_say:-not known to be green}, so CI runs again (rule: $([ "$po_on" = yes ] && echo "main changed a file this change also changes" || echo "re-run policy $po_policy"); #5628)$kr_note"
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
  head_branch=$hb; why=$(migration_blocks "$pr")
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
    rp_miss=$(line_parts_say "$pr_classes" "$rules" "$(check_lines "$head")" "$head" "$base")
    if [ -n "$rp_miss" ]; then
      batch_line "$pr" "not merged" "$(printf '%s\n' "$rp_miss" | head -n 1). Green with a needed part skipped is not green."
      return 0
    fi
  fi
  # The generated template lists are made for what main would hold, on the
  # branch, first (#3608): a change no longer commits them.
  queue_step="landing #$pr: making the generated template lists"
  if serial_heal "$pr" "$head" "$hb"; then return 0; fi
  queue_step="landing #$pr: recording its checks"
  record_flaky "$pr" "" passed
  queue_step="landing #$pr: waiting for a quiet main"
  wait_quiet_main
  queue_step="landing #$pr: merging it"; ! command -v requests_pause_serial >/dev/null 2>&1 || requests_pause_serial "$pr" || return 0 # the last look for a Pause (#4090, pause-look.sh)
  gh_write api -X PUT "repos/{owner}/{repo}/pulls/$pr/merge" -f merge_method=squash -f sha="$head" -f commit_title="$(serial_title "$(pr_field "$pr" 3)" "$pr" "${because:-alone}")" -f commit_message="$(serial_message "$(gh api "repos/{owner}/{repo}/pulls/$pr" --jq '.body // ""' 2>/dev/null)")" >/dev/null 2>"$gh_err" || { rate_stop; batch_line "$pr" "not merged" "GitHub refused the merge: $(head -n 1 "$gh_err" 2>/dev/null)$(workflow_wait_note "$gh_err")"; return 0; }
  batch_line "$pr" "merged serially" "$merged_why"; ci_dispatch "$base"; serial_landed_note; settle_merged "$pr"; ! command -v stop_landed_runs >/dev/null 2>&1 || stop_landed_runs "$pr"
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
  serial_unproven=""
  for pr in $prs; do serial_one "$pr"; done
  serial_unproven_batch
  if [ -z "$QUEUE_IN_DRAIN" ]; then main_gate_now; deploy_if_due "$s_begin"; fi
  exit 0
}

# serial_unproven_batch: the changes serial_one would not merge on their quick checks (#3863) land now, as one batch
# whose full run tests them (a batch of one when one): a drain's lone change, the change that must land alone, "Land
# now" on one change, and a by-hand --serial all take this way. Only a drain's own lone pick lets the batch gather
# changes that finish their quick checks meanwhile; one asked for by name, a rushed one, one that must land alone, and
# the fix for a red main take no one else (QUEUE_RUSH_ONLY). None opens while another batch is in its run, or while
# the open batches cannot be read (batch_open_gate, queue/open-batches.sh): the changes wait for it. A by-hand --serial with a reason carries that reason past a hold
# (QUEUE_HELD_OK). Never fails; the batch says its own outcome.
serial_unproven_batch() {
  [ -n "$(printf '%s' "${serial_unproven:-}" | tr -d ' ')" ] || return 0
  if ! batch_open_gate cut >/dev/null 2>&1; then
    for su_p in $serial_unproven; do batch_line "$su_p" "waiting" "another batch is being tested or could not be read, and two are never tested at once; this lands as a batch of its own after it"; done
    serial_unproven=""; return 0
  fi
  say "Not proven on their own checks:$(printf ' #%s' $serial_unproven); landing them now as a batch, whose one full run tests them."
  # Whether main is red: a failed read counts as red, so a fix is never mixed with others on a guess.
  su_red=$(gh api "repos/{owner}/{repo}/issues?labels=ci-red&state=open&per_page=1" --jq '.[0].number // ""' 2>/dev/null) || su_red=unread
  su_red=$(printf '%s' "$su_red" | tr -d '\r')
  su_only=$(serial_unproven_alone "${because:-}" "$serial_unproven" "$su_red" "$(cat "$flaky_dir/rush.list" 2>/dev/null || true)")
  su_held=""; [ -n "$QUEUE_IN_DRAIN" ] || [ -z "${because:-}" ] || su_held=$(echo $serial_unproven)
  QUEUE_RUSH_ONLY=$su_only QUEUE_HELD_OK=$su_held sh "$0" --batch --base "$base" $serial_unproven 2>&1 | tee -a "$log_file" || true
  serial_unproven=""
  return 0
}

# serial_unproven_alone BECAUSE PRS RED_ISSUE RUSH_LIST: "yes" when the batch of PRS takes no one else; "" only for a
# drain's own lone pick (BECAUSE "drain") with no red-main issue open (RED_ISSUE empty) and none of PRS rushed. Pure.
serial_unproven_alone() {
  if [ "$1" = drain ] && [ -z "$3" ] && [ -z "$(printf '%s\n' $2 | grep -xF "$(printf '%s\n' "$4" | tr -d '\r' | sed '/^$/d')" 2>/dev/null)" ]; then echo ""; else echo yes; fi
}
