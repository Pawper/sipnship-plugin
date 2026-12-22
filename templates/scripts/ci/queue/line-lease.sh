#!/bin/sh
# The runner line's lease, checked by the queue's own scheduled run (spec 009,
# "The line for runners"). Run by queue-drain.yml after the checkout, only
# while CI_LINE is "on" or CI_LINE_UNTIL holds a time; with both unset the
# step is skipped and nothing here runs.
#
# The values the run started with only decide whether to look: the switch
# and the lease are read live first, so a renewal made after the run was
# queued is never undone. Then:
#   - the switch on and the lease run out (scripts/ci/queue/rules-line.sh):
#     the switch goes off, so every push starts its own checks again;
#   - the switch off while the lease is still a time: SipNShip is turning it
#     off or on this minute, so nothing is done until the lease runs out;
#   - the switch off and the lease run out: straight to the next step;
#   - while the switch is on and nothing is to be written, one write to a
#     throwaway variable (CI_LINE_PROBE) shows the queue may turn it off when
#     it must; when it may not, a warning says so once, naming who acts;
#   - a change in an open batch is left to the batch's run while it is open;
#   - each open change from this repository whose own run the switch left
#     without its checks gets them, once: its first run is started again,
#     and the lease stays until that run has ended; a run started again that
#     skipped its checks again (it read the switch as it was) has them
#     started by dispatch instead (rules-line.sh, line_give_back), once: the
#     heads sent are kept in CI_LINE_GIVEN for this hold, since a dispatched
#     run says nothing on its head until a machine takes it; one not ended
#     yet keeps the lease, so a later run sees to it once it has;
#   - then, only when the switch is still off and the lease is still what
#     was first read (SipNShip did not renew it meanwhile), the lease is
#     cleared to "none", never to an empty value.
# A switch turned on by hand, with no lease, is left alone. While the hold is
# healthy, a change's own run left from the time the line was off that has
# started no part is stopped and started again, so the line checks it (#5216).
#
# Usage: sh scripts/ci/queue/line-lease.sh
#   GH_REPO, GH_TOKEN (reads and re-runs; the workflow's own token). The
#   variables are read and written with the first sign-in GitHub takes:
#   QUEUE_MERGE_TOKEN (the secret QUEUE_TOKEN), QUEUE_SIGNIN_TOKEN (the one
#   the drain signed in with), then the queue's own App (QUEUE_APP_ID and
#   QUEUE_APP_KEY, its token minted here); reads try GH_TOKEN last. Before all
#   of them, SipNShip's own app, for the variables alone
#   (queue-landing-token.sh), when the run has an identity token.
#   CI_LINE_SNAPSHOT and CI_LINE_UNTIL_SNAPSHOT: the values the run started
#   with, used only when the live read fails. Never fatal; exits 0.
here=$(cd "$(dirname "$0")" && pwd)
. "$here/rules-line.sh"
[ ! -f "$here/rules-serial.sh" ] || . "$here/rules-serial.sh"
repo=${GH_REPO:-}
[ -n "$repo" ] || { echo "line-lease: GH_REPO is not set; nothing done."; exit 0; }

# The queue's own App, minted once when it is set up; masked in the log.
app_token=""
if [ -n "${QUEUE_APP_ID:-}" ] && [ -f "$here/../queue-app-token.sh" ]; then
  app_token=$(sh "$here/../queue-app-token.sh" 2>/dev/null) || app_token=""
  [ -z "$app_token" ] || echo "::add-mask::$app_token"
fi
# SipNShip's own app first, for the variables alone; nothing to make or keep.
sip_token=""
if [ -n "${ACTIONS_ID_TOKEN_REQUEST_URL:-}" ] && [ -f "$here/../queue-landing-token.sh" ]; then
  sip_token=$(sh "$here/../queue-landing-token.sh" variables 2>/dev/null) || sip_token=""
  [ -z "$sip_token" ] || echo "::add-mask::$sip_token"
