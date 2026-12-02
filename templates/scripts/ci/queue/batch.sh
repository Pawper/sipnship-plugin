#!/bin/sh
# Batch mode: the integration branch built in its own worktree, the
# packages linked or installed there, the type-check, the one full run, and
# the merge. Sourced by scripts/ci/merge-queue.sh; functions only.

# The batch as it changes shape, for publish-state.sh (spec 001): one line
# per fact in batch.state ("stage\tS", "branch\tB", "pr\tN", "run\tID",
# "member\tN\tTITLE\tSTATE", "dropped\tN\tTITLE\tWHY"); later lines win.
# batch_note writes one; batch_moment publishes it, at most once a minute,
# and a moment held back by that minute goes with the next look.
batch_note() {
  bn_line=""
  for bn_f in "$@"; do bn_line="$bn_line${bn_line:+	}$(printf '%s' "$bn_f" | tr '\t\r\n' '   ')"; done
  printf '%s\n' "$bn_line" >> "$flaky_dir/batch.state" 2>/dev/null || true
}
batch_moment() { batch_note stage "$1"; publish_now batch; }
# batch_out PR WHAT WHY: a member that does not go in, said and published.
batch_out() {
  batch_line "$1" "$2" "$3"
  batch_note dropped "$1" "$(pr_field "$1" 3)" "$2${3:+: $3}"
  publish_now batch
}

# typecheck_ok (used here, and by the base check before the batch starts) now
# lives in queue/tc-cache.sh, sourced by merge-queue.sh alongside this file.

# Every package the checkout needs (ensure_modules, ensure_workspace, and
# their linking and hashing helpers) is its own unit of change, sourced here.
. "$here/queue/checkout.sh"

# An earlier batch pull request still open is superseded by this one; close
# it with a comment rather than leave it next to the new one.
close_pr() { # NUMBER REASON
  queue_note_post "$1" "$2" >/dev/null 2>&1 || true
  gh_write api -X PATCH "repos/{owner}/{repo}/pulls/$1" -f state=closed >/dev/null 2>&1 && echo "closed batch PR #$1: $2"
}

# gather_look: read the open changes aimed at the base once, for the gathering
# batch (spec 009): "pending<TAB>N" for how many are still in their quick checks,
# then "ready<TAB>NUMBER" for each whose checks passed and that is not a draft
# and not a batch itself. One REST list, one rollup each.
gather_look() {
  gl_pend=0; gl_ready=""
  gl_list=$(gh api "repos/{owner}/{repo}/pulls?state=open&per_page=100" --jq '.[] | select(.draft == false and .base.ref == "'"$base"'" and ((.body // "") | (contains("<!-- merge-queue:batch -->") or startswith("One integration run for the pull requests below")) | not)) | "\(.number):\(.head.sha)"' 2>/dev/null | tr -d '\r') || gl_list=""
  for gl_row in $gl_list; do
    gl_n=${gl_row%%:*}; gl_s=${gl_row#*:}
    case "$(pr_rollup "$gl_s")" in green) gl_ready="$gl_ready $gl_n" ;; pending) gl_pend=$((gl_pend + 1)) ;; esac
  done
  printf 'pending\t%s\n' "$gl_pend"
  for gl_n in $gl_ready; do printf 'ready\t%s\n' "$gl_n"; done
}

