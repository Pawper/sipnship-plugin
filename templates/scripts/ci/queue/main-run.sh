#!/bin/sh
# Main's own check after a landing: whether it runs, waiting on it, and starting it once. Sourced by
# scripts/ci/merge-queue.sh beside queue/state.sh (ci_dispatch); functions only.

# misread_note_close: a report that main is red which misread a green main is closed as the queue starts, so no
# session has to close it by hand and what is green lands (gate.sh close-misread says which report is one).
# Asked once a queue run: the batch a drain starts itself does not ask again. Never stops the run.
misread_note_close() {
  [ -z "${QUEUE_IN_DRAIN:-}" ] && [ -f "$here/gate.sh" ] || return 0
  mnc=$(sh "$here/gate.sh" close-misread </dev/null 2>/dev/null) || return 0
  [ -z "$mnc" ] || say "The report that main was red was a misreading of a green main, so it is closed."
}

# main_run_mark: main's check for this landing has started, so main_gate_now starts no other.
main_run_mark() { [ -z "${flaky_dir:-}" ] || { mkdir -p "$flaky_dir" 2>/dev/null || true; : > "$flaky_dir/main-dispatched" 2>/dev/null || true; }; }

# main_run_of_push: 0 when the landing's own push to $base started the check there, so a second start would only
# replace it and read as cancelled (#7056). Asked only where the workflow has a push trigger and the push can start a
# run (the workflow's own token starts none). The run takes a moment to appear: looked for QUEUE_PUSH_RUN_LOOKS times
# (default 4), QUEUE_PUSH_RUN_SECONDS apart (default 5). A replaced run and a line's run for one change do not count.
main_run_of_push() {
  [ "${QUEUE_OWN_TOKEN:-}" != yes ] || [ -n "${QUEUE_MERGE_TOKEN:-}" ] || return 1
  grep -Eq '^  push:|^on:.*push' ".github/workflows/${QUEUE_CI_WORKFLOW:-ci.yml}" 2>/dev/null || return 1
  mp_sha=$(gh api "repos/{owner}/{repo}/git/ref/heads/$base" --jq .object.sha 2>/dev/null | tr -d '\r') || return 1
  [ -n "$mp_sha" ] || return 1
  mp_look=0
  while [ "$mp_look" -lt "${QUEUE_PUSH_RUN_LOOKS:-4}" ]; do
    mp_n=$(gh api "repos/{owner}/{repo}/actions/workflows/${QUEUE_CI_WORKFLOW:-ci.yml}/runs?head_sha=$mp_sha&per_page=10" --jq '[.workflow_runs[] | select(.conclusion != "cancelled") | select((.display_title // "") | test("^dispatched \\(.*\\) for #[0-9]+$") | not)] | length' 2>/dev/null | tr -d '\r') || mp_n=""
    case "$mp_n" in ''|0|*[!0-9]*) ;; *) return 0 ;; esac
    mp_look=$((mp_look + 1))
    [ "$mp_look" -ge "${QUEUE_PUSH_RUN_LOOKS:-4}" ] || sleep "${QUEUE_PUSH_RUN_SECONDS:-5}"
  done
  return 1
}

