#!/bin/sh
# Reading a CI run and waiting for it: the run, its jobs, the required
# check, the runners, a diagnosis, the flaky record. Sourced by
# scripts/ci/merge-queue.sh; functions only.
[ -z "${here:-}" ] || [ ! -f "$here/queue/stranded.sh" ] || . "$here/queue/stranded.sh" # stranded_restart (#4139)
# latest_run BRANCH -> "id<TAB>status<TAB>conclusion": the newest run of the
# CI workflow on the branch (QUEUE_CI_WORKFLOW, default ci.yml). The newest
# run of any workflow was once a quick side workflow that finished first
# and read as green, and GitHub refused the merge twice: "Required status
# check CI passed is expected".
latest_run() {
  gh run list --branch "$1" --workflow "${QUEUE_CI_WORKFLOW:-ci.yml}" --limit 1 --json databaseId,status,conclusion --jq '.[0] | "\(.databaseId)\t\(.status)\t\(.conclusion // "")"' 2>"$gh_err" || true
}

jobs_of() { # RUN_ID -> one job per line for run_verdict
  gh run view "$1" --json jobs --jq '.jobs[] | [.name, .status, (.conclusion // ""), (.startedAt // ""), .databaseId] | @tsv' 2>/dev/null \
  | while IFS="$tab" read -r name status conc started jobid; do
    conc=$(job_real_outcome "$jobid" "$conc")
    # Annotations: for a job still waiting (an outage) and for one that
    # failed with no step run (a billing refusal says so only there).
    ann=""
    if [ "$status" != "completed" ] || [ "$conc" = failure ] || [ "$conc" = startup_failure ]; then
      ann=$(gh api "repos/{owner}/{repo}/check-runs/$jobid/annotations" --jq '[.[].message] | join("; ")' 2>/dev/null | tr '\t\n' '  ')
    fi
    printf '%s\t%s\t%s\t%s\t%s\n' "$name" "$status" "$conc" "$(iso_epoch "$started")" "$ann"
  done
}

# main_state: green or red as main's last gate saw it (gate.sh last: the
# newest scheduled CI run whose tests ran), unknown when no gate has run
# or it cannot be read. Main gets no run per landing, so its push runs are
# not its record.
main_state() {
  gate_main_state "$(sh "$here/gate.sh" last 2>/dev/null | tr -d '\r')"
}

# idle_runners: "yes" when build machines (build_runners: never the sign-off
# place) are online and none is busy, "no" otherwise, "unknown" when unread.
idle_runners() {
  ir=$(GH_TOKEN="${ADMIN_TOKEN:-${GH_TOKEN:-}}" build_runner_counts | cut -f1,2)
  [ -n "$ir" ] || { echo unknown; return 0; }
  if [ "${ir%%	*}" -gt 0 ] 2>/dev/null && [ "${ir#*	}" = 0 ]; then echo yes; else echo no; fi
}

# required_on SHA: the required check's state on one commit.
required_on() {
  line_required "$(gh api "repos/{owner}/{repo}/commits/$1/check-runs?per_page=100" --jq '.check_runs[] | "\(.name)\t\(.status)\t\(.conclusion // "")"' 2>/dev/null)" "$1"
}

# wait_required SHA: poll the required check on SHA every thirty seconds
# until it passes (0) or fails (1), or the wait runs out (3). A green
# workflow run is not enough: the check must exist on this commit.
wait_required() {
  wr_start=$(date +%s)
  while :; do
    case "$(required_on "$1")" in
      passed) return 0 ;;
      failed) echo "The required check \"${QUEUE_SUMMARY_CHECK:-CI passed}\" failed on $1."; return 1 ;;
    esac
    if [ $(( $(date +%s) - wr_start )) -gt $((wait_minutes * 60)) ]; then
      echo "The required check \"${QUEUE_SUMMARY_CHECK:-CI passed}\" has not passed on $1 after $wait_minutes minutes; giving up for now."
      return 3
    fi
    sleep 30
  done
}

