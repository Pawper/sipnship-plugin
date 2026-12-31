#!/bin/sh
# Publish the merge queue's state to the repository's "Merge queue" issue
# (spec 001): three plain sentences for a person, the open pull requests,
# the batch, what landed lately, and a JSON block for agents. The queue
# calls this as it goes; it also runs on its own.
#
# Usage: sh scripts/ci/publish-state.sh [--mode MODE] [--open FILE] [--print]
#   --mode   idle draining serial batch paused (default idle)
#   --open   a file of the drain's rows "number\tdraft\tmergeable\trollup\tbase",
#            so a running drain is not read twice; without it the open pull
#            requests are read here
#   --print  print the body; write nothing
# The state goes to the SipNShip dashboard whenever the queue can sign in
# (spec 006, scripts/ci/service-auth.sh), else to the issue. Writes only
# when the body changed, and never more often than once a minute. A write
# that fails is said once and never stops a merge.
here=$(dirname "$0")
. "$here/lib.sh"; . "$here/self-issue-lib.sh"; . "$here/publish-lib.sh"
. "$here/batch-lib.sh"
. "$here/gate-lib.sh"; [ ! -f "$here/main-cover-lib.sh" ] || . "$here/main-cover-lib.sh"; . "$here/queue/wait.sh"; . "$here/queue/passed.sh"; . "$here/queue/quiet-main.sh"; . "$here/queue/turn.sh"; . "$here/queue/gate-last.sh"; . "$here/queue/main-rerun.sh" # the hold's words, a batch's wait's words (turn_paused_say) and fields, the runs GitHub never started (functions only)
mode=idle; open_file=""; print_only=no
while [ $# -gt 0 ]; do
  case "$1" in
    --mode) shift; mode=$1 ;;
    --open) shift; open_file=$1 ;;
    --print) print_only=yes ;;
  esac
  shift
done
command -v gh >/dev/null 2>&1 || exit 0
flaky_dir=${QUEUE_DIR:-.scratch/queue}; mkdir -p "$flaky_dir" 2>/dev/null || true
tab=$(printf '\t')

. "$here/service-auth.sh"
# The queue sends to SipNShip whenever it can sign in, and writes the issue
# otherwise. QUEUE_PUBLISH_STATE=off (a local override) keeps it quiet.
[ "${QUEUE_PUBLISH_STATE:-}" != off ] || [ "$print_only" = yes ] || exit 0
switch=service
base=${QUEUE_BASE:-main}
now_epoch=$(date +%s)
# Once a minute at most, unless the mode ended (idle) or --print.
if [ "$print_only" = no ] && [ "$mode" != idle ] && [ -f "$flaky_dir/published.at" ]; then
  last=$(cat "$flaky_dir/published.at" 2>/dev/null || echo 0)
  # A moment held back is marked, so the queue's next look sends it.
  if [ $((now_epoch - last)) -lt 60 ]; then printf '%s\n' "$now_epoch" > "$flaky_dir/publish.pending"; exit 0; fi
fi
[ "$print_only" = yes ] || : > "$flaky_dir/publish.pending"

