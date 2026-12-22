#!/bin/sh
# The wait for a quiet main, and the run GitHub never handed to a machine.
# Sourced by scripts/ci/merge-queue.sh, beside queue/runs.sh, whose
# readings of a run and of the machines it uses; functions only.
#
# A run's own status reads "queued" both while a machine works through the
# line and while GitHub has simply never handed the run over. The second is
# not a run in flight: a drain whose one job sat queued for twenty hours
# held every landing for a day, while the queue's log said only "a run on
# main is in flight". How busy the machines are cannot tell the two apart —
# they were busy with the very change that wanted to land — so the run's
# own jobs are asked (#2772).

# queued_past RUNS NOW [MINUTES]
# RUNS is one run per line:
# "id<TAB>branch<TAB>status<TAB>event<TAB>created_epoch<TAB>workflow".
# Print "id<TAB>event<TAB>workflow<TAB>minutes" for every run still waiting
# for a machine after MINUTES (default ten, the threshold the session brief
# and the nightly audit already name a stuck run by), longest wait first. A
# run with a status of its own on a machine is not waiting for one.
queued_past() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v now="$2" -v lim="${3:-10}" '
    NF >= 5 && ($3 == "queued" || $3 == "waiting" || $3 == "requested" || $3 == "pending") && $5 + 0 > 0 {
      m = int((now - $5) / 60)
      if (m > lim) printf "%d\t%s\t%s\t%s\t%d\n", m, $1, $4, $6, m
    }' | sort -rn | cut -f2-
}

# jobs_started JOBS -> "yes" when a machine has taken up any of a run's
# jobs, "no" when every one of them still sits queued. JOBS is one job per
# line, "name<TAB>status<TAB>started_epoch". No job at all reads "no"; the
# caller tells a refused read from an empty one and never guesses from it.
jobs_started() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' '
    NF >= 2 && ($2 == "in_progress" || $2 == "completed") { s = 1 }
    END { print s ? "yes" : "no" }'
}

# run_never_started RUN_ID -> "yes" when the run has jobs and not one of
# them is on a machine, "no" when one is, nothing when the jobs cannot be
# read, so a refused read never cancels anything and never frees a merge.
run_never_started() {
  rn=$(gh api "repos/{owner}/{repo}/actions/runs/$1/jobs?per_page=100" --jq '.jobs[] | [.name, .status, (.started_at // "")] | @tsv' 2>/dev/null | tr -d '\r') || rn=""
  [ -n "$rn" ] || return 0
  [ "$(jobs_started "$rn")" = yes ] && echo no || echo yes
}

# queue_own_run EVENT WORKFLOW -> "yes" when the run is one the queue
# itself started (a drain on its timer or one a person woke), which it may
# cancel and carry on from, since the drain running now takes its place;
# "no" for everything else, which the queue only says and counts.
queue_own_run() {
  case "$2" in
    "${QUEUE_DRAIN_WORKFLOW_NAME:-Queue drain}"|"${QUEUE_WAKE_WORKFLOW_NAME:-Queue wake}") ;;
    *) echo no; return 0 ;;
  esac
  case "$1" in schedule|workflow_dispatch|workflow_run|repository_dispatch) echo yes ;; *) echo no ;; esac
}

# runs_without RUNS IDS: RUNS without the lines whose run id is in IDS (a
# list separated by spaces), so a run the queue has already judged never to
# have started is not read as a run in flight on the next half minute.
runs_without() {
  [ -n "${2:-}" ] || { printf '%s\n' "$1"; return 0; }
  printf '%s\n' "$1" | awk -F'\t' -v ids=" $(printf '%s' "$2" | tr '\t\n' '  ') " 'index(ids, " " $1 " ") == 0'
}

# run_kind WORKFLOW: what waited, in a builder's words.
run_kind() {
  case "$1" in *[Dd]rain*|*[Ww]ake*) echo "A drain" ;; *) echo "A run" ;; esac
}

# clock_at EPOCH: the local clock time a person reads ("12:23 AM").
clock_at() {
  ca=$(date -d "@$1" '+%I:%M %p' 2>/dev/null || date -r "$1" '+%I:%M %p' 2>/dev/null) || ca=""
  [ -n "$ca" ] || return 0
  printf '%s\n' "${ca#0}"
}