fi
# var_gh reads|writes ARGS...: gh with each sign-in in turn until GitHub takes
# one; its output, or the last refusal and a failure. A 404 from a sign-in that sees the project ends the turn;
# from one that cannot see it, the next is tried, and when none can the answer is a failure, never a 404.
var_gh() {
  vg_kind=$1; shift
  vg_err="the queue has no sign-in here that may change the repository's variables"
  vg_last=""; [ "$vg_kind" != reads ] || vg_last=${GH_TOKEN:-}
  for vg_t in "$sip_token" "${QUEUE_MERGE_TOKEN:-}" "${QUEUE_SIGNIN_TOKEN:-}" "$app_token" "$vg_last"; do
    [ -n "$vg_t" ] || continue
    vg_out=$(GH_TOKEN="$vg_t" gh "$@" 2>&1) && { printf '%s' "$vg_out"; return 0; }
    vg_err=${vg_out:-GitHub refused it}
    case "$vg_err" in *"HTTP 404"*|*"Not Found"*)
      # "Not found" from a sign-in that sees the project is the answer (the variable is not set). From one that
      # cannot see the project at all it says nothing, so the next sign-in is tried.
      if GH_TOKEN="$vg_t" gh api "repos/$repo" --jq .id >/dev/null 2>&1; then break; fi
      vg_err="no sign-in here can see the repository" ;;
    esac
  done
  printf '%s' "$vg_err"; return 1
}
# var_read NAME: its value, or nothing when it is not set; fails when it could not be read.
var_read() {
  vr_out=$(var_gh reads api "repos/$repo/actions/variables/$1" --jq '.value // ""') && {
    printf '%s' "$vr_out" | tr -d '\r'; return 0; }
  case "$vr_out" in *"HTTP 404"*|*"Not Found"*) return 0 ;; esac
  return 1
}
# var_write NAME VALUE: sets it, or prints why not and fails. Never an empty value.
var_write() {
  [ -n "${2:-}" ] || { echo "an empty value is never written"; return 1; }
  vw_err=$(var_gh writes api -X PATCH "repos/$repo/actions/variables/$1" -f name="$1" -f value="$2") && return 0
  case "$vw_err" in *"HTTP 404"*|*"Not Found"*)
    vw_err=$(var_gh writes api -X POST "repos/$repo/actions/variables" -f name="$1" -f value="$2") && return 0 ;;
  esac
  printf '%s' "$vw_err" | tr -d '\r' | head -n 1
  return 1
}
# warn_stuck WHY: plain words where a person sees them; GitHub's own answer in the log only.
warn_stuck() {
  echo "::warning title=Your checks still wait for SipNShip's order::SipNShip could not hand the order of your checks back to GitHub, so new pushes wait for their checks. The next run of the queue tries again."
  echo "Why the switch could not be turned off: $1"
}
# lower VALUE: GitHub's own expressions compare without regard to case, and so does this.
lower() { printf '%s' "${1:-}" | tr -d '\r' | tr '[:upper:]' '[:lower:]'; }
at_words() { date -d "@$1" '+%H:%M %Z' 2>/dev/null || date -r "$1" '+%H:%M %Z' 2>/dev/null || echo "$1"; }

now=$(date -u +%s)
sw=$(var_read CI_LINE) || { sw=${CI_LINE_SNAPSHOT:-}; echo "The switch could not be read live; using the value this run started with."; }
until=$(var_read CI_LINE_UNTIL) || { until=${CI_LINE_UNTIL_SNAPSHOT:-}; echo "SipNShip's hold could not be read live; using the value this run started with."; }
lapsed=$(line_lease_lapsed "$until" "$now")
sw=$(lower "$sw")

# probe: while the switch is on and nothing is to be written, one write to a
# throwaway variable shows the queue may turn the switch off when it must;
# when it may not, said once in this run, in plain words, naming who acts.
probe() {
  if pr_why=$(var_write CI_LINE_PROBE "$(date -u +%Y-%m-%dT%H:%M:%SZ)"); then
    echo "The queue can hand the order of your checks back to GitHub on its own when it must."
  else
    line_probe_warning
    echo "Why the queue could not show it: $pr_why"
  fi
}