# 1. Open pull requests, with a state and a sentence each.
if [ -n "$open_file" ] && [ -f "$open_file" ]; then rows=$(cat "$open_file"); else
  rows=$(gh api "repos/{owner}/{repo}/pulls?state=open&per_page=100" --jq '.[] | [.number, (.draft | tostring), .head.sha, .base.ref] | @tsv' 2>/dev/null | tr -d '\r' | while IFS="$tab" read -r n d sha b; do
    [ -n "$n" ] || continue
    roll=$(rest_rollup_named "$(gh api "repos/{owner}/{repo}/commits/$sha/check-runs?per_page=100" --jq '.check_runs[] | "\(.name)\t\(.conclusion // .status)"' 2>/dev/null)" "${QUEUE_SUMMARY_CHECK:-CI passed}")
    mw=$(mergeable_word "$(gh api "repos/{owner}/{repo}/pulls/$n" --jq '.mergeable_state // ""' 2>/dev/null)")
    printf '%s\t%s\t%s\t%s\t%s\n' "$n" "$d" "$mw" "$roll" "$b"
  done)
fi
titles=$(gh api "repos/{owner}/{repo}/pulls?state=open&per_page=100" --jq '.[] | "\(.number)\t\(.title)\t\([.labels[].name] | join(","))\t\((.body // "") | gsub("[\r\n]+"; " | "))\t\(.head.sha)\t\(.head.ref)"' 2>/dev/null | tr -d '\r')
batch_pr=""; batch_members=""
# A rush (merge-queue.sh's rush_tick): the list, the paused, the machines.
rush_list=$(tr -d '\r' < "$flaky_dir/rush.list" 2>/dev/null | tr '\n' ' ' | sed 's/ *$//'); rush_tsv=""
rush_paused_pr() { awk -F'\t' -v n="$1" -v s="${2:-}" '$1 == n && (s == "" || $4 == "" || $4 == "-" || $4 == s) { f = 1 } END { exit !f }' "$flaky_dir/rush.paused" 2>/dev/null; } # a new push since: not paused
if [ -n "$rush_list" ] || [ -s "$flaky_dir/rush.paused" ] || [ -s "$flaky_dir/rush.asked" ]; then # a pause for Land next has no Land now list; a Land next asked has neither
  rush_tsv=$(for rl in $rush_list; do printf 'rush\t%s\n' "$rl"; done
    awk -F'\t' 'NF >= 2 && $6 != "batch" && !seen[$1]++ { printf "paused\t%s\n", $1 }' "$flaky_dir/rush.paused" 2>/dev/null # one waiting for a batch says so on its own row
    awk -F'\t' 'NF >= 3 && ($2 == "land-next" || $2 == "land-now") && !seen[$2 FS $3]++ { printf "asked\t%s\t%s\n", $2, $3 }' "$flaky_dir/rush.asked" 2>/dev/null # every open landing request, in the order asked (rush_asked_note)
    awk -F'\t' 'NF >= 2 { printf "machine\t%s\t%s\t%s\n", $1, $2, $3 }' "$flaky_dir/rush.machines" 2>/dev/null)
fi
open_tsv=$(printf '%s\n' "$rows" | sed '/^$/d' | while IFS="$tab" read -r n d mw roll b; do
  [ -n "$n" ] && [ "$b" = "$base" ] || continue
  t=$(printf '%s\n' "$titles" | awk -F'\t' -v n="$n" '$1 == n { print $2; exit }')
  labels=$(printf '%s\n' "$titles" | awk -F'\t' -v n="$n" '$1 == n { print $3; exit }')
  body=$(printf '%s\n' "$titles" | awk -F'\t' -v n="$n" '$1 == n { print $4; exit }')
  ref=$(printf '%s\n' "$titles" | awk -F'\t' -v n="$n" '$1 == n { print $6; exit }'); [ "$(is_batch_pr "$ref" "$body")" != yes ] || continue; case "$ref" in rush-[0-9]*-on-*) case "$body" in *"<!-- merge-queue:rush -->"*) continue ;; esac ;; esac # a queue-made change is known by its branch and its mark together (#5616)
  held=$(shown_hold "$mw" "$roll" "$(held_reason "$(printf '%s' "$labels" | tr ',' '\n')" "$(printf '%s' "$body" | sed 's/ | /\
/g')")")
  if [ "$d" = true ]; then s=draft; say="a draft, not queued"
  elif [ "$held" != "${PAUSED_WHY:-}" ] && rush_paused_pr "$n" "$(printf '%s\n' "$titles" | awk -F'\t' -v n="$n" '$1 == n { print $5; exit }')"; then s=paused; say=$(turn_paused_say "$n") # checks stopped for a rush (#3897)
  elif [ -n "$held" ]; then s=held; say="held on purpose ($held); it waits until the hold is removed"; [ "$held" != "${APPROVAL_WHY:-}" ] || { s=green; say="finished; it waits for you to press Land"; }; [ "$held" != "${PAUSED_WHY:-}" ] || { s=paused-on-purpose; say="paused on purpose; it joins no batch and goes on once it is resumed"; }
  elif [ "$mw" = CONFLICTING ]; then s=conflicts-with-main; say="conflicts with main; its owner merges main in and fixes it before the queue takes it"
  else
    case "$roll" in
      green) s=green; say="green and waiting to merge" ;;
      red) s=red; say=$(turn_gave_up_say "$n" "red; the queue re-runs its failed jobs once, then names it here") ;;
      *) s=waiting; say=$(turn_gave_up_say "$n" "still running CI") ;;
    esac
  fi
  printf '%s\t%s\t%s\t%s\n' "$n" "$t" "$s" "$say"
