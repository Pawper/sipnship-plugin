#!/bin/sh
# Batch mode: the integration branch built in its own worktree, the
# packages linked or installed there, the type-check, the one full run, and
# the merge. Sourced by scripts/ci/merge-queue.sh; functions only.

# typecheck_ok (used here, and by the base check before the batch starts) lives in queue/tc-cache.sh.

# Every package the checkout needs (ensure_modules, ensure_workspace, and
# their linking and hashing helpers) is its own unit of change, sourced here.
. "$here/queue/gather.sh"
. "$here/queue/checkout.sh"; . "$here/queue/open-batches.sh"; . "$here/queue/wake-batch.sh" # a look at the open batches before cutting and opening (#3908)

# close_pr and cancel_branch_runs (an earlier batch superseded, a red batch closed, its run) live in queue/old-batch.sh.

# queue_batch: the --batch mode, run by merge-queue.sh once the lock is taken.
queue_batch() {
b_begin=$(gitb ls-remote origin "refs/heads/$base" 2>/dev/null | cut -f1); gather_begin
# Batch mode. The batch is built in its own worktree, never in the main
# checkout, so a person working there is not switched onto the batch
# branch under their feet. QUEUE_WORKTREE names the folder; the default is
# a sibling of the repository called <repo>-wt-batch, which is reused from
# one batch to the next. Each package's node_modules is linked from the
# main checkout when the worktree has none, so nothing is installed twice.
if ! fetch_base; then
  # Not tried: the drain takes these again next round rather than calling
  # them done.
  printf '%s\n' $prs >> "$flaky_dir/untried" 2>/dev/null || true
  echo "Nothing merged this round: main could not be fetched. These are tried again:$(printf ' #%s' $prs)"
  exit 1
fi
batch_open_gate cut || batch_open_end # a batch in its run, or a failed read, builds nothing (queue/open-batches.sh)
day=$(date +%Y-%m-%d)  # the owner's local day, like every date in the repository
n=1
stamp=$(date +%H%M%S)
branch=$(batch_branch_name "$day" "$n" "$stamp")
while gitb ls-remote --exit-code --heads origin "$branch" >/dev/null 2>&1; do
  n=$((n + 1)); branch=$(batch_branch_name "$day" "$n" "$stamp")
done
# The main checkout is the first worktree git lists, whatever folder the
# queue was started from; its node_modules are the ones to link, and the
# batch worktree is named after it.
main_dir=$(git worktree list --porcelain 2>/dev/null | sed -n '1s/^worktree //p' | tr -d '\r')
[ -n "$main_dir" ] && [ -d "$main_dir" ] || main_dir=$(pwd)
wt=${QUEUE_WORKTREE:-"$(cd "$main_dir/.." && pwd)/$(basename "$main_dir")-wt-batch"}
# A folder git no longer knows is moved aside, never deleted, and made afresh.
batch_folder_repair "$wt" "$(date +%Y-%m-%d-%H%M)" | while IFS= read -r bf_l; do say "$bf_l"; done
if git -C "$wt" rev-parse --git-dir >/dev/null 2>&1; then
  git -C "$wt" checkout -q -B "$branch" "origin/$base"
elif ! git worktree add -q -B "$branch" "$wt" "origin/$base"; then
  printf '%s\n' "the batch folder could not be made" > "$flaky_dir/batch.why" 2>/dev/null || true
  echo "Nothing merged: the batch folder $wt could not be made."
  exit 1
fi
bt=$(date +%s); ensure_modules; b_lap "linking or installing packages"
echo "batch branch $branch in $wt from origin/$base"

# The base is checked before anything is merged. A red base (packages not
# installed, generated types stale) made every pull request look red
# after its merge, and all of them were dropped for a fault none of them
# had. Nothing is dropped for that; the batch stops and says what is red.
if [ -n "$typecheck" ] && ! tc_base_ok "$wt" "$(git -C "$wt" ls-files)" && ! tc_base_fix_goes_on; then
  tc_first=$(grep -v '^[[:space:]]*$' "$flaky_dir/typecheck.err" 2>/dev/null | head -n 1 | tr -d '\r')
  case "$tc_first" in
    *"not the tsc command"*|*"Cannot find module"*|*"ENOENT"*|*"command not found"*)
      echo "The type-check could not run in $wt (packages are not installed there: $tc_first). That is not a red base." ;;
    *)
      if [ -s "$flaky_dir/modules.stale" ]; then
        echo "The checkout's installed packages are older than origin/$base ($(paste -sd';' "$flaky_dir/modules.stale")), so this type error is the checkout's, not main's: $tc_first"
      else
        echo "origin/$base is red here before any merge: $tc_first"
      fi ;;
  esac
  echo "Nothing was dropped for it. Fix the checkout at $wt (install the packages, regenerate the types) and run the batch again."
  exit 1
