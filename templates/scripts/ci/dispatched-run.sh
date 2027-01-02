#!/bin/sh
# One change's checks, started by dispatch (spec 009, "How GitHub runs only
# what we send"): merges the pull request's head into its base as the base is
# now, runs the named parts on that merge, and reports "CI passed" as a
# commit status on the head commit. A dispatched run's job checks neither
# count toward a required check nor show on the pull request, so this status
# is what is read.
#
# Usage:
#   sh "$RUNNER_TEMP/line-ci/dispatched-run.sh" PR "PART [PART ...]" [RUN_URL]
#     Run from a copy of the dispatched ref's own scripts/ci (ci.yml's
#     dispatched job copies it before anything of the pull request is on
#     disk), in a checkout of that ref. What the change needs is worked out
#     by that trusted copy and the ref's own ci.yml, read before the merge;
#     the parts themselves run the merge's own scripts and jobs, as a pull
#     request's own run does.
#     A part is "checks" (the quick rules of ci.yml's checks job, by
#     scripts/ci/checks-local.sh, with the pull request's own title and body),
#     a test part's name (scripts/ci/test-parts.sh run NAME), or a job of the
#     pull request's own run, such as "app" (the app's tests and its build)
#     or "screens", run here step by step as ci.yml writes it
#     (scripts/ci/job-run.mjs). The single word "needed" names exactly the
#     parts the change's own run on a push would carry: "checks", each test
#     part, and each other job whose "if" holds for it, by the trusted
#     classify job run on the merge (the runner line sends that). A full run
#     (a batch, a rush test head, "ci:full") is those same parts.
#     HEAD, when set, is the commit the run is for: when the pull request's
#     head is another commit now, the run ends at once with no status (its
#     newer commit is checked on its own).
#     SECRETS_JSON and VARS_JSON, when set, are the repository's secrets and
#     variables: a job part's step sees a secret only where ci.yml names it,
#     and no other part sees them.
#   sh "$RUNNER_TEMP/line-ci/dispatched-run.sh" --part NAME PR "" [RUN_URL]
#     One part alone, as the runner line places a change's parts side by
#     side: its result goes on the head as "CI part: NAME", never "CI
#     passed"; the quick checks' run first says there every other part the
#     change needs; "signoff" reads each part's result and reports "CI
#     passed" (scripts/ci/dispatched-part.sh). The same checks before it.
#     BASE, when set, is the commit of the base branch the line named for
#     every part of one sending: the change joins that commit, not the base
#     as it is now, its words carry it, and the sign-off counts a part's pass
#     only when it was proved against the same one. A run that finds its part
#     already passed on that head and base ends at once, writing nothing.
#   sh "$RUNNER_TEMP/line-ci/dispatched-run.sh" --ended [--part NAME] PR [RUN_URL]
#     After the job, whatever happened: when a pending status was posted and
#     no verdict followed (the run was cancelled, timed out or broke), posts
#     an error, so a status is never left pending.
#
# Never a false green. Success is posted only when:
#   - the pull request comes from this repository (a fork's code never runs
#     here with this job's tokens);
#   - its head is the commit read now, and it merges cleanly into its base as
#     the base is now (a conflict posts a failure);
#   - the parts named include every part the change's own run would carry;
#     otherwise a failure, and nothing runs;
#   - every named part ran and passed, and the status reached GitHub: a part
#     it does not know, or a job with a step this run cannot take, fails;
#   - the quick checks ran every rule: one that can run only in the change's
#     own run ("Not run here") fails the status, so a change is never green
#     on a part of its rules.
# A "checks" part that ran out of time is posted as an error: not a failure,
# since a slow machine is not a broken change, and not a pass.
# Exit: 0 when success was posted; 1 when anything else was posted or nothing
# could be; 2 when the arguments name no pull request or no part.
# Needs: gh with a token that may write commit statuses, GH_REPO or a clone,
# and node. DISPATCHED_STATE is the folder for its own files (default:
# RUNNER_TEMP).
here=$(cd "$(dirname "$0")" && pwd)
# Read once, and kept from every part but a job's own steps that name them.
job_secrets=${SECRETS_JSON:-}; job_vars=${VARS_JSON:-}
unset SECRETS_JSON VARS_JSON
# What the sending names (ci.yml hands it to this step), read once and kept
# from every part: a part is given what its job has in the change's own run.
want_head=${HEAD:-}; base=${BASE:-}
measure=${MEASURE:-}; unset PR PARTS PART HEAD BASE RUN_URL MEASURE
ended=0; one=""
while :; do
  case "${1:-}" in
    --ended) ended=1; shift ;;
    --part) one=${2:-}; if [ "$#" -ge 2 ]; then shift 2; else shift; fi
      case "$one" in ''|*[!A-Za-z0-9._-]*) echo "dispatched-run: a part's name is letters, digits, dots, dashes or underscores." >&2; exit 2 ;; esac ;;
    *) break ;;
  esac