done)
hold_tsv=$(head -n 1 "$flaky_dir/hold.tsv" 2>/dev/null | tr -d '\r'); open_tsv=$(hold_open_say "$open_tsv" "$hold_tsv"); passed_all=$({ cat "$flaky_dir/passed.tsv" 2>/dev/null; awk -F'\t' 'NF >= 2 && $2 != "" { print $1 "\tCould not land: " $2 }' "$flaky_dir/tried-why.tsv" 2>/dev/null; } | tr -d '\r' | awk -F'\t' '!s[$1]++'); open_tsv=$(passed_open_say "$open_tsv" "$passed_all") # a green change held for others (queue/wait.sh), or left with why (queue/passed.sh)
# The open batch pull request, if any.
batch_row=$(printf '%s\n' "$titles" | awk -F'\t' '$6 ~ /^batch-[0-9][0-9][0-9][0-9]-/ && ($4 ~ /<!-- merge-queue:batch -->/ || $4 ~ /^One integration run for the pull requests below/) { print $1; exit }')
batch_tsv=""
# The batch the queue is building or testing now, from its own batch.state
# (written at each change of shape): members in order with titles, the
# anchor, its pull request and the run it waits on, the runner.
bstate=$(tr -d '\r' < "$flaky_dir/batch.state" 2>/dev/null)
if printf '%s\n' "$bstate" | grep -q '^member	'; then
  bs_pr=$(printf '%s\n' "$bstate" | awk -F'\t' '$1 == "pr" { v = $2 } END { print v }')
  bs_run=$(printf '%s\n' "$bstate" | awk -F'\t' '$1 == "run" { v = $2 } END { print v }')
  bdone=""; btotal=""; brunner=""; bmin=""
  if [ -n "$bs_run" ]; then
    prog=$(gh api "repos/{owner}/{repo}/actions/runs/$bs_run/jobs?per_page=100" --jq '"\([.jobs[] | select(.status == "completed")] | length)\t\(.jobs | length)\t\([.jobs[] | select(.status == "in_progress") | .runner_name // empty] | first // "")"' 2>/dev/null | tr -d '\r')
    bdone=$(printf '%s' "$prog" | cut -f1); btotal=$(printf '%s' "$prog" | cut -f2); brunner=$(printf '%s' "$prog" | cut -f3)
    [ "${btotal:-0}" -gt 0 ] 2>/dev/null && bmin=$(( (btotal - bdone) * ${QUEUE_JOB_MINUTES:-4} ))
  fi
  batch_tsv=$(batch_from_state "$bstate" "$bdone" "$btotal" "$bmin" "$brunner")
  [ -n "$bs_pr" ] && batch_row=""