fi; b_lap "checking main's type-check"
carried=""
refs=""
dropped=""
good=$(git -C "$wt" rev-parse HEAD)

# Which pull requests go in. The earliest always does; of the rest, the
# largest set that conflicts with nothing already in, read pair by pair
# with git merge-tree, which merges in memory and touches no files. A
# pull request left out conflicts with one that lands now, so it will
# conflict with main: its owner is told now, with the files.
gather_again; for pr in $prs; do fetch_pr_head "$pr" "$wt" >/dev/null || true; done
# The owner console reads this line to show which pull requests are being
# test-merged; it is cleared when the pairing ends.
printf 'checking %s\n' "$(printf '%s ' $prs | sed 's/ $//')" > "$flaky_dir/now" 2>/dev/null || true
pairs=""; refused_alone=$(alone_refused "$prs" "$wt") # a change this batch refuses takes no part in the pairing: none is left out for its sake (#5063)
for a in $prs; do for b in $prs; do
  [ "$a" -lt "$b" ] || continue; case "$refused_alone " in *" $a "*|*" $b "*) continue ;; esac
  if ! gitb -C "$wt" merge-tree --write-tree "refs/queue/pr-$a" "refs/queue/pr-$b" >/dev/null 2>&1; then
    # a pair that clashes only in generated files is resolved on the batch
    pf=$(gitb -C "$wt" merge-tree --write-tree --name-only "refs/queue/pr-$a" "refs/queue/pr-$b" 2>/dev/null | sed -n '2,$p' | sed '/^$/,$d')
    if [ "$(generated_only "$pf" "$gen_cfg")" != yes ]; then pairs="$pairs
$a $b"; fi
  fi
done; done
: > "$flaky_dir/now" 2>/dev/null || true
: > "$flaky_dir/clashes" 2>/dev/null || true
if [ -n "$pairs" ]; then
  group=$(anchored_group "$(printf '%s ' $prs)" "$pairs" | tr '\n' ' ')
  for pr in $prs; do
    case " $group " in *" $pr "*) continue ;; esac
    with=$(printf '%s\n' "$pairs" | awk -v p="$pr" -v g=" $group " '$1 == p && index(g, " " $2 " ") { print $2; exit } $2 == p && index(g, " " $1 " ") { print $1; exit }')
    files=$(gitb -C "$wt" merge-tree --write-tree --name-only "refs/queue/pr-$pr" "refs/queue/pr-$with" 2>/dev/null | sed -n '2,$p' | sed '/^$/,$d')
    batch_line "$pr" "left for later" "clashes with #$with, which goes in this batch"
    # The record names the files, the other change by its title, and why.
    printf '%s\t%s\t%s\t%s\t%s\n' "$pr" "$with" "$(pr_field "$with" 3 | tr '\t' ' ')" "$(printf '%s' "$files" | tr '\n' ' ' | sed 's/ *$//')" "conflicts with #$with, which goes in this batch" >> "$flaky_dir/clashes" 2>/dev/null || true
    notify_conflict "$pr" "$files" "$with"
  done
  prs=$group
