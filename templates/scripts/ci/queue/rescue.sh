#!/bin/sh
# The drain's rescue of builds placed on a machine that went offline.
# Sourced by scripts/ci/merge-queue.sh, which calls drain_rescue every
# round, and by scripts/ci/place-rescue.sh, which runs it once on a place
# that is up; functions only. The rules are rescue_on, rescue_runs and
# rescue_skip (queue/rules-rescue.sh); this reads the facts and acts on the
# answer. With "My machines only", or no order saved, it reads one variable
# per drain and does nothing else.

# rescue_var NAME: a repository variable's value, from the environment when
# the workflow passed it, else read once over REST; nothing when unset.
rescue_var() {
  eval "rv_v=\${$1:-}"
  if [ -z "$rv_v" ]; then rv_v=$(gh_write api "repos/{owner}/{repo}/actions/variables/$1" --jq .value 2>/dev/null | tr -d '\r' || true); fi
  printf '%s' "$rv_v"
}

# rescue_finish: start again each run this drain cancelled, once its cancel
# has ended; a run still ending is tried again at the next call.
rescue_finish() {
  rf_left=""
  for rf_run in $rescue_pending; do
    rf_status=$(gh api "repos/{owner}/{repo}/actions/runs/$rf_run" --jq .status 2>/dev/null | tr -d '\r' || true)
    if [ "$rf_status" = completed ]; then
      if gh_write api -X POST "repos/{owner}/{repo}/actions/runs/$rf_run/rerun" >/dev/null 2>&1; then
        say "round ${round:-1}: started build run $rf_run again, so it finds a place that is up."
      else
        say "round ${round:-1}: build run $rf_run was cancelled to move it, and could not be started again; use Run it again on it."
      fi
    else
      rf_left="$rf_left $rf_run"
    fi
  done
  rescue_pending=$rf_left
}

# drain_rescue: with an order of more than one place, cancel each run whose
# job waited past the wait limit with nowhere to run (rescue_runs), and
# start it again once the cancel has ended, so its place job chooses afresh.
drain_rescue() {
  # A part of main's own check that has hung is ended and tried again
  # before the place rescue above, which needs an order of more than one
  # place: a build on a single machine can still hang for hours (#3092).
  main_overrun_rescue "$rules"
  if [ "${rescue_read:-}" != yes ]; then
    rescue_order=$(rescue_var SIPNSHIP_PLACES)
    rescue_refused=$(rescue_var SIPNSHIP_PLACE_REFUSED)
    rescue_pending=""; rescue_read=yes
  fi
  [ "$(rescue_on "$rescue_order")" = yes ] || return 0
  rescue_finish
  dr_now=$(date -u +%s)
  dr_runs=$({ gh api "repos/{owner}/{repo}/actions/runs?status=in_progress&per_page=20" --jq '.workflow_runs[] | [.id, .run_attempt] | @tsv'
    gh api "repos/{owner}/{repo}/actions/runs?status=queued&per_page=20" --jq '.workflow_runs[] | [.id, .run_attempt] | @tsv'; } 2>/dev/null | tr -d '\r' | sort -u)
  [ -n "$dr_runs" ] || return 0
  dr_jobs=$(printf '%s\n' "$dr_runs" | while IFS="$(printf '\t')" read -r dr_id dr_att; do
    [ -n "$dr_id" ] || continue
    gh api "repos/{owner}/{repo}/actions/runs/$dr_id/jobs?per_page=100" --jq ".jobs[] | [\"$dr_id\", \"$dr_att\", .name, .status, (.labels | join(\",\")), (.created_at | fromdateiso8601)] | @tsv" 2>/dev/null
  done | tr -d '\r'); dr_jobs=$(signoff_other_jobs "$dr_jobs" "$(signoff_marks)") # a sign-off waiting for its place is signoff_rescue's, one job
  # The runners need a token that can read them; without one, nobody can
  # tell an offline machine from a busy one, so nothing is moved.
  if ! dr_runners=$(GH_TOKEN="${ADMIN_TOKEN:-${QUEUE_MERGE_TOKEN:-${GH_TOKEN:-}}}" gh api 'repos/{owner}/{repo}/actions/runners?per_page=100' --jq '.runners[] | [.status, (.busy | tostring), ([.labels[].name] | join(","))] | @tsv' 2>/dev/null); then
    [ "${rescue_said:-}" = yes ] || say "round ${round:-1}: the runners could not be read, so no stuck build is moved (the queue's App, or ADMIN_TOKEN, can read them)."
    rescue_said=yes; return 0
  fi
  dr_moved=no
  dr_old_ifs=$IFS; IFS='
'
  for dr_line in $(rescue_runs "$rescue_order" "$dr_jobs" "$dr_runners" "$dr_now"); do
    IFS=$dr_old_ifs
    set -- $dr_line
    if gh_write api -X POST "repos/{owner}/{repo}/actions/runs/$2/cancel" >/dev/null 2>&1; then
      say "round ${round:-1}: $(rescue_words "$3" "$4") (build run $2)"
      rescue_pending="$rescue_pending $2"; dr_moved=yes
      if [ "$4" = stuck ]; then
        rescue_refused=$(rescue_skip "$rescue_refused" "$3" "$dr_now")
        set_repo_var SIPNSHIP_PLACE_REFUSED "$rescue_refused" || say "round ${round:-1}: could not note that $(place_name "$3") is passed over for an hour; the next build may wait on it again."
      fi
    fi
  done
  IFS=$dr_old_ifs
  if [ "$dr_moved" = yes ]; then sleep 5; rescue_finish; fi
}

