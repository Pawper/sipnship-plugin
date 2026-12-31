#!/bin/sh
# Whether a red run of main still says something about main (report-red.sh):
# one that failed only because a machine was lost judged nothing, and one for
# a commit main has moved past speaks for main only when the newer commit is
# red too. Functions only; report-red.sh sets $repo and has already_passed.
# REST for reading. Anything that cannot be read reports the run, as before.

# lost_job LINES: "yes" when a failed job's error annotations (first line of
# each) say its machine was lost and name nothing else that went wrong.
lost_job() {
  printf '%s\n' "$1" | tr -d '\r' | awk '
    /lost communication with the server|runner has received a shutdown signal/ { lost = 1; next }
    /^$|^The operation was canceled|^Process completed with exit code/ { next }
    { other = 1 }
    END { print (lost && !other) ? "yes" : "no" }'
}

# lost_run RUN_ID: "yes" when the run has a failed job and every failed job of
# it lost its machine. Reading the annotations needs checks: read.
lost_run() {
  lr_ids=$(gh api "repos/$repo/actions/runs/$1/jobs?per_page=100" --paginate --jq '.jobs[] | select(.conclusion == "failure") | .id' 2>/dev/null | tr -d '\r')
  [ -n "$lr_ids" ] || { echo no; return 0; }
  for lr_id in $lr_ids; do
    lr_said=$(gh api "repos/$repo/check-runs/$lr_id/annotations" --jq '.[] | select(.annotation_level == "failure") | .message | split("\n")[0]' 2>/dev/null) || { echo no; return 0; }
    [ "$(lost_job "$lr_said")" = yes ] || { echo no; return 0; }
  done
  echo yes
}

# runs_of SHA WHICH: the ids of the ci workflow's runs on SHA that the jq test WHICH selects.
runs_of() {
  gh api "repos/$repo/actions/workflows/ci.yml/runs?head_sha=$1&per_page=20" --jq ".workflow_runs[] | select($2) | .id" 2>/dev/null | tr -d '\r'
}

# replaced_run RUN_ID SHA: "yes" when a newer run of the ci workflow on SHA took this one's place: not cancelled
# itself, and not a line's run for one change. A replaced run judged nothing (#7056).
replaced_run() {
  for rp_id in $(runs_of "$2" '.conclusion != "cancelled" and ((.display_title // "") | test("^dispatched \\(.*\\) for #[0-9]+$") | not)'); do
    [ "$rp_id" -le "$1" ] 2>/dev/null || { echo yes; return 0; }
  done
  echo no
}

# main_moved_to SHA: main's newest commit when it is no longer SHA; nothing
# when main is still there or cannot be read.
main_moved_to() {
  mm_head=$(gh api "repos/$repo/commits/${RED_REF:-main}" --jq .sha 2>/dev/null | tr -d '\r') || return 0
  case "$mm_head" in ""|"$1"|*[!0-9a-f]*) return 0 ;; esac
  echo "$mm_head"
}

# red_at SHA: "yes" when SHA has no passing full check and a run of it failed
# for more than a lost machine.
red_at() {
  [ "$(already_passed "$1")" != yes ] || { echo no; return 0; }
  for ra_id in $(runs_of "$1" '.conclusion == "failure"'); do
    [ "$(lost_run "$ra_id")" = yes ] || { echo yes; return 0; }
  done
  echo no
}

# start_check: a new run of the workflow on main. Needs actions: write.
start_check() {
  gh api -X POST "repos/$repo/actions/workflows/ci.yml/dispatches" -f ref="${RED_REF:-main}" >/dev/null 2>&1
}

# lost_say RUN_ID SHA: when the run failed only because a machine was lost,
# say so and check the commit again, once. 0 when it was such a run.
lost_say() {
  [ "$(lost_run "$1")" = yes ] || return 1
  ls_sha=$(printf '%s' "$2" | cut -c1-7)
  echo "::notice title=A machine was lost::Run $1 stopped because a machine lost contact. No test failed, so main is not called red."
  for ls_id in $(runs_of "$2" '.conclusion == "failure"'); do
    [ "$ls_id" != "$1" ] && [ "$(lost_run "$ls_id")" = yes ] || continue
    echo "A machine was lost for $ls_sha before; the check is not started again for it."; return 0
  done
  [ -z "${RED_NO_AGAIN:-}" ] || return 0
  if start_check; then echo "Started the check again for $ls_sha."; else echo "The check could not be started again for $ls_sha."; fi
  return 0
}

# moved_past RUN_ID SHA: 0 when main has moved past SHA and the newer commit is
# not red, so this run files nothing. A newer commit that nothing has passed
# and nothing is checking is given its own check, so a broken main is still seen.
moved_past() {
  mp_head=$(main_moved_to "$2")
  [ -n "$mp_head" ] || return 1
  [ "$(red_at "$mp_head")" != yes ] || return 1
  echo "Run $1 was red, but main has moved past $(printf '%s' "$2" | cut -c1-7) and the newer commit is not red: no notice."
  if [ -z "${RED_NO_AGAIN:-}" ] && [ "$(already_passed "$mp_head")" != yes ] && [ -z "$(runs_of "$mp_head" '.status != "completed"')" ]; then
    if start_check; then echo "Started the check for the newer commit."; else echo "The check could not be started for the newer commit."; fi
  fi
  return 0
}
