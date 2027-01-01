#!/bin/sh
# Check results for a head commit without the Checks permission, which a
# fine-grained personal access token cannot have (GitHub does not offer it).
# The drive reads checks from check runs when it may; when GitHub refuses
# those it reads the Actions API (the workflow runs of the commit) and the
# commit statuses, which a token with Actions and Commit statuses read can
# see. Sourced by board-now.sh and by the drive's plan.

# token_refusal TEXT: "yes" when GitHub's message says the token may not read
# the thing asked for (a field or an endpoint), as opposed to a rate limit or
# a signed-out gh.
token_refusal() {
  case "$1" in
    *"Resource not accessible by personal access token"*|*"Resource not accessible by integration"*|*"Resource not accessible by"*) echo yes ;;
    *) echo no ;;
  esac
}

# status_lines STATE...: commit statuses, one "pending", "success", "failure"
# or "error" a line, as the "STATUS<TAB>CONCLUSION" lines check runs give:
# pending is still running, success is done and passed, the rest failed.
status_lines() {
  printf '%s\n' "$1" | tr -d '\r' | while IFS= read -r sl_s; do
    case "$sl_s" in
      pending) printf 'in_progress\t\n' ;;
      success) printf 'completed\tsuccess\n' ;;
      failure|error) printf 'completed\tfailure\n' ;;
    esac
  done
}

# rollup_of LINES: the rollup word for one commit from "STATUS<TAB>CONCLUSION[<TAB>NAME<TAB>RUN]"
# lines, read as the service reads a run (packages/core/src/run-reading.ts): FAILURE when a job
# failed (even if others still run, as GitHub's rollup does) or when a cancelled job has a step of
# its own that failed (cancelled_step_failed); PENDING while any has not completed, and for a run
# whose jobs were only stopped (cancelled, nothing failed: never red, #3970); SUCCESS when all are
# done and none failed; NONE with no lines.
rollup_of() {
  ru_word=$(printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' '
    NF == 0 || $1 == "" { next }
    { n++ }
    $1 != "completed" { open = 1 }
    $1 == "completed" && $2 == "cancelled" { stopped = 1; next }
    $2 == "failure" || $2 == "timed_out" || $2 == "startup_failure" || $2 == "action_required" { bad = 1 }
    END { print (n == 0) ? "NONE" : bad ? "FAILURE" : stopped ? "STOPPED" : open ? "PENDING" : "SUCCESS" }')
  # Only a commit whose checks ended with a cancelled job and no failed one pays for the extra read.
  if [ "$ru_word" = STOPPED ]; then
    if [ "$(cancelled_step_failed "$1")" = yes ]; then ru_word=FAILURE; else ru_word=PENDING; fi
  fi
  echo "$ru_word"
}

# cancelled_step_failed LINES: "yes" when a cancelled job in LINES has a step of its own whose
# conclusion is failure, read from its run's job list (one REST call a run: the check-runs list has
# no steps); "no" otherwise, and when the list cannot be read (never red on a guess).
cancelled_step_failed() {
  for cs_r in $(printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' '$1 == "completed" && $2 == "cancelled" && $4 ~ /^[0-9]+$/ && !s[$4]++ { print $4 }'); do
    cs_out=$(gh api "repos/{owner}/{repo}/actions/runs/$cs_r/jobs?per_page=100" --jq '.jobs[] | select(.conclusion == "cancelled") | select([.steps[]? | select(.conclusion == "failure")] | length > 0) | "\(.run_id)\t\(.name)"' 2>/dev/null) || continue
    if [ -n "$cs_out" ]; then echo yes; return 0; fi
  done
  echo no
}

# line_checks LINES SHA: LINES with the line's word in it, for a commit whose own run left its checks to SipNShip's line
# ("classify" or "checks" skipped). There the "CI passed" job only hands over, and the verdict is the commit status of
# the same name (#5178): the job's ended line is left out and the newest status said in its place, as a line named
# "the line": a failure is a failed check, a pending one still runs, and so does an error (the run ended with no verdict
# and the line starts it again, so it is never red). Unchanged for any other commit, with no status yet or with one that
# cannot be read. One more REST read, only for a commit handed over and only when STATE, the newest "CI passed"
# status a caller already read, is not given.
line_checks() {
  lc_tab=$(printf '\t'); lc_state=""
  case "$1" in
    *"completed${lc_tab}skipped${lc_tab}classify"*|*"completed${lc_tab}skipped${lc_tab}checks"*)
      lc_state=${3:-}; [ -n "$lc_state" ] || lc_state=$(gh api "repos/{owner}/{repo}/commits/$2/statuses?per_page=100" --jq '.[] | select(.context == "CI passed") | .state' 2>/dev/null | tr -d '\r' | head -n 1) ;;
  esac
  case "$lc_state" in
    success) lc_word="completed${lc_tab}success" ;;
    failure) lc_word="completed${lc_tab}failure" ;;
    pending|error) lc_word="in_progress${lc_tab}" ;;
    *) printf '%s\n' "$1"; return 0 ;;
  esac
  printf '%s\n' "$1" | awk -F'\t' '!($1 == "completed" && $3 == "CI passed")'
  printf '%s\tthe line\t\n' "$lc_word"  # not a name ending in "passed": a failed line is a real failure, not a summary (checks_awk)
}

# head_check_lines SHA: "STATUS<TAB>CONCLUSION<TAB>NAME<TAB>RUN" for the commit's
# checks (RUN the Actions run a check belongs to, when it is one; the drive reads
# the name to tell a summary job from a real failure). Check runs first, with
# the line's word put in for a commit whose checks were left to it (line_checks); when
# GitHub refuses them, the workflow runs for the commit and its commit statuses
# (two REST calls, no Checks permission).
head_check_lines() {
  hc_out=$(gh api "repos/{owner}/{repo}/commits/$1/check-runs?per_page=100" --jq '.check_runs[] | [.status, (.conclusion // ""), (.name // ""), ([(.details_url // "") | match("/runs/([0-9]+)").captures[0].string] | .[0] // "")] | @tsv' 2>/dev/null) && { line_checks "$(printf '%s\n' "$hc_out" | tr -d '\r')" "$1"; return 0; }
  gh api "repos/{owner}/{repo}/actions/runs?head_sha=$1&per_page=100" --jq '.workflow_runs[] | [.status, (.conclusion // ""), (.name // ""), (.id | tostring)] | @tsv' 2>/dev/null | tr -d '\r'
  status_lines "$(gh api "repos/{owner}/{repo}/commits/$1/status" --jq '.statuses[].state' 2>/dev/null | tr -d '\r')"
}

# pr_rollups FACTS: board-now's pull request lines with the head commit's sha
# in the fourth field, the rollup put in its place.
pr_rollups() {
  pr_tab=$(printf '\t')
  printf '%s\n' "$1" | while IFS= read -r pr_l; do
    case "$pr_l" in
      pr"$pr_tab"*)
        pr_sha=$(printf '%s' "$pr_l" | cut -f4)
        printf '%s\n' "$pr_l" | awk -F'\t' -v OFS='\t' -v r="$(rollup_of "$(head_check_lines "$pr_sha")")" '{ $4 = r; print }' ;;
      *) printf '%s\n' "$pr_l" ;;
    esac
  done
}
