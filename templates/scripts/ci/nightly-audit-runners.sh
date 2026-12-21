# The nightly audit's look at the runners, sourced by scripts/ci/nightly-audit.sh: it sets `runner` to what
# is wrong with them, or leaves it empty.

# Runners, once a night, from a runner: this replaced the hourly
# hosted Runner watch, which in a private repository whose hosted
# minutes are used up failed at every schedule. A run queued over
# ten minutes, a runner offline (needs RUNNER_WATCH_TOKEN, with
# Administration: read), and hosted runs GitHub would not start.
runner=""
if [ -f scripts/ci/run-lib.sh ]; then
  . scripts/ci/run-lib.sh
  runs=$(gh api "repos/$GH_REPO/actions/runs?per_page=50" \
    --jq '.workflow_runs[] | [.id, .name, .head_branch, .status, (.created_at | fromdate)] | @tsv' 2>/dev/null || true)
  stuck=$(stuck_runs "$runs" "$(date +%s)" 10)
  if [ -n "$stuck" ]; then
    runner=$(printf 'Runs queued for more than ten minutes, which usually means no runner is picking them up:\n%s' \
      "$(printf '%s\n' "$stuck" | awk -F'\t' '{ printf "- %s on %s, queued %s minutes (run %s)\n", $2, $3, $4, $1 }')")
  fi
  # The build machines alone are counted and said: never the sign-off place (signoff-lib.sh), which idles.
  build_only() { if [ -f scripts/ci/signoff-lib.sh ]; then (. scripts/ci/signoff-lib.sh; signoff_build_runners "$1" "$(signoff_marks)"); else printf '%s\n' "$1"; fi; }
  if [ -n "$ADMIN_TOKEN" ]; then
    problems=$(runner_problems "$(build_only "$(GH_TOKEN="$ADMIN_TOKEN" gh api "repos/$GH_REPO/actions/runners" \
      --jq '.runners[] | [.name, .status, (.busy | tostring), ([.labels[].name] | join(","))] | @tsv' 2>/dev/null || true)")")
    if [ -n "$problems" ]; then runner=$(printf '%s\n\n%s' "$runner" "$problems" | sed '/./,$!d'); fi
    # A queued Queue drain whose own runs-on label matches no registered runner: a
    # QUEUE_RUNS_ON written as a list can name a machine nobody has (#2817).
    if [ -f scripts/ci/drain-unmatched-lib.sh ]; then
      . scripts/ci/drain-unmatched-lib.sh
      drain_runs=$(printf '%s\n' "$runs" | awk -F'\t' '$2 == "Queue drain" && ($4 == "queued" || $4 == "waiting" || $4 == "requested") { print $1 }')
      if [ -n "$drain_runs" ]; then
        runner_labels=$(GH_TOKEN="$ADMIN_TOKEN" gh api "repos/$GH_REPO/actions/runners" --jq '[.runners[].labels[].name] | join(",")' 2>/dev/null || true)
        for dr in $drain_runs; do
          job_labels=$(gh api "repos/$GH_REPO/actions/runs/$dr/jobs" --jq '[.jobs[0].labels[]] | join(",")' 2>/dev/null || true)
          drain_unmatched=$(drain_unmatched_label "$job_labels" "$runner_labels")
          if [ -n "$drain_unmatched" ]; then runner=$(printf '%s\n\n- %s' "$runner" "$(drain_unmatched_line "$drain_unmatched")" | sed '/./,$!d'); break; fi
        done
      fi
    fi
  fi
  # One runner kept for the batch and main, where ci.yml keeps one:
  # the merge queue sets the labels; say when it cannot, or when
  # none is kept or none carries the label.
  if grep -q 'vars.CI_KEEP_RUNNER' .github/workflows/ci.yml 2>/dev/null && [ -f scripts/ci/batch-lib.sh ]; then
    . scripts/ci/batch-lib.sh
    kept=""
    [ "$KEEP_RUNNER" != off ] || kept="The merge queue's token cannot manage this repository's runners, so no runner is kept for the batch and main and pull requests take any runner; give the queue's token Administration: write."
    if [ -z "$kept" ] && [ -n "$ADMIN_TOKEN" ]; then
      kept=$(runner_label_problem "$(build_only "$(GH_TOKEN="$ADMIN_TOKEN" gh api "repos/$GH_REPO/actions/runners" \
        --jq '.runners[] | [.id, .name, .status, ([.labels[].name] | join(","))] | @tsv' 2>/dev/null || true)")")
    fi
    if [ -n "$kept" ]; then runner=$(printf '%s\n\n- %s' "$runner" "$kept" | sed '/./,$!d'); fi
  fi
  # The last sign-off step never stands behind a test: where ci.yml gives it a place of its own and the
  # place is on, say how many recent runs it waited more than a minute after the tests. Only a sign-off
  # that ran is counted, never one cancelled while it waited; a project with no place hears nothing.
  if [ "$SIGNOFF_RUNNER" = on ] && grep -q 'vars.CI_SIGNOFF_RUNNER' .github/workflows/ci.yml 2>/dev/null && [ -f scripts/ci/signoff-lib.sh ]; then
    . scripts/ci/signoff-lib.sh
    so_rows=""
    for so in $(gh api "repos/$GH_REPO/actions/workflows/ci.yml/runs?event=pull_request&status=completed&per_page=20" --jq '.workflow_runs[].id' 2>/dev/null || true); do
      so_lag=$(signoff_lag "$(gh api "repos/$GH_REPO/actions/runs/$so/jobs?per_page=100" \
        --jq '.jobs[] | [.name, ((.completed_at // "") | if . == "" then "" else fromdate end), (.conclusion // "")] | @tsv' 2>/dev/null || true)")
      so_rows=$(printf '%s\n%s\t%s' "$so_rows" "$so" "$so_lag")
    done
    so_line=$(signoff_slow_line "$(signoff_slow_runs "$so_rows" 60)")
    if [ -n "$so_line" ]; then runner=$(printf '%s\n\n- %s' "$runner" "$so_line" | sed '/./,$!d'); fi
  fi
  # The sign-off place's setting disagrees with the machines: the app could not write it (it lacks the
  # permission to change repository variables). Said with the step that mends it; nothing when they agree.
  if [ -n "$ADMIN_TOKEN" ] && [ -f scripts/ci/signoff-lib.sh ]; then
    so_unkept=$(
      . scripts/ci/signoff-lib.sh
      so_marks=$(signoff_marks)
      [ -n "$so_marks" ] || exit 0
      so_all=$(GH_TOKEN="$ADMIN_TOKEN" gh api "repos/$GH_REPO/actions/runners" \
        --jq '.runners[] | [.id, .name, .status, ([.labels[].name] | join(","))] | @tsv' 2>/dev/null) || exit 0
      signoff_unkept_line "$so_all" "$so_marks" "$SIGNOFF_RUNNER"
    ) || so_unkept=""
    if [ -n "$so_unkept" ]; then runner=$(printf '%s\n\n- %s' "$runner" "$so_unkept" | sed '/./,$!d'); fi
  fi
  failed=$(gh api "repos/$GH_REPO/actions/runs?status=failure&per_page=5" --jq '.workflow_runs[].check_suite_id' 2>/dev/null || true)
  notes=""
  for cs in $failed; do
    for cr in $(gh api "repos/$GH_REPO/check-suites/$cs/check-runs" --jq '.check_runs[0].id' 2>/dev/null); do
      notes="$notes$(gh api "repos/$GH_REPO/check-runs/$cr/annotations" --jq '.[].message' 2>/dev/null || true)
"
    done
  done
  quota=$(quota_gone "$notes")
  if [ -n "$quota" ]; then runner=$(printf '%s\n\n- %s' "$runner" "$quota" | sed '/./,$!d'); fi
fi
