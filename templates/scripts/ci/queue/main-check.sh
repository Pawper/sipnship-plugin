#!/bin/sh
# Whether main itself fails what a batch failed, asked before any member is blamed (#7236). A commit pushed straight
# to main gets no check of its own, so no red-main issue is open and every batch after it reads as its members' fault.
# The failed checks and failed test files of the batch are run again on main alone, in the batch folder; what fails
# there too is main's. Then the red-main issue is opened once, and every rule for a red main applies: nothing is split,
# no member is set aside or counted toward the stop, and the repair goes first and alone (queue/halve.sh).
# Sourced by scripts/ci/merge-queue.sh; functions only.

# main_same_names BATCH MAIN: the names, one a line, that are in both lists (one name a line each). Pure.
main_same_names() {
  { printf '%s\n' "$1"; echo '//end-of-batch'; printf '%s\n' "$2"; } | tr -d '\r' | awk '
    $0 == "//end-of-batch" { second = 1; next }
    $0 == "" { next }
    !second { b[$0] = 1; next }
    ($0 in b) && !said[$0]++'
}

# main_failed_checks < the output of the quick checks: the name of each that failed, one a line. Pure.
main_failed_checks() { tr -d '\r' | sed -n 's/^Failed: //p'; }

# batch_failed_steps BRANCH: the failed steps' names of the batch's red run, one a line: its own run, and on the line
# the run of each part that failed at batch_sha.
batch_failed_steps() {
  bfs_own=$(latest_run "$1"); bfs_ids=${bfs_own%%	*}
  [ -z "${batch_sha:-}" ] || bfs_ids="$bfs_ids $(line_statuses "$batch_sha" 2>/dev/null | awk -F'\t' '$1 ~ /^CI part: / && $2 == "failure" { u = $3; sub(/#.*/, "", u); sub(/^.*\/actions\/runs\//, "", u); print u }' || true)"
  for bfs_id in $(printf '%s\n' $bfs_ids | grep -x '[0-9][0-9]*' | sort -u); do
    gh api "repos/{owner}/{repo}/actions/runs/$bfs_id/jobs?per_page=100" --jq '.jobs[] | select(.conclusion == "failure") | .steps[]? | select(.conclusion == "failure") | .name' 2>/dev/null | tr -d '\r'
  done | sort -u
}

# main_folder SHA: the batch folder, made when this drain has none (a batch landed on a wake built nothing here),
# holding main at SHA with its packages. Ends 1 when it cannot be had.
main_folder() {
  main_dir=$(git worktree list --porcelain 2>/dev/null | sed -n '1s/^worktree //p' | tr -d '\r')
  [ -n "$main_dir" ] && [ -d "$main_dir" ] || main_dir=$(pwd)
  wt=${QUEUE_WORKTREE:-"$(cd "$main_dir/.." && pwd)/$(basename "$main_dir")-wt-batch"}
  ! command -v batch_folder_repair >/dev/null 2>&1 || batch_folder_repair "$wt" "$(date +%Y-%m-%d-%H%M)" >/dev/null 2>&1 || true
  if git -C "$wt" rev-parse --git-dir >/dev/null 2>&1; then git -C "$wt" checkout -q -B queue-main-check "$1" >/dev/null 2>&1 || return 1
  else git worktree add -q -B queue-main-check "$wt" "$1" >/dev/null 2>&1 || return 1; fi
  ! command -v ensure_modules >/dev/null 2>&1 || ensure_modules >/dev/null 2>&1 || true
}