# queue_batch: the --batch mode, run by merge-queue.sh once the lock is taken.
queue_batch() {
b_begin=$(gitb ls-remote origin "refs/heads/$base" 2>/dev/null | cut -f1)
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
if [ -n "$typecheck" ] && ! tc_base_ok "$wt" "$(git -C "$wt" ls-files)"; then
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
for pr in $prs; do fetch_pr_head "$pr" "$wt" >/dev/null || true; done
# The owner console reads this line to show which pull requests are being
# test-merged; it is cleared when the pairing ends.
printf 'checking %s\n' "$(printf '%s ' $prs | sed 's/ $//')" > "$flaky_dir/now" 2>/dev/null || true
pairs=""
for a in $prs; do for b in $prs; do
  [ "$a" -lt "$b" ] || continue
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
    batch_line "$pr" "left for later" "conflicts with #$with, which goes in this batch"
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
b_total=$(printf '%s\n' $prs | grep -c .)
b_merged=0
# The batch branch is cut: its members in order, the first the anchor.
: > "$flaky_dir/batch.state" 2>/dev/null || true
batch_note branch "$branch"
for pr in $prs; do batch_note member "$pr" "$(pr_field "$pr" 3)" planned; done
batch_moment cut; requests_waiting "$prs"
# The batch takes changes until its run really starts (spec 009): the first pass is the list the queue was given;
# each later pass is the changes that finished their quick checks meanwhile. A halving's halves are fixed sets.
gather_todo=$prs; gather_have=""; gather_first=""
while [ -n "$gather_todo" ]; do
gather_have="$gather_have $gather_todo"
for pr in $gather_todo; do
  printf 'building %s %s %s %s\n' "$b_merged" "$b_total" "$pr" "$(printf '%s ' $prs | sed 's/ $//')" > "$flaky_dir/now" 2>/dev/null || true
  hw=$(pr_held "$pr")
  if [ -n "$hw" ]; then batch_out "$pr" "left out" "$hw"; continue; fi
  # Read fresh, not from the cache: a pull request merged or closed since
  # the list was made has nothing left to merge.
  pst=$(gh api "repos/{owner}/{repo}/pulls/$pr" --jq '"\(.state) \(.merged)"' 2>/dev/null || true)
  case "$pst" in
    "closed true") batch_out "$pr" "skipped" "already merged"; continue ;;
    closed*) batch_out "$pr" "skipped" "closed"; continue ;;
  esac
  why=$(folder_blocks "$pr"); [ -n "$why" ] || why=$(migration_blocks "$pr"); [ -n "$why" ] || why=$(release_blocks "$pr" "$wt"); [ -n "$why" ] || [ "$b_total" -le 1 ] || why=$(runs_on_blocks "$pr" "$wt") # QUEUE.md, "A change that moves runs-on" (#2937)
  if [ -n "$why" ]; then batch_out "$pr" "refused" "$why"; continue; fi
  # Merge the head the pull request reports: from its pull ref, or from
  # its branch when GitHub's pull ref lags behind.
  head=$(fetch_pr_head "$pr" "$wt") || { batch_out "$pr" "left for later" "$fph_why"; continue; }
  title=$(pr_field "$pr" 3); [ -n "$title" ] || title="PR $pr"
  if ! git -C "$wt" merge -q --no-ff --no-edit -m "Merge PR #$pr into $branch: $title" "$head" >/dev/null 2>&1; then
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
        echo "  #$pr conflicted only in generated files; took either side. No rebuild: line in scripts/ci/generated-paths.txt, so the batch's full run must prove them."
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
  # A merge that joins template changes makes a version nobody hashed:
  # derive the known-hashes list again and commit it before the run.
  kr_line=$(known_refresh "$wt" "$good")
  [ -z "$kr_line" ] || batch_line "$pr" "merged" "$kr_line"
  # The same for the shipped manifest (#3083): it goes stale the same way,
  # and is regenerated rather than left for an agent to notice.
  mr_line=$(manifest_refresh "$wt" "$good")
  [ -z "$mr_line" ] || batch_line "$pr" "merged" "$mr_line";   b_lap "#$pr: merge and bookkeeping"
  changed=$(gitb -C "$wt" diff --name-only "origin/$base...$head")
  # a member that changes dependencies gets them installed before its check
  case "