fi
if [ -z "$batch_tsv" ] && [ -n "$batch_row" ]; then
  bbody=$(gh api "repos/{owner}/{repo}/pulls/$batch_row" --jq '.body // ""' 2>/dev/null)
  members=$(batch_members "$bbody" | tr '\n' ' ' | sed 's/ $//')
  anchor=$(printf '%s\n' $members | head -n 1)
  bsha=$(gh api "repos/{owner}/{repo}/pulls/$batch_row" --jq .head.sha 2>/dev/null)
  prog=$(gh api "repos/{owner}/{repo}/commits/$bsha/check-runs?per_page=100" --jq '[.check_runs[] | .status] | "\(map(select(. == "completed")) | length)\t\(length)"' 2>/dev/null | tr -d '\r')
  bdone=${prog%%	*}; btotal=${prog#*	}
  bmin=""; [ "${btotal:-0}" -gt 0 ] 2>/dev/null && bmin=$(( (btotal - bdone) * ${QUEUE_JOB_MINUTES:-4} ))
  batch_tsv=$(printf '%s\t%s\t%s\t%s\t%s\t%s' "$batch_row" "$members" "$anchor" "${bdone:-0}" "${btotal:-0}" "$bmin")
fi

# 2. What the queue keeps locally.
now_line=$(head -n 1 "$flaky_dir/now" 2>/dev/null | tr -d '\r')
checking=""; building=""
case "$now_line" in
  checking\ *) checking=${now_line#checking } ;;
  building\ *) building=${now_line#building } ;;
esac
# The clashes file: "leftOut\twith\twith's title\tfiles\twhy\trounds\tsince"
# per line, the last two from the queue's record of rounds missed in a row
# (an older queue wrote "leftOut with", or no rounds). Fields are cut, never
# read with a tab IFS: read collapses empty tab fields, and a clash once
# published its told flag where the file's name belongs.
clashes_tsv=$(tr -d '\r' < "$flaky_dir/clashes" 2>/dev/null | awk -F'\t' 'NF >= 2 { printf "%s\t%s\t%s\t%s\t%s\tyes\t%s\t%s\n", $1, $2, $3, $4, $5, $6, $7; next } { split($0, a, " "); if (a[2] != "") printf "%s\t%s\t\t\t\tyes\t\t\n", a[1], a[2] }')
attention_tsv=$(awk -F'\t' 'NF >= 2' "$flaky_dir/attention.tsv" 2>/dev/null)
paused_until=""
if [ "$mode" = idle ]; then
  pu=$(gh api "repos/{owner}/{repo}/actions/variables/QUEUE_PAUSED_UNTIL" --jq .value 2>/dev/null || true)
  if [ -n "$pu" ] && [ "$(date -u -d "$pu" +%s 2>/dev/null || echo 0)" -gt "$now_epoch" ]; then mode=paused; paused_until=$pu; fi
fi

# 3. Main, landed, runners, deploy.
# Main and what landed are read from GitHub, not the local origin/main ref:
# right after the queue merges through the API that ref is stale until a
# fetch, and the first end-of-drain write once listed everything but the
# pull request that had just landed. It also lets this run from any
# checkout.
main_sha=$(gh api "repos/{owner}/{repo}/commits/$base" --jq '.sha[0:7]' 2>/dev/null | tr -d '\r')
[ -n "$main_sha" ] || main_sha=$(git rev-parse "origin/$base" 2>/dev/null | cut -c1-7)
# Main's state is the last gate's result (gate.sh last), with the time the
# gate ran: main gets no run per landing, so its push runs are no record.
main_gate=$(gate_last_cached "$flaky_dir" "$main_sha" "$now_epoch") # kept two minutes (queue/gate-last.sh, #4830)
main_state=$(gate_main_state "$main_gate")
main_checked=$(gate_checked_at "$main_gate")
main_why=""; main_proven=""; [ "$main_state" = red ] || ! command -v main_proven_at >/dev/null 2>&1 || main_proven=$(main_proven_at "$base") # a batch's run on main's very tree proved it (#3705)
[ "$main_state" = red ] && main_why=$(gate_kept "$flaky_dir" why "$now_epoch" | tr -d '\r')
# A red main names its failing tests (at most five), joined by the unit separator so the tab-separated main field holds them.
main_failing=""
[ "$main_state" = red ] && main_failing=$(gate_kept "$flaky_dir" failing "$now_epoch" | tr -d '\r' | head -n 5 | tr '\n' '\037')
landed_src=$(gh api "repos/{owner}/{repo}/commits?sha=$base&per_page=40" --jq '.[] | "\(.commit.message | split("\n")[0])\t\(.commit.committer.date)\t\(.sha)"' 2>/dev/null | tr -d '\r')
[ -n "$landed_src" ] || landed_src=$(git log "origin/$base" -n 40 --format='%s%x09%cI%x09%H' 2>/dev/null)
landed_tsv=$(printf '%s\n' "$landed_src" | awk -F'\t' '{ if (match($1, /\(#[0-9]+\)/)) { n = substr($1, RSTART + 2, RLENGTH - 3); how = ($1 ~ /\[batch/ || $1 ~ /^batch PR/ || $1 ~ /merged into main/) ? "batch" : "serial"; t = $1; sub(/ \(#[0-9]+\).*$/, "", t); if (!(n in seen)) { seen[n] = 1; printf "%s\t%s\t%s\t%s\t%s\n", n, t, how, $2, $3; c++ } } if (c >= 10) exit }')
# Whether each landing ships anything, by the deploy gate's own rule over its
# commit against its first parent: a deploy card lists one that ships nothing
# apart (spec 005). Each commit is asked once, and kept in ships.tsv; one
# not at hand here is left unsaid.
# How long this pass waited for the queue's own lock (queue/state.sh,
# take_lock), and, for a landing that went through a batch, how long the
# batch's one shared run took (queue/batch.sh): best-effort facts for Cost
# (spec 005, "Cost shows where a landing's time went"), 0 when not tracked.
# The lock wait is every row's; the batch wait and a late "CI passed" (signoff-lib.sh) only a "batch"
# row's. An unsaid "ships" is "-": an empty column would shift the figures after it.
lock_wait_seconds=$(tr -d '\r' < "$flaky_dir/lock-wait.seconds" 2>/dev/null); case "$lock_wait_seconds" in ''|*[!0-9]*) lock_wait_seconds=0 ;; esac
batch_run_seconds=$(tr -d '\r' < "$flaky_dir/batch-run.seconds" 2>/dev/null); case "$batch_run_seconds" in ''|*[!0-9]*) batch_run_seconds=0 ;; esac; batch_gather_seconds=$(tr -d '\r' < "$flaky_dir/batch-gather.seconds" 2>/dev/null); case "$batch_gather_seconds" in ''|*[!0-9]*) batch_gather_seconds=0 ;; esac
late_seconds=$(tr -d '\r' < "$flaky_dir/passed-late.tsv" 2>/dev/null | cut -f1); case "$late_seconds" in ''|*[!0-9]*) late_seconds=0 ;; esac; late_cause=$(tr -d '\r' < "$flaky_dir/passed-late.tsv" 2>/dev/null | cut -s -f2)
landed_tsv=$(printf '%s\n' "$landed_tsv" | sed '/^$/d' | while IFS= read -r l; do
  ls_sha=$(printf '%s' "$l" | cut -f5); ls_ships=""
  ls_how=$(printf '%s' "$l" | cut -f3)
  if [ -n "$ls_sha" ] && [ -f .claude/deploy.json ] && [ -f "$here/deploy-gate.sh" ]; then
    ls_ships=$(awk -F'\t' -v s="$ls_sha" '$1 == s { print $2; exit }' "$flaky_dir/ships.tsv" 2>/dev/null)
    if [ -z "$ls_ships" ] && git cat-file -e "$ls_sha^{commit}" 2>/dev/null; then
      case "$(sh "$here/deploy-gate.sh" --ships "$ls_sha^1" "$ls_sha" 2>/dev/null)" in build) ls_ships=yes ;; skip) ls_ships=no ;; esac
      [ -z "$ls_ships" ] || printf '%s\t%s\n' "$ls_sha" "$ls_ships" >> "$flaky_dir/ships.tsv" 2>/dev/null || true
    fi
  fi
  ls_batch=0; ls_gather=0; ls_late=0; ls_cause=""; [ "$ls_how" != batch ] || { ls_batch=$batch_run_seconds; ls_gather=$batch_gather_seconds; ls_late=$late_seconds; ls_cause=$late_cause; }
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$(printf '%s' "$l" | cut -f1-4)" "${ls_ships:--}" "$lock_wait_seconds" "$ls_batch" "$ls_gather" "$ls_late" "$ls_cause"
done)
# The steps agents held until another pull request lands, as the drain's end last read them.
waits_tsv=$(awk -F'\t' 'NF >= 3' "$flaky_dir/after.tsv" 2>/dev/null)
runners_tsv=""
rr=$(build_runner_counts | cut -f1,2) # build machines only: the sign-off place is never one
if [ -n "$rr" ]; then
  queued=$(gh api "repos/{owner}/{repo}/actions/runs?status=queued&per_page=50" --jq '.workflow_runs | length' 2>/dev/null || echo 0)
  longest=$(gh api "repos/{owner}/{repo}/actions/runs?status=queued&per_page=50" --jq --arg now "$now_epoch" '[.workflow_runs[] | (($now | tonumber) - (.created_at | fromdate)) / 60 | floor] | max // 0' 2>/dev/null || echo 0)
  runners_tsv=$(printf '%s\t%s\t%s' "$rr" "${queued:-0}" "${longest:-0}")