# main_wait_state HEAD: "pending" while HEAD's check truly runs, read from
# the rollup or the run list itself (#3073); "green"/"red" with a result;
# "" with no HEAD; "none" on a second look with still nothing, never
# waited on forever (#2973, #3073); "unchecked" when its check could not be
# started from here and waits for the hourly one, which is not red (#7055). Only the check workflow's own runs count,
# never the drain's or the drive's look in flight on the commit (#3305); the
# run waited on is kept by number in $flaky_dir/mainwait-run.
main_wait_state() {
  [ -n "${1:-}" ] || { echo ""; return 0; }
  mw_r=$(pr_rollup "$1")
  case "$mw_r" in green|red) echo "$mw_r"; return 0 ;; esac; if command -v batch_proves >/dev/null 2>&1 && batch_proves "$1"; then echo green; return 0; fi # the batch's own run proved this code (#3695, queue/old-batch.sh)
  mw_rows=$(gh api "repos/{owner}/{repo}/actions/workflows/${QUEUE_CI_WORKFLOW:-ci.yml}/runs?head_sha=$1&per_page=10" --jq '.workflow_runs[] | [(.id | tostring), .status, (.conclusion // ""), (.run_number | tostring)] | @tsv' 2>/dev/null | tr -d '\r')
  mw_run=$(printf '%s\n' "$mw_rows" | awk -F'\t' '$2 != "" && $2 != "completed" { print ($4 != "" ? $4 : $1); exit }')
  if [ -n "$mw_run" ]; then [ -z "${flaky_dir:-}" ] || printf '%s\n' "$mw_run" > "$flaky_dir/mainwait-run" 2>/dev/null || true; echo pending; return 0; fi
  case $(printf '%s\n' "$mw_rows" | awk -F'\t' '$2 == "completed" && $3 != "cancelled" { print $3; exit }') in success) echo green; return 0 ;; failure|timed_out) echo red; return 0 ;; esac
  if [ "$mw_r" = pending ] && [ -z "$mw_rows" ]; then echo pending; return 0; fi
  mw_mark=""; [ -z "${flaky_dir:-}" ] || mw_mark="$flaky_dir/mainwait-$1"
  if [ -n "$mw_mark" ]; then
    if [ -f "$mw_mark" ]; then if [ -s "$mw_mark" ]; then echo unchecked; else echo none; fi; return 0; fi
    mkdir -p "$flaky_dir" 2>/dev/null || true; : > "$mw_mark" 2>/dev/null || true
  fi
  # Said on standard error: standard output is the one word the caller reads.
  ci_dispatch "$base" >&2
  if [ "${ci_unstarted:-}" = yes ]; then [ -z "$mw_mark" ] || echo unstarted > "$mw_mark" 2>/dev/null || true; echo unchecked; return 0; fi
  say "Started main's own check on $1: it had none running yet." >&2; echo pending
}

# A change that lands one at a time lands on its pull request checks, which do
# not run the tests; the batch's one full run is the tests' gate and a serial
# landing has none. Main's own full run is the net: started at once after the
# last serial landing (not waiting for the hourly gate and its quiet time), so
# a red main opens the red-main issue within one run instead of an hour and a
# half later. serial_landed_note marks a landing; main_gate_now starts the run
# once, and only when a landing was marked. With the workflow's own token, or
# when serial_one's own ci_dispatch already started one for this landing
# (marked in ci_dispatch itself, read and spent here), nothing more is
# started: two full checks for the same commit, a minute apart, once held
# every green change behind a stale red-main issue for over an hour (#3117).
serial_landed_note() { : > "$flaky_dir/serial-landed" 2>/dev/null || true; }
main_gate_now() {
  [ -f "$flaky_dir/serial-landed" ] || return 0
  rm -f "$flaky_dir/serial-landed" 2>/dev/null || true
  [ "${QUEUE_OWN_TOKEN:-}" = yes ] && [ -z "${QUEUE_MERGE_TOKEN:-}" ] && return 0
  if [ -f "$flaky_dir/main-dispatched" ]; then
    rm -f "$flaky_dir/main-dispatched" 2>/dev/null || true
    say "Main's own check for this landing was already started directly; nothing more started."
    return 0
  fi
  if main_run_of_push; then say "The push to $base started main's own check; nothing more started."; return 0; fi
  if gh_write api -X POST "repos/{owner}/{repo}/actions/workflows/ci.yml/dispatches" -f ref="$base" >/dev/null 2>&1; then
    say "Started main's full run now: a change landed on its pull request checks alone, and a red main should be seen within one run."
  else
    say "Could not start main's full run after a change landed on its checks alone; it is waiting for the hourly gate, and main is not red."
  fi
}