# online_runners: how many build machines are online, or "unknown".
# The owner's token can read them; ADMIN_TOKEN is used when set.
online_runners() {
  or_n=$(GH_TOKEN="${ADMIN_TOKEN:-${GH_TOKEN:-}}" build_runner_counts | cut -f1)
  [ -n "$or_n" ] && echo "$or_n" || echo unknown
}

# runner_labels_keep: at each drain's round, where ci.yml keeps a runner (vars.CI_KEEP_RUNNER), the kept
# machines lack the pr label and CI_KEEP_RUNNER is on; no write when they are already so. A token that cannot
# manage runners turns it off, and runner-labels says why for the published state. A project that keeps none
# ("never", keep_none), or whose setting could not be read (keep_var_unread), gets no label, no loan and no write to the variable: only the sign-off place is handled.
runner_labels_keep() {
  grep -q 'vars.CI_KEEP_RUNNER' .github/workflows/ci.yml 2>/dev/null || return 0
  rk_var=$(keep_var_read); keep_var_handed_note; keep_var_note "$rk_var" # an unread value is never written over (keep_runner_var)
  rk_ok=yes; : > "$flaky_dir/runner-labels" 2>/dev/null || true
  rk_list=$(gh_write api "repos/{owner}/{repo}/actions/runners?per_page=100" --jq '.runners[] | [.id, .name, .status, ([.labels[].name] | join(",")), (.busy | tostring)] | @tsv' 2>/dev/null) || rk_ok=no
  rk_all=$(printf '%s' "$rk_list" | tr -d '\r'); rk_list=$(signoff_build_runners "$rk_all" "$(signoff_marks)") # the sign-off place is no build machine
  signoff_runner_keep "$rk_ok" "$rk_all" # first, so an empty list still turns the sign-off place off
  ! { keep_none "$rk_var" || keep_var_unread "$rk_var"; } || { keep_none_apply; stranded_restart; return 0; } # the project asked for none, or its word could not be read: nothing kept, said and published
  [ "$rk_ok" = no ] || [ -n "$rk_list" ] || return 0 # no build machine registered: nothing to keep, and nothing to say
  if [ "$rk_ok" = yes ]; then
    # How many are kept follows how many changes wait green and whether a
    # batch is in its checks, read now from the open pull requests and CI's
    # green runs; a failed read counts none.
    rk_online=$(printf '%s\n' "$rk_list" | awk -F'\t' '$3 == "online" { c++ } END { print c + 0 }')
    rk_pulls=$(gh_write api "repos/{owner}/{repo}/pulls?state=open&per_page=100" --jq '.[] | [.number, (.draft | tostring), .head.sha, .head.ref, ((.body // "") | if contains("<!-- merge-queue:rush -->") then "rush" elif (contains("<!-- merge-queue:batch -->") or startswith("One integration run for the pull requests below")) then "batch" else "" end)] | @tsv' 2>/dev/null | tr -d '\r') || rk_pulls=""
    rk_runs=$(gh_write api "repos/{owner}/{repo}/actions/workflows/ci.yml/runs?event=pull_request&status=success&per_page=100" --jq '.workflow_runs[].head_sha' 2>/dev/null | tr -d '\r') || rk_runs=""
    rk_green=$(green_waiting "$rk_pulls" "$rk_runs"); rk_landing=$(landing_now "$rk_pulls")
    # The ten-minute keep tick (keep.sh) runs only when no drain is owed, so changes waiting green are then a line
    # that is not moving, and are no reason to keep more machines (#3642).
    rk_stuck=${KEEP_LINE_STUCK:-}; rk_gcount=$rk_green; [ "$rk_stuck" != yes ] || rk_gcount=0
    rk_want=$(keep_count "$rk_online" "$rk_gcount" "$rk_landing"); rk_why=$(if [ "$rk_stuck" = yes ]; then keep_why_stuck "$rk_online" "$rk_green" "$rk_landing"; else keep_why "$rk_online" "$rk_green" "$rk_landing"; fi)
    keep_idle_apply # a kept machine free ten minutes while checks wait goes back to them (#2906)
    [ "$rk_why" = "${rk_last_why:-}" ] || say "runners: $rk_why" # called again at each round of a drain, so said only when the reason changed (#2856)
    rk_last_why=$rk_why
    rk_plan=$(runner_label_plan "$rk_list" "$rk_want")
    kept_say "$rk_want" "${rk_lent:-0}" > "$flaky_dir/runner-kept" 2>/dev/null || true
    while IFS="$tab" read -r rk_do rk_id rk_name; do
      [ -n "$rk_do" ] || continue
      if [ "$rk_do" = add ]; then gh_write api -X POST "repos/{owner}/{repo}/actions/runners/$rk_id/labels" -f "labels[]=$KEEP_LABEL" >/dev/null 2>&1 || rk_ok=no
      else gh_write api -X DELETE "repos/{owner}/{repo}/actions/runners/$rk_id/labels/$KEEP_LABEL" >/dev/null 2>&1 || rk_ok=no; fi
      [ "$rk_ok" = no ] || say "runners: $([ "$rk_do" = add ] && echo "gave $rk_name the $KEEP_LABEL label for pull requests" || echo "kept $rk_name for the batch and main")."
    done <<RKPLAN
$rk_plan
RKPLAN
    # The kept machines also carry "kept", so a batch's jobs ask for them by name; planned from the labels just set.
    rk_kplan=$(kept_label_plan "$(plan_applied "$rk_list" "$rk_plan")")
    while IFS="$tab" read -r rk_do rk_id rk_name; do
      [ -n "$rk_do" ] || continue
      if [ "$rk_do" = add ]; then gh_write api -X POST "repos/{owner}/{repo}/actions/runners/$rk_id/labels" -f "labels[]=$KEPT_LABEL" >/dev/null 2>&1 || rk_ok=no
      else gh_write api -X DELETE "repos/{owner}/{repo}/actions/runners/$rk_id/labels/$KEPT_LABEL" >/dev/null 2>&1 || rk_ok=no; fi
    done <<RKKPLAN
$rk_kplan
RKKPLAN
    keep_lent_apply # the lent machines join the Machines list, each as lent
  fi
  rk_set=$(keep_runner_var "$rk_ok" "$rk_var")
  if [ -n "$rk_set" ] && ! set_repo_var CI_KEEP_RUNNER "$rk_set"; then rk_set="$rk_set (could not set it)"; fi
  [ -z "$rk_set" ] || say "runners: CI_KEEP_RUNNER is $rk_set."
  if [ "$rk_ok" = no ]; then
    # The labels stay wherever they were last left, and a variable that could not be set keeps asking for them,
    # so the drain says in plain words what that costs and how the queue is given the right (#3003).
    rk_on=$(printf '%s\n' "$rk_list" | awk -F'\t' '$3 == "online" { c++ } END { print c + 0 }')
    rk_kn=$(printf '%s\n' "$rk_list" | awk -F'\t' -v k="$KEPT_LABEL" '$3 == "online" && index("," $4 ",", "," k ",") > 0 { c++ } END { print c + 0 }')
    [ -n "$rk_list" ] || { rk_on=""; rk_kn=""; }
    rk_words=$(keep_cannot_words "$rk_on" "$rk_kn")
    printf 'cannot\t%s\n' "$rk_words" > "$flaky_dir/runner-labels"
    [ "${rk_cannot_said:-}" = "$rk_words" ] || say "runners: $rk_words"
    rk_cannot_said=$rk_words
  fi
  stranded_restart; return 0 # the labels may just have moved under jobs already waiting (#4139)
}