done
pr=${1:-}
parts=${2:-}
run_url=${3:-}
if [ "$ended" = 1 ]; then run_url=${2:-}; parts=""; fi
[ -z "$one" ] || [ "$ended" = 1 ] || parts=$one
case "$pr" in ''|*[!0-9]*) echo "dispatched-run: a pull request number is needed." >&2; exit 2 ;; esac
case "$base" in *[!0-9a-f]*) echo "dispatched-run: the base named is a commit's full id." >&2; exit 2 ;; esac
# Each word links to the run, and names the base it was proved against.
[ -z "$base" ] || [ -z "$run_url" ] || run_url="$run_url#on-$base"
state=${DISPATCHED_STATE:-${RUNNER_TEMP:-${TMPDIR:-/tmp}}}/dispatched-$pr${one:+-$one}
mkdir -p "$state" || exit 1
# Where the word goes: "CI passed", or a part's own name when the run is one part's.
context="CI passed"; inall=""
case "$one" in ''|signoff) ;; *) context="CI part: $one" ;; esac
# Said where the run's page shows it, beside the log.
say() {
  echo "dispatched-run: $1" >&2
  [ -z "${GITHUB_STEP_SUMMARY:-}" ] || printf '%s\n' "$1" >> "$GITHUB_STEP_SUMMARY" || true
}

# post STATE DESCRIPTION: returns gh's own code, so a status that never
# reached GitHub never ends the job green.
post() {
  [ -z "$measure" ] || return 0  # a run that only measures says nothing on the commit (#7198)
  desc=$(printf '%s' "$2" | cut -c1-140)
  if [ -n "$run_url" ]; then
    gh api "repos/{owner}/{repo}/statuses/$sha" -f state="$1" -f context="$context" -f description="$desc" -f target_url="$run_url" >/dev/null
  else
    gh api "repos/{owner}/{repo}/statuses/$sha" -f state="$1" -f context="$context" -f description="$desc" >/dev/null
  fi
}

# own_run_proved: true for a batch whose own run on this very commit ran its classify and checks jobs and passed them, and whose own
# gate, the check run named "CI passed" (the job that reads every part), is a success: nothing weaker proves it, since tests, app and
# screens may still be running or failed behind two early jobs. That one full run is the batch's result, so whatever the line would say over it (an error, or a status an earlier writer left
# waiting) is replaced by that truth, never left standing (#5948).
own_run_proved() {
  case "$head_ref" in batch-*) ;; *) return 1 ;; esac
  gh api "repos/{owner}/{repo}/commits/$sha/check-runs?per_page=100" --jq '.check_runs[] | "\(.name)\t\(.conclusion // "")"' 2>/dev/null | tr -d '\r' | awk -F'\t' '$2 == "success" && $1 == "classify" { c = 1 } $2 == "success" && $1 == "checks" { k = 1 } $2 == "success" && $1 == "CI passed" { g = 1 } END { exit !(c && k && g) }'
}

# verdict STATE DESCRIPTION CODE: the last word on the head (with the count
# of parts, in the quick checks' run of one part). Exits CODE, or 1 when the
# status could not be posted.
verdict() {
  if [ "$1" = error ] && own_run_proved; then set -- success "Proven by this batch's own full run." 0; fi
  if post "$1" "$2$inall"; then : > "$state/decided"; else say "Could not post \"$context\" on $sha."; exit 1; fi
  say "$2"
  exit "$3"
}