fi
# A run on main that GitHub left queued over ten minutes with every runner idle is said as GitHub's wait.
main_waiting=""
main_runs=$(gh api "repos/{owner}/{repo}/actions/workflows/${QUEUE_CI_WORKFLOW:-ci.yml}/runs?branch=$base&status=queued&per_page=10" --jq '.workflow_runs[] | [.id, "main", .status, .event, (.created_at | fromdate)] | @tsv' 2>/dev/null | tr -d '\r')
if [ -n "$main_runs" ] && [ -n "$rr" ]; then
  main_idle=no; [ "${rr%%	*}" -gt 0 ] 2>/dev/null && [ "${rr#*	}" = 0 ] && main_idle=yes
  main_waiting=$(main_waiting_said "$(main_unassigned "$main_runs" "$now_epoch" "$main_idle")")
fi
main_waiting=$(printf "%s %s %s" "$main_waiting" "$(main_rerun_card "$main_sha")" "$(command -v main_covers_for >/dev/null && main_covers_for "$main_runs" "$here/gate.sh" "$flaky_dir" "$now_epoch" "$main_sha")" | sed 's/  */ /g; s/^ //; s/ $//') # what the queue did about a failed check of main (queue/main-rerun.sh, #6022), and the landings a waiting landing's run covers (#4002)
deploy_line=""; [ -f .claude/deploy.json ] && [ -f "$here/deploy-gate.sh" ] && deploy_line=$(sh "$here/deploy-gate.sh" --last "$base" 2>/dev/null | head -n 1)

