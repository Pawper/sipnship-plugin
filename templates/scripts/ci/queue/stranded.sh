#!/bin/sh
# Jobs already waiting for machines that are gone, started again once (#4139). Sourced by queue/runs.sh;
# functions only. The rule is stranded_run_act in queue/rules-keep.sh.
[ -z "${here:-}" ] || [ ! -f "$here/queue/file-lock.sh" ] || . "$here/queue/file-lock.sh" # queue_make_new, the claim of a run

# stranded_restart: waiting jobs that no online machine can take any longer are started again, once, by themselves
# (#4139). Run at each keep tick (a drain's round, the ten-minute look), whoever switched the keeping, so it also
# follows a person's change of the variable. GitHub starts again only a run that has ended, never one job that waits,
# so a run is stopped and started again whole, and only one with nothing finished or running beyond its few-second
# classify step (stranded_run_act): a run with test parts done is left, losing nothing. Once for a run: its attempt
# must still be the first, and the claim is made in the user's own folder before the call, so two queue runs never
# start the same one twice. Only a run of an open pull request at its head, never one paused for a rushed change, and
# never a batch's or a rush test head's run: the queue waits on those, and its own road already restarts a stopped one.
# A list that cannot be read starts nothing. A Linux job waiting for a Linux machine that went offline is the same
# case and needs no more code. At most once in STRANDED_EVERY seconds in one process.
#
# A run that was stopped but whose start was refused is not left: nothing else is sure to start it (the drain's
# retry looks only at a red change and only while a drain runs), so each later look tries the start again from the
# claim, at most STRANDED_TRIES_MAX times in all (default 3), and the log says what is true.
stranded_restart() {
  [ "${QUEUE_RESTART_STRANDED:-yes}" = yes ] || return 0
  sw_now=$(date +%s); [ $((sw_now - ${sw_last:-0})) -ge "${STRANDED_EVERY:-120}" ] || return 0
  sw_last=$sw_now
  sw_dir=${SIPNSHIP_QUEUE_STATE:-${HOME:-.}/.sipnship/queue}/restarted; mkdir -p "$sw_dir" 2>/dev/null || return 0
  stranded_pending
  sw_runs=$({ for sw_st in queued in_progress; do
    gh api "repos/{owner}/{repo}/actions/workflows/${QUEUE_CI_WORKFLOW:-ci.yml}/runs?event=pull_request&status=$sw_st&per_page=100" \
      --jq '.workflow_runs[] | [.id, .head_branch, .head_sha, (.run_attempt // 1)] | @tsv' 2>/dev/null || true
  done; } | tr -d '\r') || return 0
  [ -n "$sw_runs" ] || return 0
  sw_mach=$(GH_TOKEN="${ADMIN_TOKEN:-${GH_TOKEN:-}}" gh api "repos/{owner}/{repo}/actions/runners?per_page=100" \
    --jq '.runners[] | [.status, ([.labels[].name] | join(",")), (.busy | tostring)] | @tsv' 2>/dev/null | tr -d '\r') || return 0
  [ -n "$sw_mach" ] || return 0
  sw_open=$(gh api "repos/{owner}/{repo}/pulls?state=open&per_page=100" --jq '.[] | [.head.ref, .head.sha] | @tsv' 2>/dev/null | tr -d '\r') || return 0
  # The parts the project runs on its Linux machine (scripts/ci/linux-parts.txt, #5633): a waiting one may move to a free one.
  sw_linux=$(sed 's/#.*//' "${LINUX_PARTS_FILE:-$here/linux-parts.txt}" 2>/dev/null | tr -d '\r' | awk 'NF { printf "%s ", $1 }') || sw_linux=""
  while IFS="$tab" read -r sw_id sw_ref sw_sha sw_att; do
    [ -n "$sw_id" ] && [ "${sw_att:-1}" = 1 ] || continue
    case "$sw_ref" in batch-*|rush-*) continue ;; esac
    printf '%s\n' "$sw_open" | grep -qxF "$sw_ref$tab$sw_sha" || continue
    sw_jobs=$(gh api "repos/{owner}/{repo}/actions/runs/$sw_id/jobs?filter=latest&per_page=100" \
      --jq '.jobs[] | [.name, .status, (.conclusion // ""), (.labels | join(","))] | @tsv' 2>/dev/null | tr -d '\r') || continue
    [ "$(stranded_run_act "$sw_jobs" "$sw_mach" classify "$sw_linux")" = restart ] || continue
    if gh api "repos/{owner}/{repo}/git/matching-refs/queue/paused-" --jq '.[].ref' 2>/dev/null | tr -d '\r' | grep -q "^refs/queue/paused-[0-9]*-$sw_id-"; then continue; fi
    queue_make_new "$sw_dir/$sw_id" || continue # recorded before the call: the second to claim it leaves it
    gh_write api -X POST "repos/{owner}/{repo}/actions/runs/$sw_id/cancel" >/dev/null 2>&1 || continue
    printf '%s\n0\n' "$sw_ref" > "$sw_dir/$sw_id.pending" # stopped, not yet started: a later look finishes it
    stranded_start "$sw_id" "$sw_ref"
  done <<SWRUNS || true