# stop_fallbacks: with the switch on and the hold healthy, a change's own run
# from the time the line was off that has started no part is stopped, then
# started again, so it reads the switch now: it skips its checks and hands
# over to the line, and its stopped sign-off is replaced. One read when no own
# run is unfinished. A held or paused change, a change in an open batch and a
# fork's change are left alone, and so is every run of a project whose CI does
# not read the switch (stopping one there would only start it over).
stop_fallbacks() {
  sf_runs=$(gh api "repos/$repo/actions/workflows/ci.yml/runs?event=pull_request&per_page=50" --jq '.workflow_runs[] | select(.status != "completed") | [.id, .head_sha] | @tsv' 2>/dev/null | tr -d '\r') || return 0
  [ -n "$sf_runs" ] || return 0
  sf_listed=$(gh api "repos/$repo/pulls?state=open&per_page=100" --jq '.[] | select(.head.repo.full_name == .base.repo.full_name) | (select([.labels[].name] | any(. == "queue:hold" or . == "queue:paused") | not) | [.number, .head.sha] | @tsv), (select((.body // "") | (contains("<!-- merge-queue:batch -->") or startswith("One integration run for the pull requests below"))) | .body)' 2>/dev/null | tr -d '\r') || return 0
  sf_batched=""; ! command -v batch_members >/dev/null 2>&1 || sf_batched=" $(batch_members "$sf_listed" | tr '\n' ' ') "
  sf_reads=""; sf_done=0
  while IFS="$(printf '\t')" read -r sf_id sf_sha; do
    [ -n "$sf_sha" ] || continue
    sf_n=$(printf '%s\n' "$sf_listed" | awk -F'\t' -v s="$sf_sha" '$2 == s && $1 ~ /^[0-9]+$/ { print $1; exit }')
    [ -n "$sf_n" ] || continue
    case "$sf_batched" in *" $sf_n "*) continue ;; esac
    sf_jobs=$(gh api "repos/$repo/actions/runs/$sf_id/jobs?per_page=100" --jq '.jobs[] | [.name, .status, (.conclusion // "")] | @tsv' 2>/dev/null </dev/null) || continue
    [ "$(line_fallback_unstarted "$sf_jobs")" = yes ] || continue
    if [ -z "$sf_reads" ]; then
      sf_reads=$(gh api -H "Accept: application/vnd.github.raw+json" "repos/$repo/contents/.github/workflows/ci.yml" 2>/dev/null </dev/null) || return 0
      case "$sf_reads" in *"vars.CI_LINE != 'on'"*) ;; *) return 0 ;; esac
    fi
    gh api -X POST "repos/$repo/actions/runs/$sf_id/cancel" >/dev/null 2>&1 </dev/null || continue
    if ! sf_ended "$sf_id"; then
      gh api -X POST "repos/$repo/actions/runs/$sf_id/force-cancel" >/dev/null 2>&1 </dev/null || true
      sf_ended "$sf_id" || { echo "#$sf_n: its own run $sf_id was asked to stop and has not yet; start it again from the Actions page if its checks stay stopped."; continue; }
    fi
    if gh api -X POST "repos/$repo/actions/runs/$sf_id/rerun" >/dev/null 2>&1 </dev/null; then
      echo "#$sf_n: its own run had started no part, so it was stopped and SipNShip's line checks it instead."
    else
      echo "#$sf_n: its own run $sf_id was stopped and could not be started again; start it again from the Actions page."
    fi
    # A few a look, so the look stays well within its time; the next takes the rest.
    sf_done=$((sf_done + 1)); [ "$sf_done" -lt 5 ] || break
  done <<SFEOF
$sf_runs
SFEOF
}
# sf_ended ID: waits a short, bounded while for run ID to have ended.
sf_ended() {
  for sf_try in 1 2 3 4 5 6; do
    [ "$(gh api "repos/$repo/actions/runs/$1" --jq .status 2>/dev/null </dev/null | tr -d '\r')" != completed ] || return 0
    sleep "${OWN_RUN_WAIT:-5}"
  done
  return 1
}

