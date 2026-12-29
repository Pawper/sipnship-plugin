#!/bin/sh
# The pull request's live title and body, for a step of the checks job that
# reads a line from it (Spec:, Mock:, Design:, Deletes:). Live, so a re-run
# sees an edited body; the event's copy is the body as it was when the run
# started.
#   SPEC_TEXT=$(sh scripts/ci/pr-text.sh PR_NUMBER "the mock check") || exit 1
#   PR_BODY=$(sh scripts/ci/pr-text.sh --body PR_NUMBER "the delete check") || exit 1
# Six tries, each wait twice the last (about two and a half minutes in all):
# three tries fifteen seconds apart once cost a batch of eighteen green
# changes its only full run, for a minute in which GitHub did not answer
# (#3634). When none answers, the body the run was started with is used
# instead (the event's own copy, for this same pull request), and the step
# says so: a body a few minutes old judges the change better than no body.
# Only when there is no such copy does it print nothing, say so in the
# check's place (to stderr and to the check log the "Say what failed" step
# reads) and exit 1, so the step fails on the read, never on a line the body
# may well have had: reading the title alone once hid a valid
# "Mock: unchanged, ..." line and failed on the mock.
# Needs GH_TOKEN and GITHUB_REPOSITORY, as a step of the checks job has.
jq_text='.title + "\n" + (.body // "")'
mode=text
if [ "${1:-}" = --body ]; then jq_text='.body // ""'; mode=body; shift; fi
pr=${1:?usage: pr-text.sh [--body] PR_NUMBER CHECK_NAME}; check=${2:-this check}
# Already read once in this job by the quick checks run side by side
# (checks-local.sh --ci), so every step judges the same body.
if [ -n "${CHECKS_DONE:-}" ] && [ -f "$CHECKS_DONE/pr-$mode.txt" ]; then cat "$CHECKS_DONE/pr-$mode.txt"; exit 0; fi
tries=${PR_TEXT_TRIES:-6}; wait_s=${PR_TEXT_WAIT:-5}
repo=${GITHUB_REPOSITORY:-'{owner}/{repo}'}
errf=$(mktemp "${TMPDIR:-/tmp}/sipnship.XXXXXX" 2>/dev/null) || errf=/dev/null
trap '[ "$errf" = /dev/null ] || rm -f "$errf"' EXIT
i=1
while [ "$i" -le "$tries" ]; do
  if text=$(gh api "repos/$repo/pulls/$pr" --jq "$jq_text" 2>"$errf"); then
    printf '%s\n' "$text"
    exit 0
  fi
  [ "$i" -lt "$tries" ] && sleep "$wait_s"
  wait_s=$((wait_s * 2))
  i=$((i + 1))
done
why=$(head -n 1 "$errf" 2>/dev/null | tr -d '\r' | cut -c1-200)
# The event's own copy, when this run was started for this very pull request.
if [ -n "${GITHUB_EVENT_PATH:-}" ] && [ -f "$GITHUB_EVENT_PATH" ] && command -v node >/dev/null 2>&1; then
  if text=$(PR_TEXT_PR="$pr" PR_TEXT_MODE="$mode" node -e '
    const e = JSON.parse(require("fs").readFileSync(process.env.GITHUB_EVENT_PATH, "utf8"));
    const p = e.pull_request;
    if (!p || String(p.number) !== process.env.PR_TEXT_PR) process.exit(1);
    process.stdout.write((process.env.PR_TEXT_MODE === "body" ? "" : (p.title || "") + "\n") + (p.body || "") + "\n");
  ' 2>/dev/null); then
    printf '%s\n' "$text"
    echo "GitHub did not answer $tries tries for the pull request's body${why:+ ($why)}; $check read the body this run was started with." >&2
    exit 0
  fi
fi
msg="The pull request's body could not be read from GitHub ($tries tries), so $check did not run: a line in the body that allows this change would go unseen. Nothing in the change was judged; re-run this job once GitHub answers.${why:+ GitHub said: $why}"
log="${RUNNER_TEMP:-.scratch}/check.log"
mkdir -p "$(dirname "$log")" 2>/dev/null || true
printf '%s\n' "$msg" > "$log" 2>/dev/null || true
printf '%s\n' "$msg" >&2
exit 1