fi
# How many rounds in a row each change left out has missed, and since
# when, kept across drains in the queue's own record (clash-rounds) and
# added to its clash line for the published state (spec 001). A round that
# leaves a change in ends its count.
cr_rec=$(clash_rounds "$(cat "$flaky_dir/clash-rounds" 2>/dev/null)" "$(cut -f1 "$flaky_dir/clashes" 2>/dev/null | tr '\n' ' ')" "$(date -u +%Y-%m-%dT%H:%M:%SZ)")
printf '%s\n' "$cr_rec" | sed '/^$/d' > "$flaky_dir/clash-rounds" 2>/dev/null || true
cr_lines=$(clash_with_rounds "$(cat "$flaky_dir/clashes" 2>/dev/null)" "$cr_rec")
[ -z "$cr_lines" ] || printf '%s\n' "$cr_lines" > "$flaky_dir/clashes" 2>/dev/null || true
# The console shows the batch being built here, which takes minutes a
# pull request on a slow machine and once looked like a stalled queue:
# "building MERGED TOTAL CURRENT MEMBER...", cleared when the loop ends.
for pr in $(batch_over "$prs"); do batch_line "$pr" "waiting" "this batch is full at $(batch_max) changes; it goes in the next one"; done; prs=$(batch_cap "$prs"); b_total=$(printf '%s\n' $prs | grep -c .)
b_merged=0; b_asm_start=$(date +%s); b_asm_skip=0
# The batch branch is cut: its members in order, the first the anchor.
: > "$flaky_dir/batch.state" 2>/dev/null || true
batch_note branch "$branch"
for pr in $prs; do batch_note member "$pr" "$(pr_field "$pr" 3)" planned; done
batch_moment cut; requests_waiting "$prs"; b_lap "telling SipNShip the batch is cut and answering requests"
# The batch takes changes until its run really starts (spec 009): the first pass is the list the queue was given;
# each later pass is the changes that finished their quick checks meanwhile. A halving's halves are fixed sets.
gather_todo=$prs; gather_have=""; gather_first=""
while [ -n "$gather_todo" ]; do
gather_have="$gather_have $gather_todo"; batch_prefetch "$gather_todo"
for pr in $gather_todo; do
  if batch_assembly_over; then batch_assembly_say "$pr" "$gather_todo"; batch_line "$pr" "waiting" "the batch has taken its time to put together; it opens now with what it has and this goes in the next one"; continue; fi; printf 'building %s %s %s %s\n' "$b_merged" "$b_total" "$pr" "$(printf '%s ' $prs | sed 's/ $//')" > "$flaky_dir/now" 2>/dev/null || true
  hw=$(pr_held "$pr"); [ -n "$hw" ] || hw=$(batch_member_hold_why "$pr"); case " ${QUEUE_HELD_OK:-} " in *" $pr "*) hw="" ;; esac; b_lap "#$pr: reading whether it is held"; : # a by-hand --serial with a reason (#3863)
  if [ -n "$hw" ]; then batch_out "$pr" "left out" "$hw"; continue; fi
  # Read fresh, not from the cache: a pull request merged or closed since
  # the list was made has nothing left to merge.
  b_lap "#$pr: reading its labels"; pst=$(gh api "repos/{owner}/{repo}/pulls/$pr" --jq '"\(.state) \(.merged) \(.head.sha)"' 2>/dev/null | tr -d '\r' || true)
  case "$pst" in
    "closed true"*) batch_out "$pr" "skipped" "already merged"; continue ;;
    closed*) batch_out "$pr" "skipped" "closed"; continue ;; "open "*" $(pr_field "$pr" 2)"|"open "*" null") ;; "open "*" "*) batch_out "$pr" "left for later" "it was pushed to after the list was read; the next round takes its new head"; continue ;;
  esac
  why=$(folder_blocks "$pr"); [ -n "$why" ] || why=$(migration_blocks "$pr"); [ -n "$why" ] || why=$(release_blocks "$pr" "$wt"); [ -n "$why" ] || why=$(ahead_blocks "$pr" "$wt"); [ -n "$why" ] || [ "$b_total" -le 1 ] || why=$(runs_on_blocks "$pr" "$wt"); [ -n "$why" ] || why=$(behind_main_blocks "$pr" "$wt") # QUEUE.md, "A change that moves runs-on" (#2937)
  if [ -n "$why" ]; then batch_out "$pr" "refused" "$why"; continue; fi
  # Merge the head the pull request reports: from its pull ref, or from
  # its branch when GitHub's pull ref lags behind.
  head=$(fetch_pr_head "$pr" "$wt") || { batch_out "$pr" "left for later" "$fph_why"; continue; }; b_lap "#$pr: fetching its head"; if batch_in_main "$wt" "$head"; then batch_out "$pr" "skipped" "already in main"; continue; fi # landed by another batch since the list was read (#4845)
  title=$(pr_field "$pr" 3); [ -n "$title" ] || title="PR $pr"
  if ! git -C "$wt" merge -q --no-ff --no-edit -m "Merge PR #$pr into $branch: $title" "$head" >/dev/null 2>&1 && ! generated_take_removal "$wt" "$head"; then
    git -C "$wt" merge --abort >/dev/null 2>&1 || true
    git -C "$wt" reset -q --hard "$good"
    cfl=$(gitb -C "$wt" merge-tree --write-tree --name-only "$good" "$head" 2>/dev/null | sed -n '2,$p' | sed '/^$/,$d')
    gen_note=""; if [ "$(generated_only "$cfl" "$gen_cfg")" = yes ]; then gen_note=generated; fi
    # Generated files only (scripts/ci/generated-paths.txt): take either
    # side, rebuild them here, and let the batch's one full run prove it.
    # Six green pull requests once landed one at a time for a package each
    # had rebuilt: an hour of landings for twenty minutes of work.
    if [ "$gen_note" = generated ] && git -C "$wt" merge -q --no-ff --no-edit -X theirs -m "Merge PR #$pr into $branch: $title" "$head" >/dev/null 2>&1; then
      rb=$(rebuild_command "$gen_cfg")
      if [ -n "$rb" ]; then
        if (cd "$wt" && sh -c "$rb") >/dev/null 2>"$flaky_dir/rebuild.err"; then
          git -C "$wt" add -A >/dev/null 2>&1 || true
          git -C "$wt" commit -q --amend --no-edit >/dev/null 2>&1 || true
          echo "  #$pr conflicted only in generated files; took either side and rebuilt them ($rb)."
        else
          git -C "$wt" reset -q --hard "$good"
          batch_out "$pr" "dropped" "conflicted only in generated files, but the rebuild failed: $(tail -n 1 "$flaky_dir/rebuild.err" 2>/dev/null | tr -d '\r')"
          dropped="$dropped $pr"
          continue
        fi
      else
        echo "  #$pr conflicted only in generated files; took either side. No rebuild: line in scripts/ci/generated-paths.txt, so the batch's full run must prove them (the plugin's copy of the server is built again from the batch's tree)."
      fi
    else
      git -C "$wt" merge --abort >/dev/null 2>&1 || true
      git -C "$wt" reset -q --hard "$good"
      if [ "$gen_note" = generated ]; then
        batch_out "$pr" "dropped" "conflicts with the batch so far; generated only: a rebuild on the batch would resolve this"
      else
        batch_out "$pr" "dropped" "conflicts with the batch so far"
      fi
      notify_conflict "$pr" "$cfl" main "$gen_note"
      dropped="$dropped $pr"
      continue
    fi
  fi
  # The generated template lists are the batch's to make, once, at its end (#3608): a member's own copy gives way.
  gk_line=$(generated_keep "$wt" "$good"); [ -z "$gk_line" ] || batch_line "$pr" "merged" "$gk_line";   b_lap "#$pr: merging it"
  changed=$(gitb -C "$wt" diff --name-only "origin/$base...$head")
  # a member that changes dependencies gets them installed before its check
  case "