# stale_queued_said KIND SINCE ONLINE [ACTED]
# The one line a builder reads for a run GitHub never handed to a machine:
# what waited (run_kind), the clock time it has waited since, whether their
# own machines are online (ONLINE, a count, or anything else when it could
# not be read), and "cancelled" when the queue cancelled it and the drain
# running now took its place. Nothing when nothing waited.
stale_queued_said() {
  [ -n "${2:-}" ] || return 0
  sqd="$1 has waited for a machine since $2"
  if [ "${3:-}" -gt 0 ] 2>/dev/null; then sqd="$sqd; your machines are online, so GitHub has not handed it over."
  elif [ "${3:-}" = 0 ]; then sqd="$sqd; no machine of yours is online to take it."
  else sqd="$sqd."; fi
  [ "${4:-}" = cancelled ] && sqd="$sqd Cancelled and started again."
  printf '%s\n' "$sqd"
}

# stale_queued_append FILE NOW ID WORKFLOW MINUTES ACTION
# The runs GitHub never handed to a machine are counted as their own thing,
# one row each in FILE (the project's .scratch/queue/stale-runs.tsv):
# epoch, local time, run, workflow, minutes waited, what the queue did.
# Newest last; rows over thirty days old go on each write. Local only.
stale_queued_append() {
  mkdir -p "$(dirname "$1")" 2>/dev/null || return 0
  sa_when=$(date -d "@$2" '+%Y-%m-%d %H:%M' 2>/dev/null || date -r "$2" '+%Y-%m-%d %H:%M' 2>/dev/null || echo -)
  { cat "$1" 2>/dev/null; printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$2" "$sa_when" "$3" "$(printf '%s' "$4" | tr '\t\r\n' '   ')" "${5:-0}" "${6:-seen}"; } \
    | awk -F'\t' -v cut=$(( $2 - 30 * 86400 )) 'NF >= 6 && $1 + 0 >= cut' > "$1.new" 2>/dev/null && mv "$1.new" "$1"
}

# stale_queued_tally ROWS: one plain line counting stale_queued_append's
# rows — how many, since when, and how many the queue started again — so a
# machine that keeps losing its connection to GitHub reads as a pattern
# rather than as clutter. Nothing when there are none.
stale_queued_tally() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' '
    NF >= 6 {
      n++
      if (first == "" || $1 + 0 < first + 0) { first = $1; since = $2 }
      if ($6 == "cancelled") c++
    }
    END {
      if (!n) exit
      sub(/ .*/, "", since)
      printf "%d run%s ha%s waited for a machine and never started since %s, %s cancelled and started again.\n", \
        n, (n == 1 ? "" : "s"), (n == 1 ? "s" : "ve"), since, (c ? c "" : "none")
    }'
}

# ended_runs_json_add JSON: JSON with "endedRuns" naming the runs GitHub lists as stopped, each "id:attempt", so the
# service drops their waiting jobs at once rather than at its next reread (#5345). One read; JSON as it was when
# there are none or the list cannot be read. A later attempt of a run is another run and is never named for it.
ended_runs_json_add() {
  er=$(gh api "repos/{owner}/{repo}/actions/runs?status=cancelled&per_page=30" --jq '.workflow_runs[] | "\(.id):\(.run_attempt)"' 2>/dev/null | tr -d '\r' | awk '/^[0-9]+:[0-9]+$/ { printf "%s\"%s\"", c, $0; c = "," }')
  [ -n "$er" ] || { printf '%s' "$1"; return 0; }
  printf '%s' "$1" | sed "s/^{/{\"endedRuns\":[$er],/"
}