# batch_unserved RUN_ID: say so (and return 0) when the batch's queued jobs ask for a label no online machine
# carries; the line is kept in unserved_said. Two REST reads, made only every two minutes by wait_for_run.
batch_unserved() {
  bu_jobs=$(gh api "repos/{owner}/{repo}/actions/runs/$1/jobs?per_page=100" --jq '.jobs[] | [.name, .status, (.labels | join(","))] | @tsv' 2>/dev/null | tr -d '\r' || true)
  bu_runners=$(GH_TOKEN="${ADMIN_TOKEN:-${QUEUE_MERGE_TOKEN:-${GH_TOKEN:-}}}" gh api 'repos/{owner}/{repo}/actions/runners?per_page=100' --jq '.runners[] | [.status, (.busy | tostring), ([.labels[].name] | join(","))] | @tsv' 2>/dev/null | tr -d '\r' || true)
  [ -n "$bu_runners" ] || return 1
  bu_labels=$(unserved_labels "$bu_jobs" "$bu_runners")
  [ -n "$bu_labels" ] || return 1
  unserved_said=$(unserved_words "$bu_labels"); echo "$unserved_said"
}

# batch_label_wait RUN_ID: when the batch's jobs have waited ten minutes for a machine, say which label they wait for
# and how many online machines carry it, on the drain and as a notice on the Queue tab, once for each wording (#3003).
batch_label_wait() {
  lw_jobs=$(gh api "repos/{owner}/{repo}/actions/runs/$1/jobs?per_page=100" --jq '.jobs[] | [.name, .status, (.created_at | fromdateiso8601), (.labels | join(","))] | @tsv' 2>/dev/null | tr -d '\r' || true)
  lw_runners=$(GH_TOKEN="${ADMIN_TOKEN:-${QUEUE_MERGE_TOKEN:-${GH_TOKEN:-}}}" gh api 'repos/{owner}/{repo}/actions/runners?per_page=100' --jq '.runners[] | [.status, (.busy | tostring), ([.labels[].name] | join(","))] | @tsv' 2>/dev/null | tr -d '\r' || true)
  lw_line=$(label_wait_line "$lw_jobs" "$lw_runners" "$(date +%s)")
  [ -z "$lw_line" ] || echo "$lw_line"
  if [ -n "$lw_line" ] && [ "${lw_said:-}" != "$lw_line" ]; then queue_notice "$lw_line"; lw_said=$lw_line; fi
  return 0
}