$changed" in *"
package-lock.json"*|*"/package-lock.json"*|*"pnpm-lock.yaml"*|*"yarn.lock"*|*"
package.json"*|*"/package.json"*) ensure_modules ;; esac
  if [ -n "$typecheck" ] && [ "${tc_redfix:-}" != yes ] && ! typecheck_ok "$changed" "$wt"; then
    git -C "$wt" reset -q --hard "$good"
    batch_out "$pr" "dropped" "the type-check went red after merging it: $(head -n 1 "$flaky_dir/typecheck.err" 2>/dev/null | tr -d '\r')"
    dropped="$dropped $pr"
    continue
  fi;   b_lap "#$pr: type-check"
  red=""; not_run=""
  for f in $(tests_for_diff "$changed"); do
    [ -f "$wt/$f" ] || continue
    rc=0; (cd "$wt" && $test_one "$f") >/dev/null 2>"$flaky_dir/test.err" || rc=$?
    if [ "$rc" -eq 3 ]; then
      # Its runner could not be told: not run here, never red.
      not_run="$not_run $f"
      continue
    fi
    if [ "$rc" -eq 2 ]; then
      # The runner could not start. That is not a red test, and dropping
      # every pull request for it would empty the batch for nothing.
      echo "The test runner could not run $f: $(tail -n 3 "$flaky_dir/test.err" 2>/dev/null | tr '\r\n' '  ')"
      echo "Nothing was dropped for it. Fix the runner, or set QUEUE_TEST_COMMAND to the project's one-file test command, and run the batch again."
      git -C "$wt" reset -q --hard "$good"
      exit 1
    fi
    if [ "$rc" -ne 0 ]; then
      red=$f
      [ -s "$flaky_dir/test.err" ] && echo "  $(tail -n 3 "$flaky_dir/test.err" | tr '\r\n' '  ')"
      break
    fi
  done
  if [ -n "$red" ]; then
    git -C "$wt" reset -q --hard "$good"
    batch_out "$pr" "dropped" "$red went red after merging it"
    dropped="$dropped $pr"
    continue
  fi;   b_lap "#$pr: its test files"
  [ -z "$not_run" ] || batch_line "$pr" "kept" "not run here:$not_run (its test runner could not be told; the batch's full run covers it)"
  # Cancel the PR's own CI run; the batch's one run covers it.
  # Queued runs too: a queued member run still takes a runner the moment
  # one frees, ahead of the batch. A run that ignores the cancel (jobs
  # already picked up) is force-cancelled.
  cancel_branch_runs "$(pr_field "$pr" 1)";   b_lap "#$pr: cancelling its own CI run"
  good=$(git -C "$wt" rev-parse HEAD)
  carried="$carried$pr	$title