if [ "$ended" = 1 ]; then
  [ -f "$state/sha" ] || exit 0
  [ ! -f "$state/decided" ] || exit 0
  sha=$(cat "$state/sha")
  verdict error "The run ended before it reached a verdict; run it again." 1
fi
# A run starts with no marks of an earlier one, so an earlier verdict can
# never keep this run's end from saying it stopped.
rm -f "$state/decided" "$state/sha"
# The workflow as the dispatched ref has it, read before anything of the
# change is on disk: it decides which jobs the change's own run would hold.
cp .github/workflows/ci.yml "$state/ci.yml" 2>/dev/null || : > "$state/ci.yml"

info=$(gh api "repos/{owner}/{repo}/pulls/$pr" --jq '[.head.sha, (.head.repo.full_name // ""), .base.repo.full_name, .base.ref, .head.ref, ([.labels[].name] | join(",")), .title, (.body // "")] | join("\n")') || {
  say "Could not read pull request $pr, so no \"CI passed\" was posted on it; run it again."; exit 1; }
field() { printf '%s\n' "$info" | sed -n "${1}p" | tr -d '\r'; }
sha=$(field 1); head_repo=$(field 2); base_repo=$(field 3); base_ref=$(field 4); head_ref=$(field 5); labels=$(field 6)
[ -n "$sha" ] || { say "Pull request $pr has no head commit, so no \"CI passed\" was posted on it."; exit 1; }
if [ -n "$want_head" ] && [ "$want_head" != "$sha" ]; then
  say "This commit is no longer the change's newest; its newer commit is checked on its own."; exit 0
fi
[ "$head_repo" = "$base_repo" ] || verdict failure "This change comes from another copy of the project, so only its own push checks it." 1
# A second run of a part or the sign-off, starting after it passed, ends here (scripts/ci/dispatched-part.sh, #6709).
if [ -n "$one" ] && . "$here/dispatched-part.sh" && part_passed_already; then part_say_again; exit 0; fi
# Its one full run is the result: the status is made true (success), not left as an earlier writer's waiting or error word.
if own_run_proved; then verdict success "Proven by this batch's own full run." 0; fi

# A parts list of only spaces or tabs names nothing.
set -f
set -- $parts
set +f
[ "$#" -gt 0 ] || verdict failure "No parts were named, so nothing was checked." 2
named=" $* "
asked_needed=0
running="Running: $*"
if [ "$#" -eq 1 ] && [ "$1" = needed ]; then asked_needed=1; running="Running the checks this change needs"; fi
case "$one" in '') ;; signoff) running="Reading the result of each part" ;; *) running="Running this part" ;; esac

post pending "$running" || { say "Could not post \"$context\" on $sha; nothing was run."; exit 1; }
printf '%s\n' "$sha" > "$state/sha"

# The merge, made here from the head read above and the base as it is now.
git fetch -q origin "+refs/pull/$pr/head:refs/line/head" "+refs/heads/$base_ref:refs/line/base" ||
  verdict error "Could not fetch the change and its base; run it again." 1
[ "$(git rev-parse refs/line/head)" = "$sha" ] ||
  verdict failure "A newer commit arrived while this ran; it gets its own run." 1
# A base the sending named is joined instead, so every part of it is proved
# against the same one; it must be a commit the base branch holds.
onto=refs/line/base
if [ -n "$base" ]; then
  git merge-base --is-ancestor "$base" refs/line/base 2>/dev/null || verdict error "Could not find the version of $base_ref this change is checked against; run it again." 1
  onto=$base
fi
git checkout -q --detach "$onto" || verdict error "Could not check out the base; run it again." 1
if ! git -c user.name="CI line" -c user.email="ci-line@users.noreply.github.com" merge -q --no-ff --no-edit refs/line/head >/dev/null 2>&1; then
  git merge --abort >/dev/null 2>&1 || true
  verdict failure "This change conflicts with $base_ref; bring it up to date first." 1