# stale_queued_json_add JSON ROWS: JSON with "neverStarted" added from
# stale_queued_append's rows, so the count rides the queue's own published
# state to the Queue tab's band and the notifications (publish-state.sh,
# #2827): how many, how many the queue started again, the first and the
# latest (UTC), and the latest it could not start again itself (null when
# it started every one). JSON as it was with no rows, so a queue that never
# met one never carries the field.
stale_queued_json_add() {
  sj=$(printf '%s\n' "$2" | tr -d '\r' | awk -F'\t' '
    NF >= 6 && $1 ~ /^[0-9]+$/ {
      n++; if (first == "" || $1 + 0 < first + 0) first = $1; if ($1 + 0 > last + 0) last = $1
      if ($6 == "cancelled") c++; else if ($1 + 0 > stuck + 0) stuck = $1
    }
    END { if (n) printf "%d %d %s %s %s\n", n, c, first, last, (stuck == "" ? "-" : stuck) }')
  [ -n "$sj" ] || { printf '%s' "$1"; return 0; }
  set -- "$1" $sj
  sj_iso() { date -u -d "@$1" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -r "$1" +%Y-%m-%dT%H:%M:%SZ; }
  sj_stuck=null; [ "$6" = - ] || sj_stuck="\"$(sj_iso "$6")\""
  printf '%s' "$1" | sed "s/^{/{\"neverStarted\":{\"count\":$2,\"cancelled\":$3,\"since\":\"$(sj_iso "$4")\",\"last\":\"$(sj_iso "$5")\",\"lastStuck\":$sj_stuck},/"
}

# deploy_gate_json_add JSON ROW: JSON with "deployGate" added from the deploy step's row ("holding<TAB>epoch<TAB>number",
# written by queue/deploy.sh), so the Queue tab says which change a landed one's deploy is held for (#4901). JSON as it
# was with no row.
deploy_gate_json_add() {
  dg=$(printf '%s\n' "$2" | tr -d '\r' | awk -F'\t' '$1 == "holding" && $2 ~ /^[0-9]+$/ && $3 ~ /^[0-9]+$/ { print $2 " " $3; exit }')
  [ -n "$dg" ] || { printf '%s' "$1"; return 0; }
  set -- "$1" $dg
  dg_iso=$(date -u -d "@$2" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -r "$2" +%Y-%m-%dT%H:%M:%SZ)
  printf '%s' "$1" | sed "s/^{/{\"deployGate\":{\"kind\":\"holding\",\"number\":$3,\"at\":\"$dg_iso\"},/"
}

# never_started RUNS NOW [JUDGED]
# The runs on the lines that have waited past the threshold and whose jobs
# no machine has taken up: "id<TAB>event<TAB>workflow<TAB>minutes". A run
# whose jobs cannot be read is left out rather than guessed at, and a run
# in JUDGED (ids the caller has already looked into) is skipped, so one
# wait reads a run's jobs once, not every half minute.
never_started() {
  ns_cand=$(queued_past "$1" "$2")
  [ -n "$ns_cand" ] || return 0
  ns_skip=" $(printf '%s' "${3:-}" | tr '\t\n' '  ') "
  while IFS="$tab" read -r ns_id ns_ev ns_wf ns_min; do
    [ -n "$ns_id" ] || continue
    case "$ns_skip" in *" $ns_id "*) continue ;; esac
    [ "$(run_never_started "$ns_id")" = yes ] || continue
    printf '%s\t%s\t%s\t%s\n' "$ns_id" "$ns_ev" "$ns_wf" "$ns_min"
  done <<NSCAND
$ns_cand
NSCAND
}

# unstarted_pass RUNS NOW [JUDGED]
# Look into every run on the lines GitHub has never handed to a machine and
# that is not already in JUDGED: say it in the log, where the builder reads
# it, count it, and cancel it when it is one of the queue's own. A run with
# a job on a machine is never one of these, so none is ever cancelled out
# from under its work. Leaves JUDGED with the ids looked into added in
# $unstarted_judged, for the caller to leave out of what holds a merge; the
# lines themselves go to the log, so they are not printed here.
unstarted_pass() {
  unstarted_judged=${3:-}
  up_never=$(never_started "$1" "$2" "$unstarted_judged")
  [ -n "$up_never" ] || return 0
  up_online=$(online_runners)
  up_file=${QUEUE_STALE_RUNS:-.scratch/queue/stale-runs.tsv}
  while IFS="$tab" read -r up_id up_ev up_wf up_min; do
    [ -n "$up_id" ] || continue
    unstarted_judged="$unstarted_judged $up_id"
    up_act=seen
    if [ "$(queue_own_run "$up_ev" "$up_wf")" = yes ] && gh_write run cancel "$up_id" >/dev/null 2>&1; then up_act=cancelled; fi
    up_say=$(stale_queued_said "$(run_kind "$up_wf")" "$(clock_at $(( $2 - up_min * 60 )))" "$up_online" "$up_act")
    [ -z "$up_say" ] || say "$up_say"
    stale_queued_append "$up_file" "$2" "$up_id" "$up_wf" "$up_min" "$up_act" || true
  done <<UPNEVER
$up_never
UPNEVER
  up_tally=$(stale_queued_tally "$(cat "$up_file" 2>/dev/null)")
  [ -z "$up_tally" ] || say "$up_tally"
}