"
  refs="$refs$(carried_refs "$(gh api "repos/{owner}/{repo}/pulls/$pr" --jq '.body // ""' 2>/dev/null)" "$pr")
"
  batch_line "$pr" "merged into the batch"; batch_note member "$pr" "$title" merged; batch_moment building; requests_waiting "$prs"
  batch_member_in; b_merged=$((b_merged + 1)); b_lap "#$pr: recording it in the batch"
done
gather_more; b_lap "waiting for other changes to join"
done
: > "$flaky_dir/now" 2>/dev/null || true; gather_left_say

# One member left: merged serially or opened as a batch of one with its own full run (batch_one_serial, queue/gather.sh).
if [ "$(batch_one_serial "$carried")" = yes ] && { ! command -v pressed_release_owed >/dev/null 2>&1 || ! pressed_release_owed "$(printf '%s' "$carried" | cut -f1)" >/dev/null; }; then
  only=$(printf '%s' "$carried" | cut -f1)
  echo "Only #$only survived the batch; merging it serially instead of opening a batch of one."
  because="batch of one"
  : > "$flaky_dir/batch.state" 2>/dev/null || true
  serial_one "$only"
  for pr in $dropped; do serial_one "$pr"; done
  exit 0
fi

if [ -z "$carried" ]; then
  echo "Nothing survived the batch; running the serial queue for all of them."
  : > "$flaky_dir/batch.state" 2>/dev/null || true
  because="dropped from batch"
  for pr in $dropped; do serial_one "$pr"; done
  exit 0
fi

! command -v pressed_release_bump >/dev/null 2>&1 || pressed_release_bump "$wt" "origin/$base" "$(printf '%s' "$carried" | cut -f1)"; gr_line=$(generated_refresh "$wt" "origin/$base"); [ -z "$gr_line" ] || echo "$gr_line"; ! command -v server_copy_refresh >/dev/null 2>&1 || server_copy_refresh "$wt" "origin/$base" # lists and the built server, made once for what lands (#3608, #5247)
if [ -f "$wt/status/build.sh" ]; then
  (cd "$wt" && sh status/build.sh) >/dev/null
  if ! gitb -C "$wt" diff --quiet -- STATUS.md; then
    git -C "$wt" add STATUS.md && git -C "$wt" commit -q -m "Rebuild the status page for $branch"
  fi
fi