$changed" in *"
package-lock.json"*|*"/package-lock.json"*|*"pnpm-lock.yaml"*|*"yarn.lock"*|*"
package.json"*|*"/package.json"*) ensure_modules ;; esac
  if [ -n "$typecheck" ] && ! typecheck_ok "$changed" "$wt"; then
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
  gh run list --branch "$(pr_field "$pr" 1)" --json databaseId,status -q '.[] | select(.status != "completed") | .databaseId' 2>/dev/null \
    | while read -r id; do
      [ -n "$id" ] || continue
      gh_write run cancel "$id" >/dev/null 2>&1 || true
      sleep 5
      [ "$(gh api "repos/{owner}/{repo}/actions/runs/$id" --jq .status 2>/dev/null)" = completed ] || gh_write api -X POST "repos/{owner}/{repo}/actions/runs/$id/force-cancel" >/dev/null 2>&1 || true
    done;   b_lap "#$pr: cancelling its own CI run"
  good=$(git -C "$wt" rev-parse HEAD)
  carried="$carried$pr	$title
"
  refs="$refs$(carried_refs "$(gh api "repos/{owner}/{repo}/pulls/$pr" --jq '.body // ""' 2>/dev/null)" "$pr")
"
  batch_line "$pr" "merged into the batch"; batch_note member "$pr" "$title" merged; batch_moment building; requests_waiting "$prs"
  b_merged=$((b_merged + 1))
done
[ -n "$gather_first" ] || [ -z "$carried" ] || gather_first=$(date +%s)
gather_todo=""
if [ -n "$gather_first" ] && [ -z "${QUEUE_HALVING:-}" ]; then
  while :; do
    gl_out=$(gather_look)
    gather_todo=$(gather_late "$(printf '%s\n' "$gl_out" | sed -n 's/^ready\t//p')" "$gather_have")
    [ -z "$gather_todo" ] || { b_total=$((b_total + $(printf '%s\n' $gather_todo | grep -c .))); break; }
    [ "$(gather_step "$(printf '%s\n' "$gl_out" | sed -n 's/^pending\t//p')" "$gather_first" "$(date +%s)")" = wait ] || break
    batch_moment gathering; sleep "${QUEUE_GATHER_SLEEP:-30}"
  done
fi
done
: > "$flaky_dir/now" 2>/dev/null || true

# One member is not a batch: GitHub refused a one-member batch pull request because its required check had not run yet,
# and the member's own green run already proves it. Merge it serially instead, but not inside a red batch's halving: there
# a half that is one change gets its own full run, since its pull request checks do not run the tests.
if [ -n "$carried" ] && [ -z "${QUEUE_HALVING:-}" ] && [ "$(printf '%s\n' "$carried" | grep -c .)" -eq 1 ]; then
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

if [ -f "$wt/status/build.sh" ]; then
  (cd "$wt" && sh status/build.sh) >/dev/null
  if ! gitb -C "$wt" diff --quiet -- STATUS.md; then
    git -C "$wt" add STATUS.md && git -C "$wt" commit -q -m "Rebuild the status page for $branch"
  fi
fi

gh api "repos/{owner}/{repo}/pulls?state=open&per_page=100" --jq '.[] | select((.body // "") | (contains("<!-- merge-queue:batch -->") or startswith("One integration run for the pull requests below"))) | .number' 2>/dev/null \
  | while read -r old; do if [ -n "$old" ]; then close_pr "$old" "Superseded by a new batch from the queue; its members are carried there if still green."; fi; done