# 4. Compose.
# The stop line a drain left (merge-queue.sh), said while the queue is idle.
stopped_line=""; [ "$mode" = idle ] && stopped_line=$(head -n 1 "$flaky_dir/stopped" 2>/dev/null | tr -d '\r')
say=$(publish_say "$open_tsv" "$batch_tsv" "$building" "$clashes_tsv" "$attention_tsv" "$runners_tsv" "$deploy_line" "$mode" "$paused_until" "$stopped_line")
# A token that cannot keep a runner for the batch and main (runs.sh, runner_labels_keep).
say=$(say_with_need "$say" "$(head -n 1 "$flaky_dir/runner-labels" 2>/dev/null | cut -f2)")
# How many machines are kept for landing right now (runs.sh, runner_labels_keep; rules-requests.sh, keep_count).
say=$(say_with_kept "$say" "$(head -n 1 "$flaky_dir/runner-kept" 2>/dev/null | tr -d '\r')")
# A line the queue left for the Queue tab (queue_notice in queue/lock.sh: a takeover, a serial landing as a batch) leads for fifteen minutes.
nt=$(awk -F'\t' -v now="$now_epoch" 'NF >= 2 && now - $1 < 900 { l = $2 } END { print l }' "$flaky_dir/notice.tsv" 2>/dev/null); [ -z "$nt" ] || say="$nt $say"
now_iso=$(date -u +%Y-%m-%dT%H:%M:%SZ)
json=$(publish_json "$open_tsv" "$batch_tsv" "$building" "$clashes_tsv" "$landed_tsv" "$runners_tsv" "$attention_tsv" "$(printf '%s\t%s\t%s\t%s\t%s\t%s' "$main_sha" "$main_state" "$main_checked" "$main_waiting" "$main_failing" "$main_why" "$main_proven")" "$deploy_line" "$mode" "$paused_until" "$checking" "$say" "$now_iso" "$rush_tsv" "$waits_tsv")
json=$(hold_json_add "$json" "$(hold_json "$open_tsv" "$hold_tsv")"); json=$(long_line_json_add "$json" "$open_tsv" "$(printf '%s' "$batch_tsv" | cut -f2)" "${QUEUE_BATCH_MAX:-8}")
json=$(kept_json_add "$json" "$(tr -d '\r' < "$flaky_dir/kept.machines" 2>/dev/null)") # the free and the lent kept machines, for the Machines list (#2906)
json=$(ended_runs_json_add "$json"); json=$(deploy_gate_json_add "$json" "$(cat "$flaky_dir/deploy-gate.tsv" 2>/dev/null)"); json=$(runner_labels_json_add "$json" "$(head -n 1 "$flaky_dir/runner-labels" 2>/dev/null | cut -f2)"); json=$(stale_queued_json_add "$json" "$(cat "${QUEUE_STALE_RUNS:-$flaky_dir/stale-runs.tsv}" 2>/dev/null)") # the Machines list says when the queue cannot manage which machines are kept (#3005); the Queue tab's band, the runs GitHub never started (#2827)