# idle_runner_count: how many self-hosted runners are online and free, 0
# when they cannot be read. run_verdict counts them ("queued while 2 of our
# runners were idle"); idle_runners above answers yes or no. One name for
# both readings left the second definition shadowing the first, so every
# caller that asked for yes or no was handed a count and never matched: the
# wait on main held a merge for a run GitHub had never handed over (#2772).
idle_runner_count() { irc=$(build_runner_counts | cut -f3); echo "${irc:-0}"; } # build machines only: the sign-off place idles

github_status() { # one line when GitHub says Actions is degraded, else nothing
  githubstatus_verdict "$(curl -s --max-time 5 https://www.githubstatus.com/api/v2/components.json 2>/dev/null)"
}

# diagnose RUN_ID -> prints one plain line about the run and returns:
# 0 green, 1 failed, 2 pending, 3 outage, 4 canceled
diagnose() {
  d_jobs=$(jobs_of "$1")
  d_verdict=$(run_verdict "$d_jobs" "$(date +%s)" "$(idle_runner_count)")
  case "$d_verdict" in
    green) return 0 ;;
    pending) return 2 ;;
    billing:*)
      billing_line "the job(s) ${d_verdict#billing: }" | tr -d '\n'; echo
      return 1 ;;
    outage:*)
      gs=$(github_status)
      echo "GitHub Actions is down, not your code: ${d_verdict#outage: }${gs:+ ($gs)}"
      return 3 ;;
    canceled:*)
      echo "The run you are waiting on was canceled (${d_verdict#canceled: }); re-running it."
      return 4 ;;
    failed:*)
      echo "CI failed: ${d_verdict#failed: }"
      return 1 ;;
  esac
}