fi

# What the change needs, as the pull request's own run decides it: the
# trusted workflow's classify job, run on the merge with the trusted copy's
# scripts (in a folder of their own, reading this clone's history), then each
# job of the trusted workflow whose "if" holds for what classify said
# (scripts/ci/job-run.mjs). Each answer is taken whole, without a pipe whose
# last command would hide its code, and an empty one is refused: no classes
# would mean no test parts, and a pass on the quick checks alone.
unknown="Could not work out what this change needs; run it again."
command -v node >/dev/null 2>&1 || verdict error "$unknown" 1
git_dir=$(git rev-parse --absolute-git-dir) && merge_sha=$(git rev-parse HEAD) || verdict error "$unknown" 1
case "$here" in
  */scripts/ci) trusted=${here%/scripts/ci} ;;
  *) trusted="$state/trusted-$$"; mkdir -p "$trusted/scripts" && cp -R "$here" "$trusted/scripts/ci" || verdict error "$unknown" 1 ;;
esac
export JOB_PR="$pr" JOB_SHA="$merge_sha" JOB_HEAD_REF="$head_ref" JOB_BASE_REF="$base_ref" JOB_LABELS="$labels" JOB_PR_BODY="$(printf '%s\n' "$info" | sed 1,7d)" # the text, where the queue's mark is read (#4327)
(cd "$trusted" && GIT_DIR="$git_dir" JOB_OUTPUTS="$state/classify.out" JOB_VARS="$job_vars" node "$here/job-run.mjs" run "$state/ci.yml" classify) >&2 ||
  verdict error "$unknown" 1
said() { sed -n "s/^$1=//p" "$state/classify.out" | head -n 1 | tr -d '\r'; }
classes=$(said classes | sed 's/^ *//; s/ *$//'); full=$(said full); matrix=$(said parts | tr -d ' ')
# A change that adds nothing to its base (what it carried is already there, as a second release of the same version is) has no
# classes and needs nothing run: that is a pass said plainly, never "could not work out" (#5948). Only an unreadable diff is refused.
if [ -z "$classes" ] && git diff --quiet "$onto" HEAD 2>/dev/null; then verdict success "Nothing to run: this change adds nothing to $base_ref." 0; fi
[ -n "$classes" ] || verdict error "$unknown" 1
case "$full" in yes|no) ;; *) verdict error "$unknown" 1 ;; esac
case "$matrix" in '['*']') ;; *) verdict error "$unknown" 1 ;; esac
export JOB_CLASSES="$classes" JOB_FULL="$full" JOB_PARTS="$matrix"
plan=$(JOB_VARS="$job_vars" node "$here/job-run.mjs" parts "$state/ci.yml") || verdict error "$unknown" 1
needed="checks"; jobs_needed=""; known_jobs=" "
for line in $(printf '%s\n' "$plan" | tr -d '\r' | tr ' ' ':'); do
  case "$line" in
    needed:tests) needed="$needed $(printf '%s' "$matrix" | tr -d '[]"' | tr ',' ' ')" ;;
    needed:checks) ;;
    needed:*) jobs_needed="$jobs_needed ${line#needed:}" ;;
    known:*) known_jobs="$known_jobs${line#known:} " ;;
  esac
done
needed=$(printf '%s' "$needed$jobs_needed" | tr -s ' ')
say "This change's own run would carry: $needed (its classes: $classes)."
if [ "$asked_needed" = 1 ]; then set -f; set -- $needed; set +f; named=" $needed "; fi
missing=""
for need in $needed; do
  case "$named" in *" $need "*) ;; *) missing="$missing $need" ;; esac
done
# A run of one part: the sign-off ends here with its word, and the quick
# checks first say every other part on the commit (scripts/ci/dispatched-part.sh).
if [ -n "$one" ]; then
  . "$here/dispatched-part.sh" || verdict error "$unknown" 1
  part_plan
  missing=""
fi
[ -z "$missing" ] || verdict failure "Nothing was checked: this run left out some of what the change needs:$missing." 1