if [ "$sw" = on ]; then
  case "$lapsed" in
    leave) echo "The switch is on with no hold of SipNShip's on it, so it was set by hand; left as it is."; probe; exit 0 ;;
    no) echo "SipNShip keeps the order of your checks until $(at_words "$(date -u -d "$until" +%s)"); nothing to do."; probe; stop_fallbacks; exit 0 ;;
  esac
  if ! why=$(var_write CI_LINE off); then warn_stuck "$why"; exit 0; fi
  if at=$(date -u -d "$until" +%s 2>/dev/null); then
    echo "SipNShip's hold on the order of your checks ran out at $(at_words "$at"); every push starts its own checks again."
  else
    echo "SipNShip's hold on the order of your checks could not be read, so it counts as run out; every push starts its own checks again."
  fi
elif [ "$lapsed" = leave ]; then
  echo "The switch is off and SipNShip holds nothing; nothing to give back."
  exit 0
elif [ "$lapsed" = no ]; then
  # SipNShip is turning the switch off or on this minute: whatever it leaves
  # undone, a run after its hold runs out finishes.
  echo "The switch is off and SipNShip holds the order until $(at_words "$(date -u -d "$until" +%s)"); left to it until then."
  exit 0
fi

# Each open change from this repository whose own run the switch left without its checks gets them, once, whether
# or not a run started again reads the switch afresh (rules-line.sh, line_give_back): its first run is started again
# and the lease stays until that run has ended; a run started again that skipped its checks again has them started
# by dispatch, which runs whatever the switch says.
# One read gives both the open changes, a "NUMBER<TAB>SHA" line each, and the bodies of the open batches among them.
listed=$(gh api "repos/$repo/pulls?state=open&per_page=100" --jq '.[] | select(.head.repo.full_name == .base.repo.full_name) | ([.number, .head.sha] | @tsv), (select((.body // "") | (contains("<!-- merge-queue:batch -->") or startswith("One integration run for the pull requests below"))) | .body)' 2>/dev/null) || {
  echo "The open changes could not be read; the next run of the queue gives them their checks back."; exit 0; }
listed=$(printf '%s\n' "$listed" | tr -d '\r')
pulls=$(printf '%s\n' "$listed" | awk '/^[0-9]+\t[0-9a-z]+$/')
# A change in an open batch is proved by the batch's run, so it is not started on its own (#5215); the hold stays,
# so it gets its checks if the batch closes without landing it.
batched=""; in_batch=0
! command -v batch_members >/dev/null 2>&1 || batched=" $(batch_members "$listed" | tr '\n' ' ') "
given=0; sent=0; missed=0; waiting=0; default=""; mark=""; mark_read=""; sent_heads=""
while IFS="$(printf '\t')" read -r n sha; do
  sha=$(printf '%s' "$sha" | tr -d '\r')
  [ -n "$sha" ] || continue
  # A read that fails is missed, never taken as "no run": the lease stays, and a later run tries it again.
  run=$(gh api "repos/$repo/actions/workflows/ci.yml/runs?head_sha=$sha&event=pull_request&per_page=1" --jq '.workflow_runs[0] // empty | [.id, .status, .run_attempt] | @tsv' 2>/dev/null) || { missed=$((missed + 1)); continue; }
  run=$(printf '%s' "$run" | tr -d '\r')
  [ -n "$run" ] || continue
  id=$(printf '%s' "$run" | cut -f1); status=$(printf '%s' "$run" | cut -f2); attempt=$(printf '%s' "$run" | cut -f3)
  # A first run not ended yet is waited for without reading its jobs.
  if [ "$attempt" = 1 ] && [ "$status" != completed ]; then
    jobs=$(gh api "repos/$repo/actions/runs/$id/jobs?per_page=100" --jq '.jobs[] | [.name, (.conclusion // "")] | @tsv' 2>/dev/null) || { missed=$((missed + 1)); continue; }
    [ "$(line_run_unended "$status" "$attempt" "$jobs")" = no ] || waiting=$((waiting + 1))
    continue
  fi
  jobs=$(gh api "repos/$repo/actions/runs/$id/jobs?per_page=100" --jq '.jobs[] | [.name, (.conclusion // "")] | @tsv' 2>/dev/null) || { missed=$((missed + 1)); continue; }
  how=$(line_give_back "$status" "$attempt" "$jobs" no)
  if [ "$how" = dispatch ]; then
    # Started another way already when its head carries a "CI passed" status: never twice.
    has=$(gh api "repos/$repo/commits/$sha/statuses?per_page=100" --jq '[.[] | select(.context == "CI passed")] | length' 2>/dev/null) || { missed=$((missed + 1)); continue; }
    case "$(printf '%s' "$has" | tr -d '\r')" in ''|0) ;; *) how=none ;; esac
  fi
  if [ "$how" = dispatch ]; then
    # Sent already under this hold and still waiting for a machine (rules-line.sh, line_given_mark): never twice.
    if [ -z "$mark_read" ]; then mark=$(var_read CI_LINE_GIVEN) || { missed=$((missed + 1)); continue; }; mark_read=yes; fi
    case " $(line_given_heads "$mark" "$until" | tr '\n' ' ') " in *" $sha "*) how=none ;; esac
  fi
  case "$how:$batched" in rerun:*" $n "*|dispatch:*" $n "*) how=batched ;; esac
  case "$how" in
    batched) in_batch=$((in_batch + 1)) ;;
    wait) waiting=$((waiting + 1)) ;;
    rerun)
      if gh api -X POST "repos/$repo/actions/runs/$id/rerun" >/dev/null 2>&1; then given=$((given + 1)); else missed=$((missed + 1)); fi ;;
    dispatch)
      [ -n "$default" ] || default=$(gh api "repos/$repo" --jq .default_branch 2>/dev/null | tr -d '\r') || default=""
      if [ -n "$default" ] && gh api -X POST "repos/$repo/actions/workflows/ci.yml/dispatches" -f ref="$default" -f "inputs[pr]=$n" -f "inputs[parts]=needed" -f "inputs[head]=$sha" >/dev/null 2>&1; then
        sent=$((sent + 1)); sent_heads="$sent_heads $sha"; else missed=$((missed + 1)); fi ;;
  esac