# batch_first_wait: wait for the batch's run and its required check (0 green). A batch asking for a machine none of
# yours is (wait_for_run returns 4) is closed at once and its changes land one at a time; the script ends there.
batch_first_wait() {
  bw_code=0; bw_up=""; wait_for_run "$batch_pr" "$branch" || bw_code=$?
  ! command -v batch_line_take >/dev/null 2>&1 || batch_line_take # its checks left to the line: its result (queue/line-batch.sh)
  if [ "$bw_code" -eq 4 ]; then
    # The Queue tab says it too, in the builder's words (#2881), not only the log.
    queue_notice "${unserved_said:-This batch asks for a kind of machine none of yours is, so it was taken apart.}"
    close_pr "$batch_pr" "${unserved_said:-This batch asks for a kind of machine none of yours is, so it was taken apart.}"
    [ "$(prove_once_on "$rules")" != yes ] || because="dropped from batch"; for pr in $(printf '%s' "$carried" | cut -f1) $dropped; do serial_one "$pr"; done
    exit 0
  fi
  batch_wait_rest
}

# batch_again_wait: the wait after a stopped part was started again (batch.sh's retry loop), read the same way, so a
# run whose time is up there too leaves its batch open (#3997). 0 green; 1 with bw_up and bw_why set as below.
batch_again_wait() {
  bw_code=0; bw_up=""; wait_for_run "$batch_pr" "$branch" || bw_code=$?
  ! command -v batch_line_take >/dev/null 2>&1 || batch_line_take
  batch_wait_rest
}

# batch_wait_rest: after wait_for_run's code (bw_code), the required check and the proof. A wait that ended without an
# answer (3) sets bw_up, and bw_why to why: "time", "down" (GitHub not starting runs) or "no-machine" (none online,
# wait_for_run's w_why); batch_time_up_leave (queue/open-batches.sh) then leaves the batch open. Ends 1 otherwise.
batch_wait_rest() {
  bw_why=""
  if [ "$bw_code" -eq 3 ]; then bw_up=yes; bw_why=${w_why:-time}; return 1; fi
  [ "$bw_code" -eq 0 ] || return 1
  # The line's "CI passed" is the required check, and its run used main's own rules for what the batch needs.
  [ "${bw_line:-}" != yes ] || return 0
  bw_rc=0; wait_required "$batch_sha" || bw_rc=$?
  if [ "$bw_rc" -ne 0 ]; then [ "$bw_rc" -ne 3 ] || { bw_up=yes; bw_why=time; }; return 1; fi
  batch_proof_or_hold
}