# The pull request's words for the checks that read them (title, then body),
# and the generated template lists as the queue makes them when a change
# lands, as ci.yml's tests job makes them first.
printf '%s\n' "$info" | sed 1,6d > "$state/body.md"
checks_seconds=${CHECKS_LOCAL_SECONDS:-900}
# own_run COMMAND...: a part as its job runs it in the change's own run,
# without this script's settings for the change or the sign-in it posts with.
own_run() {
  env -u GH_TOKEN -u GH_REPO -u JOB_PR -u JOB_SHA -u JOB_HEAD_REF -u JOB_BASE_REF -u JOB_LABELS -u JOB_PR_BODY -u JOB_CLASSES -u JOB_FULL -u JOB_PARTS "$@"
}
if [ -f scripts/ci/gen-shipped-manifest.mjs ]; then
  node scripts/ci/gen-shipped-manifest.mjs --current >/dev/null || verdict error "Could not make the generated template lists; run it again." 1
fi

# A change's own run of the tests of what it touched (the classify job said so, #4989): its parts run on the files it changed.
own_flag=""; own_files=""
if [ "$(said touched_own)" = yes ] && git diff --name-only HEAD^1 HEAD > "$state/own-files.txt" 2>/dev/null; then own_flag=yes; own_files="$state/own-files.txt"; fi
carried=""; idle=""
failed=""
cannot=""
unfinished=""
notrun=""
for part in "$@"; do
  code=0
  case "$part" in
    checks)
      own_run CHECKS_LOCAL_BODY="$state/body.md" CHECKS_LOCAL_OFFLINE=1 CHECKS_LOCAL_SECONDS="$checks_seconds" sh scripts/ci/checks-local.sh "HEAD^1" HEAD > "$state/checks.out" 2>&1 || code=$?
      cat "$state/checks.out" >&2
      # A rule the quick checks left to the change's own run is a rule not
      # checked here, so the part is never carried on the rest alone.
      notrun=$(awk '/^Not run here:/ { on = 1; next } on && /^  - / { sub(/^  - /, ""); sub(/ \([^()]*\)$/, ""); printf "%s%s", sep, $0; sep = ", "; next } { on = 0 }' "$state/checks.out")
      [ -z "$notrun" ] || [ "$code" -eq 1 ] || continue ;;
    *[!A-Za-z0-9._-]*) code=2 ;;
    *)
      # A job of the pull request's own run, as the merge's ci.yml writes it;
      # one with a step this run cannot take (2) is not carried, and is named
      # apart from a failure: it was never run.
      case "$known_jobs" in
        *" $part "*) JOB_SECRETS="$job_secrets" JOB_VARS="$job_vars" node "$here/job-run.mjs" run .github/workflows/ci.yml "$part" || code=$?
          [ "$code" -ne 2 ] || { cannot="$cannot $part"; continue; } ;;
        *) rm -f "$state/idle-$part"; own_run env TOUCHED_OWN="$own_flag" TEST_TOUCHED_FILES="$own_files" PART_IDLE_FILE="$state/idle-$part" sh scripts/ci/test-parts.sh run "$part" || code=$?
          if [ "$code" -eq 0 ] && [ -f "$state/idle-$part" ]; then idle="$idle $part"; continue; fi ;;
      esac ;;
  esac
  if [ "$code" -eq 0 ]; then carried="$carried $part"
  elif [ "$part" = checks ] && [ "$code" -eq 3 ]; then unfinished="$unfinished $part"
  else failed="$failed $part"; fi
done

[ -z "$failed$cannot" ] || verdict failure "${failed:+Failed:$failed. }${cannot:+Could not be run in a run like this:$cannot. }Passed:${carried:- none}." 1
[ -z "$notrun" ] || verdict failure "Some checks can run only in the change's own run, so this one is not checked: $notrun." 1
[ -z "$unfinished" ] || verdict error "Did not finish in time (not a failure):$unfinished. Passed:${carried:- none}." 1
[ -z "$idle" ] || verdict success "${carried:+Passed:$carried. }Nothing to run for this change:$idle." 0
verdict success "Passed:$carried" 0