# 5. Only a change worth a write: the time stamp and the two numbers that
# tick with time (how long a queued run has waited, a batch's minutes left)
# are left out of the signature, or an idle queue would rewrite every minute.
if [ "$print_only" = no ]; then
  sig=$(printf '%s' "$(publish_body "$say" "$open_tsv" "$batch_tsv" "$landed_tsv" "$json" no)" | sed 's/"updatedAt":"[^"]*"//; s/"longestWaitMinutes":[0-9a-z]*//; s/"minutesLeft":[0-9a-z]*//' | git hash-object --stdin 2>/dev/null)
  if [ -f "$flaky_dir/published.sig" ] && [ "$(cat "$flaky_dir/published.sig")" = "$sig" ]; then exit 0; fi
fi

# 6. Under service: the state goes to the repository's SipNShip dashboard,
# with the queue's wait lines. The token is SIPNSHIP_REPO_TOKEN in CI, or
# this machine's (npx sipnship connect --repo). With no token, or after an
# hour of failed sends, the issue is written as well. One request, three
# seconds at most; only the status is read, and never stops a merge.
write_issue=yes; moved_note=""
if [ "$switch" = service ] && [ "$print_only" = no ]; then
  if ! service_sign_in; then
    : # Not signed in to SipNShip: the queue writes its issue, as it always did.
  else
    sn_token=$sv_token; sn_id=$sv_id
    service_body "$json" "$(service_waits_json "$(cat "$flaky_dir/waits.tsv" 2>/dev/null)" $((now_epoch - 7 * 86400)))" > "$flaky_dir/service.body"
    if [ "$(wc -c < "$flaky_dir/service.body" | tr -d ' ')" -gt 65536 ]; then sn_status=413
    else
      sn_post() { printf 'Authorization: Bearer %s\n' "$sn_token" | curl -s -o /dev/null -w '%{http_code}' --max-time 10 -X POST -H @- -H 'content-type: application/json' --data-binary @"$flaky_dir/service.body" "${SIPNSHIP_URL:-https://sipnship.dev}/v1/repos/$sn_id/queue"; }
      sn_status=$(service_send sn_post)
    fi
    sn_outcome=$(service_outcome "$sn_status")
    case "$sn_outcome" in
      ok)
        write_issue=no
        printf '' > "$flaky_dir/service.failing-since"
        printf '' > "$flaky_dir/service.said"
        # The issue says once where the picture now lives.
        if [ ! -f "$flaky_dir/service.moved" ]; then
          write_issue=yes; : > "$flaky_dir/service.moved"
          moved_note="The merge queue's picture now lives on the SipNShip dashboard, ${SIPNSHIP_URL:-https://sipnship.dev}/, and this issue is no longer kept current."
        fi ;;
      rate_limited) write_issue=no ;;
      *)
        since=$(cat "$flaky_dir/service.failing-since" 2>/dev/null | tr -d '\r')
        [ -n "$since" ] || { since=$now_epoch; printf '%s\n' "$since" > "$flaky_dir/service.failing-since"; }
        if [ "$(cat "$flaky_dir/service.said" 2>/dev/null)" != "$sn_outcome" ]; then
          service_say "$sn_outcome" "$sn_status"; echo
          printf '%s' "$sn_outcome" > "$flaky_dir/service.said"
        fi
        write_issue=$(service_issue_too "$since" "$now_epoch") ;;
    esac
  fi
