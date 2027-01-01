#!/bin/sh
# Open the red-main issue, or add a red run of main to the open one, whatever
# job was red: a failed test, a checkout/setup step that failed before any
# test ran, a run red with no failed job, a run that did not finish. The
# comment says which kind it was (gate-lib.sh: red_kind). A run that only lost
# a machine, or one for a commit main has moved past, files nothing (red-lib.sh).
#   sh scripts/ci/report-red.sh result GATE FULL TESTS RUN_ID SHA
#       the run's own jobs' results: report it when it was red
#   sh scripts/ci/report-red.sh early
#       the newest scheduled gate ended red before its tests started (so no
#       job of its own could say so): report it once, and say when it is the
#       second in a row. The next hourly gate runs the check once more.
# Needs GH_TOKEN and GH_REPO; REST for reading, one issue, filed once (self-issue-lib.sh).
# Only a run on main's own commit speaks for main: a run started by hand on
# another branch never opens or comments on the red-main issue.
case "${GITHUB_REF:-refs/heads/main}" in
  refs/heads/main) ;;
  *) echo "Run on ${GITHUB_REF}, not main: nothing reported for main."; exit 0 ;;
esac
here=$(dirname "$0")
. "$here/gate-lib.sh"
. "$here/tests-job-lib.sh"
TESTS_JOB=$(gate_tests_job); export TESTS_JOB
# A project with this script and not yet the file-once helper still opens the issue.
if [ -f "$here/self-issue-lib.sh" ]; then . "$here/self-issue-lib.sh"; else self_issue_say() { gh issue create --title "$2" --label "ci-red,state:ready" --body "$3"; }; fi
# What main is doing is told even where the note helper is missing: the note then goes with the runner's own sign-in.
if [ -f "$here/ci-note.sh" ]; then . "$here/ci-note.sh"; else ci_note() { gh api "repos/$repo/issues/$1/comments" -f body="$2"; }; fi
[ ! -f "$here/main-cover-lib.sh" ] || . "$here/main-cover-lib.sh" # a project with the new script and not the new library carries on without the list
. "$here/checkout-lib.sh"
# A project with the new script and not yet the new library reports every red run, as before.
[ ! -f "$here/red-lib.sh" ] || . "$here/red-lib.sh"
repo=${GH_REPO:-$(gh repo view --json nameWithOwner -q .nameWithOwner 2>/dev/null)}
server=${GITHUB_SERVER_URL:-https://github.com}

# red_tests RUN_ID: the names of the tests a run's failed jobs reported, one per line (the annotations a failing job writes), so the red-main issue names the test.
red_tests() {
  for rt_job in $(gh api "repos/$repo/actions/runs/$1/jobs" --paginate --jq '.jobs[] | select(.conclusion == "failure") | .id' 2>/dev/null | tr -d '\r'); do
    gh api "repos/$repo/check-runs/$rt_job/annotations" --jq '.[].message' 2>/dev/null | tr -d '\r' | sed -n 's/^FAIL  //p'
  done | sort -u | head -n 5
}

# checkout_lines RUN_ID: "job<TAB>conclusion<TAB>first-failed-step-name" for
# each job of the run named "gate", "full" or a "tests (...)" matrix part:
# the jobs red_kind reads. checkout_failed_kind reads this to say whether
# every one of them that failed, failed at its checkout step before any
# step of its own ran (#3121: a DNS lookup failure during actions/checkout's
# fetch read as "a test failed" when no test ever ran).
checkout_lines() {
  gh api "repos/$repo/actions/runs/$1/jobs" --paginate --jq \
    '.jobs[] | select(.name == "gate" or .name == "full" or (.name | startswith(env.TESTS_JOB))) | [.name, (.conclusion // ""), ([.steps[]? | select(.conclusion == "failure") | .name][0] // "")] | @tsv' \
    2>/dev/null | tr -d '\r'
}

# already_passed SHA: "yes" when SHA already has a separate, completed run
# of the ci workflow that passed with its tests run. Two full checks for one
# commit, started a minute apart, once finished in either order: when the twin
# that passed finishes first, a later red run for the same commit must not open
# or add to the red-main issue as if main just went red (#3117). A run that stood
# aside for a newer one finishes as a success with no test run, and proves
# nothing, so each success's jobs are read, at most ten.
already_passed() {
  [ -n "$1" ] || { echo no; return 0; }
  for ap_id in $(gh api "repos/$repo/actions/workflows/ci.yml/runs?head_sha=$1&per_page=10" --jq '.workflow_runs[] | select(.conclusion == "success") | .id' 2>/dev/null | tr -d '\r'); do
    ap_ran=$(gh api "repos/$repo/actions/runs/$ap_id/jobs?per_page=100" --jq '[.jobs[] | select(.name | startswith(env.TESTS_JOB)) | select(.conclusion == "success")] | length' 2>/dev/null | tr -d '\r')
    if [ "${ap_ran:-0}" -gt 0 ]; then echo yes; return 0; fi
  done
  echo no
}

# say KIND RUN_ID SHA SECOND: open the issue or comment, once for a run.
say() {
  if [ "$(already_passed "$3")" = yes ]; then
    echo "Run $2 was red, but the same commit $3 already has a passing full check; not reported as a new red main."
    return
  fi
  url="$server/$repo/actions/runs/$2"
  tests=
  [ "$1" != test ] || tests=$(red_tests "$2")
  note=$(red_note "$1" "$3" "$url" "$4" "$tests")
  # Runs for older landings stood aside for this one, so every landing since the last green full run is named (#4002).
  lands=; ! command -v red_landings_note >/dev/null || lands=$(red_landings_note "$(sh "$here/gate.sh" landings "$3" 2>/dev/null)")
  [ -z "$lands" ] || note=$(printf '%s\n%s' "$note" "$lands")
  open=$(gh api "repos/$repo/issues?labels=ci-red&state=open&per_page=1" --jq '.[0].number // ""' 2>/dev/null | tr -d '\r')
  # A run that did not finish failed nothing: it is added to an open note, and never opens one.
  if [ -z "$open" ] && [ "$1" = unfinished ]; then echo "Run $2 did not finish: nothing failed, so main is not called red."; return; fi
  if [ -z "$open" ]; then
    self_issue_say main-red "main is red" "$note" ci-red state:ready >/dev/null
    run_again "$1" "$3" "$(gh api "repos/$repo/issues?labels=ci-red&state=open&per_page=1" --jq '.[0].number // ""' 2>/dev/null | tr -d '\r')"
    return
  fi
  if gh api "repos/$repo/issues/$open/comments?per_page=100" --jq '.[].body' 2>/dev/null | grep -qF "$url"; then
    echo "Run $2 is already on the red-main issue #$open."; return
  fi
  ci_note "$open" "$note" >/dev/null
  echo "Added run $2 to the open red-main issue #$open."
  run_again "$1" "$3" "$open"
}

# run_again KIND SHA ISSUE: a run red with no failed job is started again,
# once per commit (gate-lib.sh: rerun_due). Its own run is still going, so it
# cannot be re-run: a new run of the workflow is started (a dispatch on main may
# stand aside for a newer landing's run that proves the commit too, gate.sh). Needs actions: write; a refusal is said and
# the next hourly gate runs the check anyway. Only the "result" report calls
# it for a run of the workflow; "early" is itself the check run once more.
run_again() {
  [ -n "$3" ] && [ -z "${RED_NO_AGAIN:-}" ] || return 0
  ra_said=$(gh api "repos/$repo/issues/$3/comments?per_page=100" --jq '.[].body' 2>/dev/null)
  [ "$(rerun_due "$1" "$2" "$ra_said")" = yes ] || return 0
  if gh api -X POST "repos/$repo/actions/workflows/ci.yml/dispatches" -f ref="${RED_REF:-main}" >/dev/null 2>&1; then
    ci_note "$3" "$(rerun_note "$2")" >/dev/null 2>&1 || true
    echo "Started the check again for $2."
  else
    echo "The check could not be started again for $2; the next hourly gate runs it."
  fi
}

case "$1" in
  result)
    pre_kind=$(red_kind "$2" "$3" "$4")
    [ -n "$pre_kind" ] || { echo "Run $5 was not red."; exit 0; }
    case " $2 $3 $4 " in
      *" failure "*) ;;
      *) if command -v replaced_run >/dev/null && [ "$(replaced_run "$5" "$6")" = yes ]; then echo "Run $5 was replaced by a newer run on the same commit, so it says nothing about main; not reported."; exit 0; fi ;;
    esac
    if command -v lost_say >/dev/null; then
      if lost_say "$5" "$6" || moved_past "$5" "$6"; then exit 0; fi
    fi
    checkout=no
    [ "$pre_kind" != test ] || checkout=$(checkout_failed_kind "$(checkout_lines "$5")")
    kind=$(red_kind "$2" "$3" "$4" "$checkout")
    say "$kind" "$5" "$6" no ;;
  early)
    count=$(sh "$here/gate.sh" early-red-count)
    [ "${count:-0}" -ge 1 ] || { echo "No gate ended red before its tests."; exit 0; }
    run=$(sh "$here/gate.sh" early-red-run)
    [ -n "$run" ] || exit 0
    RED_NO_AGAIN=1; second=no; [ "$count" -ge 2 ] && second=yes
    say nostart "$run" "$(gh api "repos/$repo/actions/runs/$run" --jq .head_sha 2>/dev/null | tr -d '\r')" "$second" ;;
  *) echo "usage: report-red.sh result GATE FULL TESTS RUN_ID SHA | early" >&2; exit 2 ;;
esac
