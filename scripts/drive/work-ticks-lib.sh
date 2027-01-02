#!/bin/sh
# A round's work takes up new starts (specs/025-drive-wake, #7446). The machine that does a round's work runs one job at
# a time, so a look that proposed more agents while that job ran left its own work waiting until the running round had
# ended. The running job now watches for that waiting run and starts a tick beside its own (work-ticks.sh). What the
# wake check says of it is here too. Sourced by work-ticks.sh and wake-check.sh; needs short-looks-lib.sh.

# How long into a running job a waiting start is still taken up: the job ends at 100 minutes with whatever it runs.
work_join_minutes() { echo "${WORK_JOIN_MINUTES:-60}"; }

# work_join: in a tick started beside a running round, the line saying so; nothing anywhere else.
work_join() {
  [ "${SIPNSHIP_WAKE_JOIN:-}" = yes ] || return 0
  echo "joining the running round: the plan of the last look stands, so it is not made again; start only what the approval names"
}

work_runs() {
  gh api "repos/{owner}/{repo}/actions/workflows/drive-wake.yml/runs?status=$1&per_page=10" \
    --jq '.workflow_runs[].id' </dev/null 2>/dev/null | tr -d '\r' | grep -vx "${GITHUB_RUN_ID:-none}"
}

# work_jobs RUN: one "NAME<TAB>STATUS<TAB>CONCLUSION<TAB>STARTED" line a job.
work_jobs() {
  gh api "repos/{owner}/{repo}/actions/runs/$1/jobs" \
    --jq '.jobs[] | [.name, .status, (.conclusion // "-"), (.started_at // "-")] | @tsv' </dev/null 2>/dev/null | tr -d '\r'
}

# work_taken_file: the runs whose start a running job has taken up, kept outside the checkout for the job that follows.
work_taken_file() {
  wt_d=$(short_looks_carry_dir) || wt_d=.scratch/drive
  printf '%s/taken-runs' "$wt_d"
}
work_taken() { grep -qx "$1" "$(work_taken_file)" 2>/dev/null; }
work_take() { wt_f=$(work_taken_file); mkdir -p "${wt_f%/*}" 2>/dev/null && { tail -n 50 "$wt_f" 2>/dev/null; echo "$1"; } > "$wt_f.new" && mv "$wt_f.new" "$wt_f"; }
work_untake() { wt_f=$(work_taken_file); [ ! -f "$wt_f" ] || { grep -vx "$1" "$wt_f" > "$wt_f.new"; mv "$wt_f.new" "$wt_f"; }; }

# work_owed_run: a run whose look has ended asking for a start and whose work waits behind this one; nothing with none.
work_owed_run() {
  for wo_id in $(work_runs pending); do
    work_taken "$wo_id" && continue
    wo_jobs=$(work_jobs "$wo_id")
    printf '%s\n' "$wo_jobs" | awk -F'\t' '
      $1 == "look" && $3 == "success" { looked = 1 }
      $1 == "drive" && ($2 == "pending" || $2 == "queued" || $2 == "waiting") { owed = 1 }
      END { exit !(looked && owed) }' || continue
    echo "$wo_id"; return 0
  done
}

# work_busy_since: when the work job another run is doing now started, in GitHub's own words; nothing with none.
work_busy_since() {
  for wb_id in $(work_runs in_progress); do
    wb_at=$(work_jobs "$wb_id" | awk -F'\t' '$1 == "drive" && $2 == "in_progress" { print $4; exit }')
    [ -z "$wb_at" ] || { echo "$wb_at"; return 0; }
  done
}

# work_start_why: why a start this look asks for may not be running yet, for the next round's note to say (#7446).
work_start_why() {
  ws_at=""
  [ "${SIPNSHIP_RUNNER_WAKE:-}" != 1 ] || [ -z "${GITHUB_RUN_ID:-}" ] || ws_at=$(work_busy_since)
  if [ -z "$ws_at" ]; then
    echo "the last look asked for a start, and no agent was sent for this one; the next look tries again"
    return 0
  fi
  ws_s=$(date -d "$ws_at" +%s 2>/dev/null) || ws_s=$(date +%s)
  if [ "$(( $(date +%s) - ws_s ))" -lt "$(( $(work_join_minutes) * 60 ))" ]; then
    echo "a round is already running; its machine takes these agents up within a few minutes"
  else
    echo "waits for the round that is running to finish"
  fi
}