# record_flaky PR RUN_ID RESULT: keep the per-test record. On a failure,
# the failing tests are read from the run's log; on a pass, the tests that
# failed earlier on this PR are marked passed, which is what a flake is.
record_flaky() {
  rf_log=""; [ -f "$flaky_dir/flaky.tsv" ] && rf_log=$(cat "$flaky_dir/flaky.tsv")
  rf_day=$(date +%Y-%m-%d)
  # The pull request's head and body now, to tell a flake from a fix: a
  # rule check on the body passes once the body is edited, with no push.
  rf_pr=$(gh api "repos/{owner}/{repo}/pulls/$1" --jq '.head.sha + "\n" + (.body // "")' 2>/dev/null | tr -d '\r')
  rf_head=$(printf '%s\n' "$rf_pr" | sed -n 1p)
  rf_body=$(printf '%s\n' "$rf_pr" | sed 1d | git hash-object --stdin 2>/dev/null)
  rf_result=$3
  if [ "$3" = failed ]; then
    rf_steps=$(gh api "repos/{owner}/{repo}/actions/runs/$2/jobs?per_page=100" --jq '.jobs[] | select(.conclusion == "failure") | .steps[]? | select(.conclusion == "failure") | .name' 2>/dev/null | tr -d '\r' | tr '\n;' '; ' | sed 's/;$//')
    rf_ctx=$(grep -v "^$1	" "$flaky_dir/flaky-context.tsv" 2>/dev/null || true)
    printf '%s\n%s\t%s\t%s\t%s\n' "$rf_ctx" "$1" "$rf_head" "$rf_body" "$rf_steps" | sed '/^$/d' > "$flaky_dir/flaky-context.tsv"
  fi
  if [ "$3" = failed ]; then
    tests=$(failed_tests_from_log "$(gh run view "$2" --log-failed 2>/dev/null)")
    # A class job that failed with no test named (a lost log, a runner
    # hiccup) is recorded by its job name, so a job that fails and then
    # passes on re-run is the same flake signal as a test.
    [ -n "$tests" ] || tests=$(jobs_of "$2" | awk -F'\t' '$3 == "failure" { print "job:" $1 }')
    tests=$(without_report_job "$tests" "${QUEUE_SUMMARY_CHECK:-CI passed}")
    [ -n "$tests" ] && echo "Failing tests:$(printf '%s\n' "$tests" | head -n 5 | tr '\n' ';' | sed 's/;$//')"
  else
    tests=$(printf '%s\n' "$rf_log" | awk -F'\t' -v pr="$1" '$2 == pr && $4 == "failed" { print $3 }' | awk '!seen[$0]++')
    # Passed after a push, a body edit, or a rule check alone: a fix, not a flake.
    if [ -n "$tests" ] && [ "$(retry_is_flake "$(awk -F'\t' -v pr="$1" '$1 == pr { l = $2 "\t" $3 "\t" $4 } END { print l }' "$flaky_dir/flaky-context.tsv" 2>/dev/null)" "$rf_head" "$rf_body")" = no ]; then rf_result=cleared; fi
  fi
  for t in $(printf '%s\n' "$tests" | tr ' ' '\001'); do
    t=$(printf '%s' "$t" | tr '\001' ' ')
    rf_log=$(flaky_log_add "$rf_log" "$rf_day" "$1" "$t" "$rf_result")
  done
  printf '%s\n' "$rf_log" > "$flaky_dir/flaky.tsv"
  command -v self_issue_say >/dev/null 2>&1 || . "$here/self-issue-lib.sh" # A test that flaked twice gets an issue, once.
  flaky_offenders "$rf_log" 2 | while IFS="$tab" read -r count test prs; do
    [ -n "$test" ] || continue
    grep -qxF "$test" "$flaky_dir/flaky-filed.txt" 2>/dev/null && continue
    self_issue_say "flaky-$(printf '%s' "$test" | cksum | cut -d' ' -f1)" "Flaky test: $test" \
      "This test failed and then passed on retry $count times, on pull requests $prs. The merge queue recorded it. An unreliable test is a bug, not weather: fix it or quarantine it with its own issue, do not re-run it again." \
      bug "$(state_label ready "$(project_label_form)")" >/dev/null 2>&1 \
      && { printf '%s\n' "$test" >> "$flaky_dir/flaky-filed.txt"; echo "Filed an issue for the flaky test $test ($count flakes on $prs)."; }
  done || true # an issue that could not be filed never ends the landing: it ended one silently, and nothing merged (#3153)
}