# quiet_note FOR NOTED: for a batch (FOR is "batch"), what it waits for and
# since when, written once to its batch.state and published, so the Queue
# tab says it from the queue's own state (#2868); NOTED set clears it again.
quiet_note() {
  [ "${1:-}" = batch ] || return 0
  if [ -n "${2:-}" ]; then batch_note wait "" ""; else batch_note wait "the checks on main to finish" "$(date -u +%Y-%m-%dT%H:%M:%SZ)"; fi
  publish_now batch
}

# wait_quiet_main [batch]: do not merge while a run on main is in flight, so a
# proof run on main is never canceled by the queue, and a manual run on
# main can expect a quiet main. A run GitHub never handed to a machine is
# not in flight: it is said, counted, cancelled when it is one of the
# queue's own, and left out of the reading (#2772). For a batch the hold is
# noted as what it waits for (quiet_note).
wait_quiet_main() {
  q_start=$(date +%s); q_said=""; q_judged=""; q_noted=""
  while :; do
    runs=$(gh run list --branch "$base" --limit 10 --json databaseId,headBranch,status,event,createdAt,workflowName --jq '.[] | [.databaseId, .headBranch, .status, .event, .createdAt, .workflowName] | @tsv' 2>/dev/null | sed "s/\t$base\t/\tmain\t/" | tr -d '\r' \
      | while IFS="$tab" read -r q_id q_br q_st q_ev q_at q_wf; do printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$q_id" "$q_br" "$q_st" "$q_ev" "$(iso_epoch "$q_at")" "$q_wf"; done)
    q_now=$(date +%s); q_idle=no
    # Only a queued run needs the runners read.
    case "$runs" in *"	queued	"*|*"	waiting	"*|*"	requested	"*) q_idle=$(idle_runners) ;; esac
    # What GitHub never handed over is said and counted, and the queue's own
    # is cancelled; then it is left out of what holds the merge.
    unstarted_pass "$runs" "$q_now" "$q_judged"; q_judged=$unstarted_judged
    runs=$(runs_without "$runs" "$q_judged")
    # A part of main's own check that has run far past its usual length is
    # ended and tried again here too, not only once a drain round starts, so
    # an active wait on a quiet main is never the three hours a job's own
    # outer limit would otherwise take (#3092, queue/rescue.sh).
    main_overrun_rescue "$rules" "$q_now"
    q_unassigned=$(main_unassigned "$runs" "$q_now" "$q_idle")
    if [ -n "$q_unassigned" ] && [ -z "${q_said:-}" ]; then
      q_said=1; echo "A run on $base has waited $(printf '%s' "$q_unassigned" | head -n 1 | cut -f2) minutes with every runner idle: waiting on GitHub, not on a machine. Not holding the merge for it."
    fi
    [ "$(main_in_flight "$runs" "$q_now" "$q_idle")" = yes ] || { [ -z "$q_noted" ] || quiet_note "${1:-}" "$q_noted"; return 0; }
    [ $(( $(date +%s) - q_start )) -lt 1200 ] || { echo "A run on $base has been in flight for twenty minutes; merging anyway."; [ -z "$q_noted" ] || quiet_note "${1:-}" "$q_noted"; return 0; }
    echo "Holding the merge: a run on $base is in flight."
    [ -n "$q_noted" ] || { quiet_note "${1:-}" ""; q_noted=1; }
    sleep 30
  done
}