# batch_proof_ok: under "!prove-once" (#3863), a batch that changes the gate itself (class "ci" by main's own rules) is
# read with main's classes.txt, never only with the rules it brings: every test part main's rules call for over the
# batch's files must have passed on the batch's head (batch_sha), so a change that makes the gate skip its own tests
# cannot pass by skipping them. Not asked for: a part the batch's own classes.txt no longer names (a rename or removal,
# in its diff), and the parts of files main's rules do not know ("other", new files). 0 when proven; 1 with bpo_said set
# (the batch's closing note) when a part did not pass; 2 when its files or its checks cannot be read, since unreadable
# is never proven. Never ends the queue.
batch_proof_ok() {
  bpo_said=""
  [ "$(prove_once_on "$rules")" = yes ] || return 0
  bpo_main=$(gitb show "origin/$base:scripts/ci/classes.txt" 2>/dev/null) || bpo_main=$rules
  bpo_files=$(gitb diff --name-only "origin/$base...$batch_sha" 2>/dev/null) || return 2
  bpo_cls=$(classify_paths "$bpo_files" "$bpo_main" | tr ' ' '\n' | grep -vxE 'other|all' | tr '\n' ' ') || true
  case " $bpo_cls " in *" ci "*) ;; *) return 0 ;; esac
  bpo_own=$(gitb show "$batch_sha:scripts/ci/classes.txt" 2>/dev/null) || bpo_own=$bpo_main
  bpo_own=$(class_parts all "$bpo_own" | cut -f1 | tr '\n' ' ')
  bpo_checks=$(check_lines "$batch_sha" 2>/dev/null) || true
  [ -n "$bpo_checks" ] || { sleep "${QUEUE_PROOF_RETRY_SECONDS:-30}"; bpo_checks=$(check_lines "$batch_sha" 2>/dev/null) || true; }
  [ -n "$bpo_checks" ] || return 2
  # A head the line decided has no "tests (NAME)" runs: its parts are the line's own "CI part: NAME" words on that exact head.
  bpo_pre="tests ("; bpo_suf=")"; bpo_rc=0
  if command -v line_decides >/dev/null 2>&1 && [ "$(line_decides "$bpo_checks" "$batch_sha")" = yes ]; then
    bpo_pre="CI part: "; bpo_suf=""
    bpo_all=$(line_parts_proof "$bpo_cls" "$bpo_main" "$batch_sha") || bpo_rc=$?
  else
    bpo_all=$(required_parts_say "$bpo_cls" "$bpo_main" "$bpo_checks")
  fi
  [ "$bpo_rc" -eq 0 ] || return 2
  bpo_miss=$(printf '%s\n' "$bpo_all" | while IFS= read -r bpo_l; do case " $bpo_own " in *" ${bpo_l%%:*} "*) printf '%s\n' "$bpo_l" ;; esac; done)
  [ -n "$bpo_miss" ] || return 0
  # Each part by the name its page shows, with what was seen of it; why is not known here.
  bpo_named=$(printf '%s\n' "$bpo_miss" | awk -v pre="$bpo_pre" -v suf="$bpo_suf" '{
    n = $0; sub(/:.*/, "", n); w = "not passed"
    if ($0 ~ /has not run on this commit/) w = "never ran"
    else if (match($0, / is [a-z_]+ on this commit/)) {
      w = substr($0, RSTART + 4, RLENGTH - 19)
      if (w ~ /^(pending|queued|waiting|in_progress)$/) w = "not finished"; else if (w == "failure") w = "red"; else if (w == "error") w = "ended with no result"
    }
    o = o (o == "" ? "" : ", ") pre n suf " (" w ")" } END { print o }')
  bpo_said="The batch changes the checks themselves, so every test part main's own rules call for must have passed on it, and these did not: $bpo_named. Nothing merged; the changes are tested again in smaller groups, and those that pass land."
  echo "$bpo_said"
  return 1
}

# batch_proof_or_hold: batch_proof_ok for the batch being landed now. When its checks cannot be read, the batch is
# neither merged nor closed: it stays open, each member is told so, and the queue run ends; the next drain's settling
# of open batches reads it again (old_batch_land). Inside a red batch's halving it ends 4, never 0, so a half that was
# only held is never read as a green half. Else 0 proven, 1 not.
batch_proof_or_hold() {
  bph_rc=0; batch_proof_ok || bph_rc=$?
  [ "$bph_rc" -eq 2 ] || return "$bph_rc"
  for bph_pr in $(printf '%s' "${carried:-}" | cut -f1); do batch_line "$bph_pr" "waiting" "its batch passed, but whether its tests ran could not be read yet; the batch stays open and is landed once that can be read"; done
  [ -z "${QUEUE_HALVING:-}" ] || exit 4
  exit 0
}

# A part of main's own check runs for hours and nobody is told (#3092).
# Friday 2026-11-27, 1:07 AM: one matrix job of the hourly gate hung and ran
# to its 180-minute job limit; the suite's own timings (tests/parts-lib.sh,
# plugin's own suite) only ever warn once a block *returns*, so a block that
# hangs inside its own body trips nothing until that outer limit, the same
# one every part shares alike however long it usually takes. Three hours on
# one of five machines, said nowhere a builder looks, ended by nothing
# sooner. The rules below (queue/rules-rescue.sh, overrun_candidates) give
# each part its own limit instead: three times its own measured length,
# from classes.txt's "!length" line, main's own recent run, never one fixed
# number a slow machine would trip.