fi
if [ "$write_issue" = no ]; then
  # A failed send keeps no signature, so the next run sends the latest state again.
  case "${sn_outcome:-}" in ok|rate_limited) printf '%s\n' "$sig" > "$flaky_dir/published.sig" ;; esac
  printf '%s\n' "$now_epoch" > "$flaky_dir/published.at"
  exit 0
fi

# 7. The issue: found by title and label, created when missing.
issue=$(gh api "repos/{owner}/{repo}/issues?labels=queue&state=all&per_page=20" --jq '[.[] | select(.title == "Merge queue")] | .[0] | "\(.number)\t\(.state)"' 2>/dev/null | tr -d '\r')
first=no
if [ -z "$issue" ] || [ "$issue" = "null	null" ]; then first=yes; fi
body=$(publish_body "$say" "$open_tsv" "$batch_tsv" "$landed_tsv" "$json" "$first")
if [ "$print_only" = yes ]; then printf '%s\n' "$body"; exit 0; fi
[ -n "$moved_note" ] && body="$moved_note

$body"
printf '%s' "$body" > "$flaky_dir/published.body"
if [ "$first" = yes ]; then
  num=$(self_issue merge-queue "Merge queue" "$flaky_dir/published.body" queue "$(state_label parked "$(project_label_form)")" 2>"$flaky_dir/publish.err") || { echo "Could not create the Merge queue issue: $(head -n 1 "$flaky_dir/publish.err")" >&2; exit 0; }
  num=${num%% *}; echo "Created the Merge queue issue #$num; pin it from its page so it stays at the top."
else
  num=${issue%%	*}; st=${issue#*	}
  if [ "$st" = closed ]; then
    gh api -X PATCH "repos/{owner}/{repo}/issues/$num" -f state=open >/dev/null 2>&1 && echo "Reopened the Merge queue issue #$num, which the queue keeps."
  fi
  gh api -X PATCH "repos/{owner}/{repo}/issues/$num" -F body=@"$flaky_dir/published.body" >/dev/null 2>"$flaky_dir/publish.err" || { echo "Could not update the Merge queue issue #$num: $(head -n 1 "$flaky_dir/publish.err")" >&2; exit 0; }
fi
printf '%s\n' "$sig" > "$flaky_dir/published.sig"
printf '%s\n' "$now_epoch" > "$flaky_dir/published.at"
exit 0