batch_open_gate open || batch_open_end # read again: one opened since the cut is never superseded
for old in $(gh api "repos/{owner}/{repo}/pulls?state=open&per_page=100" --jq "$QUEUE_BATCH_JQ"'.[] | select(is_batch) | .number' 2>/dev/null); do
  batch_open_known "$old" || batch_open_end; if : > "$gh_err" 2>/dev/null; turn_handing=$old; [ -n "$old" ] && old_head=$(gh api "repos/{owner}/{repo}/pulls/$old" --jq .head.sha 2>/dev/null | tr -d '\r') && [ "$(required_on "$old_head")" = passed ] && old_sha=$(old_batch_land "$old" "$(old_batch_members "$old")" "$old_head"); then echo "landed batch #$old instead of closing it: its required check had already passed."; elif [ -n "$old" ]; then batch_close_superseded "$old"; fi; done

b_lap "making the lists and the status page, reading older batches"; git -C "$wt" push -q -u origin "$branch"; b_lap "pushing the batch"
body=$(batch_pr_body "$carried" "$refs")
batch_pr=$(gh_write api -X POST "repos/{owner}/{repo}/pulls" -f base="$base" -f head="$branch" -f title="Batch $day: $(printf '%s' "$carried" | wc -l | tr -d ' ') pull requests" -f body="$body" --jq .number 2>"$gh_err") || { rate_stop; echo "Could not open the batch pull request: $(head -n 1 "$gh_err" 2>/dev/null). The branch $branch is pushed; open it by hand or run the batch again."; exit 1; }
echo "batch PR #$batch_pr opened; waiting for the one full CI run"; ci_dispatch "$branch"; b_lap "opening it and asking for its run"; gather_done
batch_note pr "$batch_pr"; batch_note started "$(date +%s)" "$(printf '%s\n' "$carried" | grep -c .)"; batch_note gathered "$(tr -d '\r' < "$flaky_dir/batch-gather.seconds" 2>/dev/null | grep -E '^[0-9]+$' | head -n 1)"; if [ "$(batch_wake_ends)" = yes ]; then batch_note stage testing; ! command -v turn_now >/dev/null 2>&1 || turn_now; else batch_moment testing; fi; b_lap "telling SipNShip the batch is testing and keeping the other changes waiting their turn"
echo "$(gather_row "$(printf '%s\n' "$carried" | grep -c .)" "$(date '+%-I:%M %p' 2>/dev/null || date '+%H:%M')")"
batch_sha=$(git -C "$wt" rev-parse HEAD); batch_ok=no
bt_run_begin=$(date +%s)  # the batch's run, timed for Cost (spec 005); read by publish-state.sh
# The members, so a request read during the run knows which classes it runs.
printf '%s\n' "$carried" | cut -f1 > "$flaky_dir/batch.members" 2>/dev/null || true
if [ "$have_lock" = yes ]; then trap ': > "$flaky_dir/batch.members" 2>/dev/null; queue_exit' EXIT; else trap 'queue_child_exit; : > "$flaky_dir/batch.members" 2>/dev/null' EXIT; fi; batch_leave_for_wake # a run on a runner ends here and holds no machine; its finish wakes the next (queue/wake-batch.sh, #4379)
batch_cancel_tries=0
if batch_first_wait; then batch_ok=yes
else batch_time_up_leave || true # the run's time up with checks still going: the batch stays open, the next run lands it (#3997)
  # A job cancelled before a runner took it, or stopped to make room, fails the required check without anything
  # being wrong: re-run the failed and cancelled jobs and wait again, up to QUEUE_CANCEL_RETRIES times (default 2,
  # batch_cancel_step), rather than close a good batch after only one more try than it needed. A job cancelled after
  # one of its own steps failed already reads as the failure it is (check_lines, job_real_outcome), so a real
  # failure that cancelled its siblings is never re-run here, and the loop never runs for one.
  while [ "$batch_ok" != yes ]; do
    bc_roll=$(rest_rollup_named "$(check_lines "$batch_sha" 2>/dev/null)" "${QUEUE_SUMMARY_CHECK:-CI passed}")
    [ -z "${bw_line:-}" ] && batch_rerun_wanted "$bc_roll" || break # a stopped run, or a red part that judged nothing (#3635); never the line's red
    batch_cancel_tries=$((batch_cancel_tries + 1))
    run=$(latest_run "$branch"); run_id=${run%%	*}
    [ -n "$run_id" ] && gh_write run rerun "$run_id" --failed >/dev/null 2>&1 || break
    echo "A part of the batch's checks was stopped or could not judge the change, with nothing wrong found (try $batch_cancel_tries of ${QUEUE_CANCEL_RETRIES:-2}); re-ran them and waiting again."
    sleep 30
    if batch_again_wait; then batch_ok=yes; else batch_time_up_leave || true; fi # time up here too: left open (#3997)
  done