# wait_seen_end: a wait for a runner the queue saw has ended (or the queue
# stopped watching it); add it to .scratch/queue/waits.tsv. Local only.
wait_seen_end() {
  [ -n "${w_seen:-}" ] || return 0
  ws_now=$(date +%s)
  waits_append .scratch/queue/waits.tsv "$w_seen" "$w_job" "${w_busy:-0}" "${w_total:-0}" $(( (ws_now - w_seen + 59) / 60 )) || true
  w_seen=""
}

# wait_for_run PR BRANCH: wait for the branch's latest run, saying plainly
# what is happening. Returns 0 green, 1 red, 3 gave up, 4 a batch whose jobs ask for a machine none carries.
wait_for_run() {
  w_start=$(date +%s); outage_on=no; w_seen=""; w_why="" # w_why, on a 3: "down" (GitHub not starting runs) or "no-machine"; else time
  while :; do
    rate_guard
    run=$(latest_run "$2"); run_id=${run%%	*}
    rate_stop
    [ -n "$run_id" ] || { echo "No run found for $2 yet."; sleep 30; continue; }
    # The batch's full run has started: publish which run it waits on, then
    # its progress every five minutes, or sooner when a moment was held back.
    if [ "$2" = "${branch:-}" ] && grep -q '^pr	' "$flaky_dir/batch.state" 2>/dev/null; then
      if ! grep -qx "run	$run_id" "$flaky_dir/batch.state" 2>/dev/null; then batch_note run "$run_id"; batch_moment testing
      elif [ -s "$flaky_dir/publish.pending" ] || [ $(( $(date +%s) - $(cat "$flaky_dir/published.at" 2>/dev/null || echo 0) )) -ge 300 ]; then publish_now batch; fi
    fi
    # set -e ends the script at a bare failing assignment, so the code is
    # caught here: a pending run (2) once exited the queue with no word.
    code=0; msg=$(diagnose "$run_id") || code=$?
    [ -n "$msg" ] && echo "$msg"
    case $code in 0|1) wait_seen_end ;; esac; if [ "$code" -eq 3 ]; then w_why=down; else w_why=""; fi
    case $code in
      0) record_flaky "$1" "$run_id" passed
         if [ "$outage_on" = yes ] && [ -n "$QUEUE_OUTAGE_OFF" ]; then sh -c "$QUEUE_OUTAGE_OFF" && echo "Outage switch off again."; fi
         return 0 ;;
      1) record_flaky "$1" "$run_id" failed; return 1 ;;
      3) if [ "$outage_on" = no ] && [ -n "$QUEUE_OUTAGE_ON" ]; then sh -c "$QUEUE_OUTAGE_ON" && { outage_on=yes; echo "Outage switch on for this run."; }; fi ;;
      4) signoff_restart "$run_id" || gh_write run rerun "$run_id" >/dev/null 2>&1 || true ;; # a stopped sign-off: that job alone
    esac
    if [ $(( $(date +%s) - w_start )) -gt $((wait_minutes * 60)) ]; then
      echo "Waited $wait_minutes minutes for run $run_id; giving up for now. Run the queue again later."
      wait_seen_end
      return 3
    fi
    # Waiting on machines or on tests? Every two minutes, say how many jobs
    # are queued and how busy the runners are.
    w_tick=$(( ${w_tick:-0} + 1 ))
    if [ $(( w_tick % 4 )) -eq 0 ]; then
      jq_info=$(gh api "repos/{owner}/{repo}/actions/runs/$run_id/jobs?per_page=100" --jq '[.jobs[] | select(.status == "queued") | .name] | "\(length)\t\(join(", "))"' 2>/dev/null | tr -d '\r' || true)
      jq_counts=${jq_info%%	*}; [ -n "$jq_counts" ] || jq_counts=0
      rinfo=$(GH_TOKEN="${ADMIN_TOKEN:-${GH_TOKEN:-}}" build_runner_counts | cut -f1,2)
      [ -n "$rinfo" ] && queue_eta "$jq_counts" "${rinfo#*	}" "${rinfo%%	*}" "${QUEUE_JOB_MINUTES:-4}"
      # A batch whose jobs have waited ten minutes for a machine says which label it waits for (#3003): on the drain and on its card.
      if [ "$2" = "${branch:-}" ] && [ "$jq_counts" -gt 0 ] 2>/dev/null; then batch_label_wait "$run_id"; fi
      # A batch's full run is a tick too: a request takes effect within two minutes.
      if [ -s "$flaky_dir/batch.members" ]; then requests_tick batch; fi; [ "$2" != "${branch:-}" ] || [ ! -s "$flaky_dir/batch.members" ] || ! command -v turn_now >/dev/null 2>&1 || turn_now tick # only the batch's own run holds the rest (queue/turn.sh)
      # Keep each wait in the local log: when it began, which job, how busy.
      if [ "$jq_counts" -gt 0 ] 2>/dev/null; then
        [ -n "${w_seen:-}" ] || { w_seen=$(date +%s); w_job="run $run_id: ${jq_info#*	}"; }
        w_busy=${rinfo#*	}; w_total=${rinfo%%	*}
      else
        wait_seen_end
      fi
    fi
    # A batch asking for a label no online machine carries will never start: say so in minutes (rescue.sh).
    if [ "$2" = "${branch:-}" ] && [ $(( $(date +%s) - w_start )) -gt 180 ] && [ $(( ${w_tick:-0} % 4 )) -eq 0 ] && batch_unserved "$run_id"; then wait_seen_end; return 4; fi
    # A run still queued after five minutes with no runner online will not
    # start: say so and stop rather than wait out the hour.
    case "$run" in
      *"	queued	"*|*"	queued")
        if [ $(( $(date +%s) - w_start )) -gt 300 ] && [ "$(online_runners)" = 0 ]; then
          echo "Run $run_id has been queued for five minutes and no self-hosted runner is online. Your agent adds a runner, or you can ask for one from the dashboard; then run the queue again."
          wait_seen_end; w_why=no-machine
          return 3
        fi ;;
    esac
    sleep 30
  done
}

