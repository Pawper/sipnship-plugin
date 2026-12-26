#!/bin/sh
# The drain's one run again of a red main's failed jobs, before anything is held for that main (#6022). Sourced by
# scripts/ci/merge-queue.sh and scripts/ci/publish-state.sh; functions only.
#
# One test that fails only because the machine was busy once held every landing until a person ran it again. Main's own
# full check (a scheduled or dispatched run on main's head, never a change's run) that failed on its first attempt has
# its failed jobs run again once, by the queue; a second failure is a red main, held as always. The queue does not
# treat main as red or as proven while the second try runs.

# main_rerun_choice ROWS: what to do about main's newest full check on its head. ROWS is the runs of main on its head,
# newest first, one per line: "id<TAB>status<TAB>conclusion<TAB>attempt<TAB>event". Prints one of
#   rerun ID    failed on its first attempt: run its failed jobs again
#   wait ID     a try is running: wait for the answer
#   red ID      failed on its second attempt (or a later): main is red, held as today
#   passed ID   passed on a second attempt: it was the machine
# or nothing when it passed the first time or no full check is there. Only the first run that decides counts; a run
# that was cancelled or skipped passes to the next.
main_rerun_choice() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' '
    NF >= 5 && ($5 == "schedule" || $5 == "workflow_dispatch") {
      if ($2 != "completed") { print "wait " $1; exit }
      if ($3 == "success") { if ($4 + 0 >= 2) print "passed " $1; exit }
      if ($3 == "failure") { print (($4 + 0 >= 2) ? "red " : "rerun ") $1; exit }
    }'
}

# main_rerun_say CHOICE JOBS: the words for the log and the Main card, nothing when there is nothing to say.
# JOBS are the failed jobs, comma separated.
main_rerun_say() {
  mrs_what=${2:-its jobs}
  case "$1" in
    rerun\ *) printf "main's check failed in %s; the queue ran it again once." "$mrs_what" ;;
    wait\ *) printf "main's check failed in %s; the queue ran it again once and is waiting for the answer." "$mrs_what" ;;
    red\ *) printf "main's check failed in %s; the queue ran it again once and it failed again, so main is red." "$mrs_what" ;;
    passed\ *) printf "main's check failed in %s; the queue ran it again once and it passed." "$mrs_what" ;;
  esac
}

# main_rerun_failed RUN: the failed jobs of the run, comma separated, or nothing when unread.
main_rerun_failed() {
  gh api "repos/{owner}/{repo}/actions/runs/$1/jobs?per_page=100" --jq '[.jobs[] | select(.conclusion == "failure") | .name] | join(", ")' 2>/dev/null | tr -d '\r'
}

# main_rerun_own ROWS: the rows without the runs a change's own check started on main's head. Those are not main's check
# and must not hide it from the choice (#6237). A change's run has a dispatched job; a run that cannot be read is left out.
main_rerun_own() {
  mo_tab=$(printf '\t')
  printf '%s\n' "$1" | tr -d '\r' | while IFS= read -r mo_row; do
    [ -n "$mo_row" ] || continue
    mo_id=${mo_row%%"$mo_tab"*}
    if [ "$(gh api "repos/{owner}/{repo}/actions/runs/$mo_id/jobs?per_page=100" --jq '[.jobs[] | select(.name == "dispatched" or (.name | startswith("dispatched (")))] | length' 2>/dev/null | tr -d '\r')" = 0 ]; then printf '%s\n' "$mo_row"; fi
  done
}

# drain_main_rerun: reads main's runs on its head, starts the failed jobs again when the choice is rerun, and keeps what
# it did in $flaky_dir/main-rerun ("sha<TAB>choice<TAB>jobs") for the picture. Sets main_rerun_waiting to yes while the
# second try runs, so the round holds nothing for a red main (redmain_round). QUEUE_MAIN_RERUN=off turns it off.
# Reads $base, $flaky_dir and $round from the drain; never fails.
drain_main_rerun() {
  main_rerun_waiting=""
  [ "${QUEUE_MAIN_RERUN:-on}" != off ] || return 0
  mr_sha=$(gh api "repos/{owner}/{repo}/commits/${base:-main}" --jq .sha 2>/dev/null | tr -d '\r')
  [ -n "$mr_sha" ] || return 0
  mr_rows=$(gh api "repos/{owner}/{repo}/actions/workflows/${QUEUE_CI_WORKFLOW:-ci.yml}/runs?branch=main&head_sha=$mr_sha&per_page=10" --jq '.workflow_runs[] | [.id, .status, (.conclusion // ""), .run_attempt, .event] | @tsv' 2>/dev/null | tr -d '\r')
  mr_rows=$(main_rerun_own "$mr_rows")
  mr_choice=$(main_rerun_choice "$mr_rows")
  if [ -z "$mr_choice" ]; then rm -f "$flaky_dir/main-rerun" 2>/dev/null || true; return 0; fi
  mr_id=${mr_choice#* }
  mr_prev=$(sed -n 1p "$flaky_dir/main-rerun" 2>/dev/null | cut -f3 | tr -d '\r')
  mr_prevc=$(sed -n 1p "$flaky_dir/main-rerun" 2>/dev/null | cut -f2 | tr -d '\r')
  mr_jobs=$(main_rerun_failed "$mr_id")
  [ -n "$mr_jobs" ] || mr_jobs=$mr_prev # a run going again shows no failed job; the last read names them
  case "$mr_choice" in
    rerun\ *)
      if gh_write api -X POST "repos/{owner}/{repo}/actions/runs/$mr_id/rerun-failed-jobs" >/dev/null 2>&1; then
        main_rerun_waiting=yes
        say "round ${round:-0}: $(main_rerun_say "$mr_choice" "$mr_jobs")"
        mr_choice="wait $mr_id"
      else
        say "round ${round:-0}: main's check failed in ${mr_jobs:-its jobs} and could not be run again this round; main is held as red."
        mr_choice="red $mr_id"
      fi ;;
    wait\ *) main_rerun_waiting=yes; say "round ${round:-0}: $(main_rerun_say "$mr_choice" "$mr_jobs") Nothing is held for main until it answers." ;;
    red\ *|passed\ *) [ "$mr_prevc" = "$mr_choice" ] || say "round ${round:-0}: $(main_rerun_say "$mr_choice" "$mr_jobs")" ;;
  esac
  printf '%s\t%s\t%s\n' "$mr_sha" "$mr_choice" "$mr_jobs" > "$flaky_dir/main-rerun" 2>/dev/null || true
  return 0
}

# main_rerun_card MAIN_SHA7: the Main card's words from what the drain kept, when it is about main's head; nothing otherwise.
main_rerun_card() {
  [ -s "$flaky_dir/main-rerun" ] || return 0
  mc_row=$(sed -n 1p "$flaky_dir/main-rerun" | tr -d '\r')
  mc_sha=$(printf '%s' "$mc_row" | cut -f1)
  case "$mc_sha" in "$1"*) ;; *) return 0 ;; esac
  main_rerun_say "$(printf '%s' "$mc_row" | cut -f2)" "$(printf '%s' "$mc_row" | cut -f3)"
}