# main_red_check BRANCH: ask main before BRANCH's members are blamed. When main fails the same check or test, opens
# the red-main issue, keeps its number for this commit of main ($flaky_dir/main-red-SHA) and sets main_same=yes.
# Says nothing and changes nothing when main passes, cannot be tried, or is already known red. Always returns 0.
main_red_check() {
  main_same=""
  [ -z "$(main_red_issue)" ] || return 0
  mrc_sha=$(git rev-parse -q --verify "origin/${base:-main}" 2>/dev/null) || return 0
  # Asked once for a commit of main: the halves of one red batch and the next batch do not run it all again.
  [ ! -f "$flaky_dir/main-tried-$mrc_sha" ] || return 0
  mrc_steps=$(batch_failed_steps "$1"); mrc_tests=$(batch_failed_all "$1")
  [ -n "$mrc_steps$mrc_tests" ] || return 0
  # One budget for the whole question, the checks and the tests together: nothing lands while it runs. Running out of
  # it is "could not tell", never a result.
  mrc_budget=${QUEUE_MAIN_CHECK_SECONDS:-900}
  say "Asking whether main fails the same before any change is blamed; nothing lands meanwhile, at most $(( (mrc_budget + 59) / 60 )) minutes."
  main_folder "$mrc_sha" || return 0
  mrc_end=$(( $(date +%s) + mrc_budget ))
  : > "$flaky_dir/main-tried-$mrc_sha" 2>/dev/null || true
  mrc_out=""; mrc_same=""
  mrc_left=$(( mrc_end - $(date +%s) ))  # timeout reads 0 as no limit, so nothing starts without time left
  if [ -n "$mrc_steps" ] && [ -f "$wt/scripts/ci/checks-local.sh" ] && [ "$mrc_left" -gt 0 ]; then
    # No change against itself: what reads the whole tree answers for main, and what reads a difference finds none.
    mrc_out=$(cd "$wt" && CHECKS_LOCAL_OFFLINE=1 CHECKS_LOCAL_NOCACHE=1 CHECKS_LOCAL_RUNNING="" timeout -k 5 "$mrc_left" sh scripts/ci/checks-local.sh HEAD HEAD 2>&1) || true
    mrc_same=$(main_same_names "$mrc_steps" "$(printf '%s\n' "$mrc_out" | main_failed_checks)")
  fi
  # A failed test whose name starts with a file that main holds is run there too.
  for mrc_file in $(printf '%s\n' "$mrc_tests" | awk '{ print $1 }' | sort -u | head -n 5); do
    [ -f "$wt/$mrc_file" ] || continue
    mrc_left=$(( mrc_end - $(date +%s) )); [ "$mrc_left" -gt 0 ] || break
    mrc_ran=$(cd "$wt" && timeout -k 5 "$mrc_left" $test_one "$mrc_file" 2>&1) || true
    mrc_hit=$(main_same_names "$mrc_tests" "$(failed_tests_from_log "$mrc_ran")")
    [ -z "$mrc_hit" ] || { mrc_same=$(printf '%s\n%s' "$mrc_same" "$mrc_hit" | sed '/^$/d'); mrc_out=$(printf '%s\n%s' "$mrc_out" "$mrc_ran"); }
  done
  if [ -z "$mrc_same" ]; then
    [ "$(date +%s)" -lt "$mrc_end" ] || say "Main could not be answered in the time allowed, so the batch is read as it would be without asking."
    return 0
  fi
  main_same=yes
  mrc_why=$(printf '%s' "$mrc_same" | tr '\n' ';' | sed 's/;$//; s/;/; /g')
  command -v self_issue_say >/dev/null 2>&1 || . "$here/self-issue-lib.sh"
  mrc_run=$(latest_run "$1"); mrc_id=${mrc_run%%	*}
  # The output goes in whole enough to name the files at fault: the queue picks the change that mends them from it.
  mrc_body=$(printf 'The queue ran on main alone what a batch had just failed, and main fails it too: %s.\n\nNo change in that batch is blamed, split off or held. A pull request that fixes main lands first and alone.%s\n\nWhat main says:\n%s\n' \
    "$mrc_why" "${mrc_id:+ The batch's run: https://github.com/${GITHUB_REPOSITORY:-$(gh api "repos/{owner}/{repo}" --jq .full_name 2>/dev/null | tr -d '\r')}/actions/runs/$mrc_id}" \
    "$(printf '%s\n' "$mrc_out" | grep -v '^Passed:' | head -n 60 | cut -c1-300)")
  mrc_new=$(self_issue_say main-red "main is red" "$mrc_body" ci-red "$(state_label ready "$(project_label_form)")" 2>/dev/null | cut -d' ' -f1)
  [ -z "$mrc_new" ] || printf '%s\n' "$mrc_new" > "$flaky_dir/main-red-$mrc_sha" 2>/dev/null || true
  say "Main itself fails what this batch failed ($mrc_why), so no change is blamed${mrc_new:+; the red-main issue is #$mrc_new}."
  return 0
}