done <<EOF
$pulls
EOF
# One write keeps the heads just sent, so a later run under this hold never sends them again while they wait.
if [ -n "$sent_heads" ] && ! why=$(var_write CI_LINE_GIVEN "$(line_given_mark "$mark" "$until" $sent_heads)"); then
  echo "The changes just started could not be marked as started ($why); a later run of the queue may start them once more."
fi
case "$given" in
  0) [ "$sent" -gt 0 ] || [ "$in_batch" -gt 0 ] || echo "No change was waiting for its checks." ;;
  1) echo "1 change had its own checks started again." ;;
  *) echo "$given changes had their own checks started again." ;;
esac
case "$sent" in
  0) ;;
  1) echo "1 change's run started again still skipped its checks, so they were started another way." ;;
  *) echo "$sent changes' runs started again still skipped their checks, so they were started another way." ;;
esac
if [ "$missed" -gt 0 ] || [ "$waiting" -gt 0 ] || [ "$given" -gt 0 ] || [ "$in_batch" -gt 0 ]; then
  [ "$in_batch" -eq 0 ] || echo "$in_batch change(s) are in an open batch, whose run proves them; if it closes without them, the next run of the queue starts theirs."
  [ "$missed" -eq 0 ] || echo "$missed change(s) could not be read or started, so SipNShip's hold stays; the next run of the queue tries again."
  [ "$waiting" -eq 0 ] || echo "$waiting change(s) are still running without their checks; the next run of the queue starts them once they end."
  [ "$given" -eq 0 ] || echo "SipNShip's hold stays until those runs end, so the next run of the queue sees each one's checks run, or starts them another way."
  exit 0
fi
# Cleared only when nothing moved meanwhile: a SipNShip that renewed its hold keeps it.
sw_now=$(var_read CI_LINE) && until_now=$(var_read CI_LINE_UNTIL) || {
  echo "The switch could not be read again; the next run of the queue clears SipNShip's hold."; exit 0; }
if [ "$(lower "$sw_now")" = on ] || [ "$until_now" != "$until" ]; then
  echo "SipNShip took the order back while this ran; its hold is left as it is."
  exit 0
fi
why=$(var_write CI_LINE_UNTIL none) || echo "SipNShip's hold could not be cleared ($why); the next run of the queue tries again, and starts nothing twice."
exit 0