git -C "$wt" push -q -u origin "$branch"
body=$(batch_pr_body "$carried" "$refs")
batch_pr=$(gh_write api -X POST "repos/{owner}/{repo}/pulls" -f base="$base" -f head="$branch" -f title="Batch $day: $(printf '%s' "$carried" | wc -l | tr -d ' ') pull requests" -f body="$body" --jq .number 2>"$gh_err") || { rate_stop; echo "Could not open the batch pull request: $(head -n 1 "$gh_err" 2>/dev/null). The branch $branch is pushed; open it by hand or run the batch again."; exit 1; }
echo "batch PR #$batch_pr opened; waiting for the one full CI run"; ci_dispatch "$branch"
batch_note pr "$batch_pr"; batch_note started "$(date +%s)" "$(printf '%s\n' "$carried" | grep -c .)"; batch_moment testing
echo "$(gather_row "$(printf '%s\n' "$carried" | grep -c .)" "$(date '+%-I:%M %p' 2>/dev/null || date '+%H:%M')")"
batch_sha=$(git -C "$wt" rev-parse HEAD)
batch_ok=no
bt_run_begin=$(date +%s)  # the batch's run, timed for Cost (spec 005); read by publish-state.sh
# The members, so a request read during the run knows which classes it runs.
printf '%s\n' "$carried" | cut -f1 > "$flaky_dir/batch.members" 2>/dev/null || true
if [ "$have_lock" = yes ]; then trap ': > "$flaky_dir/batch.members" 2>/dev/null; queue_exit' EXIT; else trap 'queue_child_exit; : > "$flaky_dir/batch.members" 2>/dev/null' EXIT; fi
batch_cancel_tries=0
if batch_first_wait; then batch_ok=yes
else
  # A job cancelled before a runner took it, or stopped to make room, fails the required check without anything
  # being wrong: re-run the failed and cancelled jobs and wait again, up to QUEUE_CANCEL_RETRIES times (default 2,
  # batch_cancel_step), rather than close a good batch after only one more try than it needed. A job cancelled after
  # one of its own steps failed already reads as the failure it is (check_lines, job_real_outcome), so a real
  # failure that cancelled its siblings is never re-run here, and the loop never runs for one.
  while [ "$batch_ok" != yes ]; do
    bc_roll=$(rest_rollup_named "$(check_lines "$batch_sha" 2>/dev/null)" "${QUEUE_SUMMARY_CHECK:-CI passed}")
    [ "$(batch_cancel_step "$bc_roll" "$batch_cancel_tries" "${QUEUE_CANCEL_RETRIES:-2}")" = retry ] || break
    batch_cancel_tries=$((batch_cancel_tries + 1))
    run=$(latest_run "$branch"); run_id=${run%%	*}
    [ -n "$run_id" ] && gh_write run rerun "$run_id" --failed >/dev/null 2>&1 || break
    echo "The batch's checks were stopped before they finished, with nothing wrong so far (try $batch_cancel_tries of ${QUEUE_CANCEL_RETRIES:-2}); re-ran them and waiting again."
    sleep 30
    if wait_for_run "$batch_pr" "$branch" && wait_required "$batch_sha"; then batch_ok=yes; fi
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
    for pr in $dropped; do serial_one "$pr"; done
    exit 0
  fi
  close_pr "$batch_pr" "$(batch_closed_say "$(check_lines "$batch_sha" 2>/dev/null)" "${QUEUE_SUMMARY_CHECK:-CI passed}")"
  batch_red "$branch" "$carried" "$dropped"
fi
wait_quiet_main batch; batch_members_open "$batch_pr" "$carried" || { batch_closed_lines "$carried"; exit 0; }
merged_sha=$(gh_write api -X PUT "repos/{owner}/{repo}/pulls/$batch_pr/merge" -f merge_method=merge --jq .sha 2>"$gh_err") || { rate_stop; echo "GitHub refused the batch merge: $(head -n 1 "$gh_err" 2>/dev/null). Nothing merged; run the batch again."; exit 1; }
echo "batch PR #$batch_pr merged into $base with a merge commit"; ci_dispatch "$base"
batch_moment landed
# GitHub can show a carried pull request as "closed, not merged", which
# reads as abandoned. Say on each where it went.
for pr in $(printf '%s' "$carried" | cut -f1); do
  queue_note_post "$pr" "Merged into $base in batch #$batch_pr (commit ${merged_sha:-unknown}), with its history kept. GitHub may show this pull request as closed rather than merged; its changes are on $base." >/dev/null 2>&1 || true
  echo "#$pr merged via batch #$batch_pr"; settle_merged "$pr"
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