$sw_runs
SWRUNS
  return 0
}

# stranded_start ID REF: once the stopped run has ended (bounded, seconds), start it again. On success the claim's
# pending mark goes; a refused start keeps it, counts the try, and says so in plain words.
stranded_start() {
  sw_try=0
  while [ "$sw_try" -lt "${STRANDED_TRIES:-6}" ]; do
    sw_try=$((sw_try + 1))
    [ "$(gh api "repos/{owner}/{repo}/actions/runs/$1" --jq .status 2>/dev/null | tr -d '\r')" != completed ] || break
    sleep "${STRANDED_SECONDS:-5}"
  done
  ss_n=$(sed -n 2p "$sw_dir/$1.pending" 2>/dev/null | tr -dc '0-9'); ss_n=$(( ${ss_n:-0} + 1 ))
  if gh_write api -X POST "repos/{owner}/{repo}/actions/runs/$1/rerun" >/dev/null 2>&1; then
    rm -f "$sw_dir/$1.pending"
    say "runners: the checks on $2 waited for machines that are no longer there; started again once, nothing had run yet."
  elif [ "$ss_n" -ge "${STRANDED_TRIES_MAX:-3}" ]; then
    rm -f "$sw_dir/$1.pending"
    say "runners: the checks on $2 waited for machines that are no longer there and were stopped, but could not be started again after $ss_n tries; use Run it again on them."
  else
    printf '%s\n%s\n' "$2" "$ss_n" > "$sw_dir/$1.pending"
    say "runners: the checks on $2 waited for machines that are no longer there and were stopped; the start was refused, so it is tried again at the next look (try $ss_n of ${STRANDED_TRIES_MAX:-3})."
  fi
}

# stranded_pending: each claim still marked pending (stopped, start refused) is tried again, unless the run has
# meanwhile been started by anyone (its attempt moved on) or is not yet ended. Reads sw_dir.
stranded_pending() {
  # An earlier version kept a claim as a folder with the mark inside it: the mark moves beside the folder, which still
  # counts as the claim.
  for sp_f in "$sw_dir"/*/pending; do
    [ ! -f "$sp_f" ] || mv -f "$sp_f" "${sp_f%/pending}.pending" 2>/dev/null || true
  done
  for sp_f in "$sw_dir"/*.pending; do
    [ -f "$sp_f" ] || continue
    sp_id=$(basename "$sp_f" .pending); sp_ref=$(sed -n 1p "$sp_f")
    sp_run=$(gh api "repos/{owner}/{repo}/actions/runs/$sp_id" --jq '[.status, (.run_attempt // 1)] | @tsv' 2>/dev/null | tr -d '\r') || continue
    [ -n "$sp_run" ] || continue # unread: tried again at the next look
    case "$sp_run" in
      completed"$tab"1) stranded_start "$sp_id" "$sp_ref" ;;
      *"$tab"1) : ;; # still ending
      *) rm -f "$sp_f" ;; # started by someone: nothing is left to do
    esac
  done
}