fi
printf '%s\n' "$(( $(date +%s) - bt_run_begin ))" > "$flaky_dir/batch-run.seconds" 2>/dev/null || true
if [ "$batch_ok" != yes ]; then
  # A run still only cancelled after every retry, with no check ever failing, is not a failed batch: closing it and
  # halving would go hunting its members for a culprit that was never there (halving_say and batch_red's halves are
  # for a real failure). Say what actually happened and let the members try again, unhalved, as the next drain's.
  bc_final=$(rest_rollup_named "$(check_lines "$batch_sha" 2>/dev/null)" "${QUEUE_SUMMARY_CHECK:-CI passed}")
  if [ "$(batch_cancel_step "$bc_final" "$batch_cancel_tries" "${QUEUE_CANCEL_RETRIES:-2}")" = stopped ]; then
    close_pr "$batch_pr" "The batch's checks were stopped before they finished, even after $batch_cancel_tries re-run(s), and no check ever failed: nothing was wrong with it. Closed so the next batch starts clean; the member pull requests are untouched and are tried again, not halved."
    [ "$(prove_once_on "$rules")" != yes ] || because="dropped from batch"; for pr in $dropped; do serial_one "$pr"; done
    exit 0
  fi
  ! command -v turn_red_heir >/dev/null 2>&1 || turn_red_heir "$batch_pr" "$(printf '%s' "$carried" | cut -f1)"; close_pr "$batch_pr" "${bpo_said:-$(batch_closed_say "$(check_lines "$batch_sha" 2>/dev/null)" "${QUEUE_SUMMARY_CHECK:-CI passed}" "$(line_statuses "$batch_sha")" "${bw_up:+${wait_minutes:-30}}")}"
  batch_red "$branch" "$carried" "$dropped"
fi
wait_quiet_main batch; batch_members_open "$batch_pr" "$carried" || { batch_closed_lines "$carried" "${bmo_out:-}" "${bmo_why:-}"; batch_closed_untried "$carried" "${bmo_out:-}" >> "$flaky_dir/untried" 2>/dev/null || true; exit 0; }
merged_sha=$(gh_write api -X PUT "repos/{owner}/{repo}/pulls/$batch_pr/merge" -f merge_method=merge --jq .sha 2>"$gh_err") || { rate_stop; echo "GitHub refused the batch merge: $(head -n 1 "$gh_err" 2>/dev/null). Nothing merged; run the batch again."; exit 1; }
echo "batch PR #$batch_pr merged into $base with a merge commit"; fetch_base >/dev/null 2>&1 || true; if batch_proves "$merged_sha"; then say "Main is now exactly the code this batch's full run passed; its check is not run a second time."; else ci_dispatch "$base"; fi
batch_moment landed; ! command -v signoff_stretch_say >/dev/null 2>&1 || signoff_stretch_say "$batch_sha" "$batch_pr" # named when "CI passed" came late (#4869)
# GitHub can show a carried pull request as "closed, not merged", which
# reads as abandoned. Say on each where it went.
for pr in $(printf '%s' "$carried" | cut -f1); do
  queue_note_post "$pr" "$(batch_member_note "$batch_pr" "${merged_sha:-unknown}")" >/dev/null 2>&1 || true
  echo "#$pr merged via batch #$batch_pr"; settle_merged "$pr"; ! command -v stop_landed_runs >/dev/null 2>&1 || stop_landed_runs "$pr"
done
for pr in $(printf '%s' "$carried" | cut -f1); do
  tidy_worktree "$(pr_field "$pr" 1)"
done

if [ -n "$dropped" ]; then
  echo "serial queue for the dropped PRs:$dropped"
  because="dropped from batch"
  for pr in $dropped; do serial_one "$pr"; done
fi
if [ -z "$QUEUE_IN_DRAIN" ]; then deploy_if_due "$b_begin"; fi
}