# main_overrun_rescue RULES [NOW]: the one drain check for a part of main's
# own check overrunning (#3092), run every round, never only while a --place
# order of more than one machine is set: a build on a single machine can
# still hang for hours. Reads the still-running jobs of main's own check
# (the hourly gate, or the queue's own dispatch after a landing or a batch's
# own proof, scripts/ci/queue/state.sh's ci_dispatch), cancels and, once the
# cancel has ended, starts again each one overrun_candidates finds, once per
# run and part (OVERRUN_DONE keeps the ones already started again, so a part
# that hangs a second time in the same run is left for a person, never
# retried forever). Says so in the drain's log and, with queue_notice, on
# the Queue tab, since nothing said this before.
main_overrun_rescue() {
  mo_now=${2:-$(date +%s)}
  mo_runs=$(gh api "repos/{owner}/{repo}/actions/workflows/ci.yml/runs?branch=${base:-main}&status=in_progress&per_page=5" --jq '.workflow_runs[] | select(.event == "schedule" or .event == "workflow_dispatch") | .id' 2>/dev/null | tr -d '\r') || return 0
  [ -n "$mo_runs" ] || return 0
  mo_jobs=$(printf '%s\n' "$mo_runs" | while IFS= read -r mo_id; do
    [ -n "$mo_id" ] || continue
    gh api "repos/{owner}/{repo}/actions/runs/$mo_id/jobs?per_page=100" --jq ".jobs[] | select(.status == \"in_progress\") | [\"$mo_id\", (.id | tostring), .name, (.started_at | fromdateiso8601 | tostring)] | @tsv" 2>/dev/null
  done | tr -d '\r')
  [ -n "$mo_jobs" ] || return 0
  mo_found=$(overrun_candidates "$mo_jobs" "$mo_now" "$1")
  [ -n "$mo_found" ] || return 0
  mo_file=${QUEUE_OVERRUN_DONE:-.scratch/queue/overrun.tsv}
  mo_tab=$(printf '\t')
  # A job's own display name can hold a space ("tests (queue-console)"), so
  # the done list is joined on tabs, never spaces, to tell one entry from
  # the next.
  mo_done="$mo_tab$(awk -F'\t' -v t="$mo_tab" 'NF >= 2 { print $1 "." $2 }' "$mo_file" 2>/dev/null | tr '\n' "$mo_tab")"
  # A heredoc, never a pipe into this loop: a pipe's right side runs in a
  # subshell, where overrun_pending set below would never reach the call to
  # overrun_finish after the loop (the same reason unstarted_pass's loop
  # above reads its candidates from a heredoc too).
  while IFS="$mo_tab" read -r mo_run mo_job mo_name mo_min mo_usual; do
    [ -n "$mo_run" ] || continue
    case "$mo_done" in *"$mo_tab$mo_run.$mo_name$mo_tab"*) continue ;; esac
    mkdir -p "$(dirname "$mo_file")" 2>/dev/null
    printf '%s\t%s\t%s\n' "$mo_run" "$mo_name" "$mo_now" >> "$mo_file" 2>/dev/null || true
    gh_write api -X POST "repos/{owner}/{repo}/actions/jobs/$mo_job/cancel" >/dev/null 2>&1 || continue
    mo_line=$(overrun_say "$mo_name" "$mo_min" "$mo_usual")
    say "$mo_line"; queue_notice "$mo_line"
    overrun_pending="${overrun_pending:-} $mo_job"
  done <<MOFOUND
$mo_found
MOFOUND
  overrun_finish
}

# overrun_finish: start again, once the cancel has ended, each job
# main_overrun_rescue cancelled this round for running past its usual
# length (a run still ending is tried again at the next call, the same
# pattern rescue_finish already uses for a build moved off a machine that
# went offline).
overrun_finish() {
  of_left=""
  for of_job in ${overrun_pending:-}; do
    of_status=$(gh api "repos/{owner}/{repo}/actions/jobs/$of_job" --jq .status 2>/dev/null | tr -d '\r') || of_status=""
    if [ "$of_status" = completed ]; then
      gh_write api -X POST "repos/{owner}/{repo}/actions/jobs/$of_job/rerun" >/dev/null 2>&1 || say "job $of_job could not be started again; use Run it again on it."
    else
      of_left="$of_left $of_job"
    fi
  done
  overrun_pending=$of_left
}

# A batch whose own run left its checks to the line for runners waits for the line's result (queue/line-batch.sh).
[ -z "${here:-}" ] || [ ! -f "$here/queue/line-batch.sh" ] || . "$here/queue/line-batch.sh"
