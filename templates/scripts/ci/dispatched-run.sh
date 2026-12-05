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
#     by that trusted copy; the parts themselves run the merge's own scripts,
#     as a pull request's own run does.
#     A part is "checks" (the quick rules of ci.yml's checks job, by
#     scripts/ci/checks-local.sh, with the pull request's own title and body)
#     or a test part's name (scripts/ci/test-parts.sh run NAME). The single
#     word "needed" names "checks" and every test part the trusted copy's
#     rules call for (the runner line sends that).
#     HEAD, when set, is the commit the run is for: when the pull request's
#     head is another commit now, the run ends at once with no status (its
#     newer commit is checked on its own).
#   sh "$RUNNER_TEMP/line-ci/dispatched-run.sh" --ended PR [RUN_URL]
#     After the job, whatever happened: when a pending status was posted and
#     no verdict followed (the run was cancelled, timed out or broke), posts
#     an error, so a status is never left pending.
#
# Never a false green. Success is posted only when:
#   - the pull request comes from this repository (a fork's code never runs
#     here with this job's tokens);
#   - its head is the commit read now, and it merges cleanly into its base as
#     the base is now (a conflict posts a failure);
#   - the parts named include "checks" and every test part the change's
#     classes call for (test-parts.sh matrix), and the change needs no part a
#     dispatch cannot run (the app build and the screens, when a pull
#     request's own run would make them); otherwise a failure, and nothing runs;
#   - every named part ran and passed, and the status reached GitHub;
#   - the quick checks ran every rule: one that can run only in the change's
#     own run ("Not run here") fails the status, so a change is never green
#     on a part of its rules.
# A "checks" part that ran out of time is posted as an error: not a failure,
# since a slow machine is not a broken change, and not a pass.
# Exit: 0 when success was posted; 1 when anything else was posted or nothing
# could be; 2 when the arguments name no pull request or no part.
# Needs: gh with a token that may write commit statuses, GH_REPO or a clone.
# DISPATCHED_STATE is the folder for its own files (default: RUNNER_TEMP).
here=$(cd "$(dirname "$0")" && pwd)
ended=0
if [ "${1:-}" = --ended ]; then ended=1; shift; fi
pr=${1:-}
parts=${2:-}
run_url=${3:-}
if [ "$ended" = 1 ]; then run_url=${2:-}; parts=""; fi
case "$pr" in ''|*[!0-9]*) echo "dispatched-run: a pull request number is needed." >&2; exit 2 ;; esac
state=${DISPATCHED_STATE:-${RUNNER_TEMP:-${TMPDIR:-/tmp}}}/dispatched-$pr
mkdir -p "$state" || exit 1

# Said where the run's page shows it, beside the log.
say() {
  echo "dispatched-run: $1" >&2
  [ -z "${GITHUB_STEP_SUMMARY:-}" ] || printf '%s\n' "$1" >> "$GITHUB_STEP_SUMMARY" || true
}

# post STATE DESCRIPTION: returns gh's own code, so a status that never
# reached GitHub never ends the job green.
post() {
  desc=$(printf '%s' "$2" | cut -c1-140)
  if [ -n "$run_url" ]; then
    gh api "repos/{owner}/{repo}/statuses/$sha" -f state="$1" -f context="CI passed" -f description="$desc" -f target_url="$run_url" >/dev/null
  else
    gh api "repos/{owner}/{repo}/statuses/$sha" -f state="$1" -f context="CI passed" -f description="$desc" >/dev/null
  fi
}

# verdict STATE DESCRIPTION CODE: the last word on the head. Exits CODE, or 1
# when the status could not be posted.
verdict() {
  if post "$1" "$2"; then : > "$state/decided"; else say "Could not post \"CI passed\" on $sha."; exit 1; fi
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

info=$(gh api "repos/{owner}/{repo}/pulls/$pr" --jq '[.head.sha, (.head.repo.full_name // ""), .base.repo.full_name, .base.ref, .head.ref, ([.labels[].name] | join(",")), .title, (.body // "")] | join("\n")') || {
  say "Could not read pull request $pr, so no \"CI passed\" was posted on it; run it again."; exit 1; }
field() { printf '%s\n' "$info" | sed -n "${1}p" | tr -d '\r'; }
sha=$(field 1); head_repo=$(field 2); base_repo=$(field 3); base_ref=$(field 4); head_ref=$(field 5); labels=$(field 6)
[ -n "$sha" ] || { say "Pull request $pr has no head commit, so no \"CI passed\" was posted on it."; exit 1; }
if [ -n "${HEAD:-}" ] && [ "$HEAD" != "$sha" ]; then
  say "This commit is no longer the change's newest; its newer commit is checked on its own."; exit 0
fi
[ "$head_repo" = "$base_repo" ] || verdict failure "This change comes from another copy of the project, so only its own push checks it." 1

# A parts list of only spaces or tabs names nothing.
set -f
set -- $parts
set +f
[ "$#" -gt 0 ] || verdict failure "No parts were named, so nothing was checked." 2
named=" $* "
asked_needed=0
running="Running: $*"
if [ "$#" -eq 1 ] && [ "$1" = needed ]; then asked_needed=1; running="Running the checks this change needs"; fi

post pending "$running" || { say "Could not post \"CI passed\" on $sha; nothing was run."; exit 1; }
printf '%s\n' "$sha" > "$state/sha"

# The merge, made here from the head read above and the base as it is now.
git fetch -q origin "+refs/pull/$pr/head:refs/line/head" "+refs/heads/$base_ref:refs/line/base" ||
  verdict error "Could not fetch the change and its base; run it again." 1
[ "$(git rev-parse refs/line/head)" = "$sha" ] ||
  verdict failure "A newer commit arrived while this ran; it gets its own run." 1
git checkout -q --detach refs/line/base || verdict error "Could not check out the base; run it again." 1
if ! git -c user.name="CI line" -c user.email="ci-line@users.noreply.github.com" merge -q --no-ff --no-edit refs/line/head >/dev/null 2>&1; then
  git merge --abort >/dev/null 2>&1 || true
  verdict failure "This change conflicts with $base_ref; bring it up to date first." 1
fi

# What the change needs, by the trusted copy's own rules, as the pull
# request's own run decides it (ci.yml's classify, app and screens jobs).
# Each answer is taken whole, without a pipe whose last command would hide
# its code, and an empty one is refused: no classes would mean no test parts,
# and a pass on the quick checks alone.
unknown="Could not work out what this change needs; run it again."
classes=$(sh "$here/classify.sh" HEAD^1 HEAD) || verdict error "$unknown" 1
classes=$(printf '%s' "$classes" | tr -d '\r' | tr '\n' ' ' | sed 's/^ *//; s/ *$//')
[ -n "$classes" ] || verdict error "$unknown" 1
matrix=$(sh "$here/test-parts.sh" matrix "$classes") || verdict error "$unknown" 1
matrix=$(printf '%s' "$matrix" | tr -d '\r\n ')
case "$matrix" in '['*']') ;; *) verdict error "$unknown" 1 ;; esac
needed="checks $(printf '%s' "$matrix" | tr -d '[]"' | tr ',' ' ')"
if [ "$asked_needed" = 1 ]; then set -f; set -- $needed; set +f; named=" $needed "; fi
full=$(. "$here/gate-lib.sh" && full_run_decide "$head_ref" "$labels" "$classes") || verdict error "$unknown" 1
case "$full" in yes|no) ;; *) verdict error "$unknown" 1 ;; esac
case ",$labels," in *,queue:hold,*) ;; *)
  if [ "$full" != yes ] && git diff --name-only HEAD^1 HEAD | grep -q '^packages/web/'; then full=yes; fi ;;
esac
cannot=""
if [ "$full" = yes ]; then
  case " $classes " in *" app "*|*" core "*|*" deps "*|*" tests "*|*" other "*) cannot="$cannot app" ;; esac
  case " $classes " in *" app "*|*" other "*) cannot="$cannot screens" ;; esac
fi
missing=""
for need in $needed; do
  case "$named" in *" $need "*) ;; *) missing="$missing $need" ;; esac
done
[ -z "$cannot" ] || verdict failure "Needs what a dispatched run cannot do yet:$cannot. Nothing was run." 1
[ -z "$missing" ] || verdict failure "Not asked to run what this change needs:$missing. Nothing was run." 1

# The pull request's words for the checks that read them (title, then body),
# and the generated template lists as the queue makes them when a change
# lands, as ci.yml's tests job makes them first.
printf '%s\n' "$info" | sed 1,6d > "$state/body.md"
export CHECKS_LOCAL_BODY="$state/body.md" CHECKS_LOCAL_OFFLINE=1
export CHECKS_LOCAL_SECONDS="${CHECKS_LOCAL_SECONDS:-900}"
if [ -f scripts/ci/gen-shipped-manifest.mjs ]; then
  node scripts/ci/gen-shipped-manifest.mjs --current >/dev/null || verdict error "Could not make the generated template lists; run it again." 1
fi

carried=""
failed=""
unfinished=""
notrun=""
for part in "$@"; do
  code=0
  case "$part" in
    checks)
      sh scripts/ci/checks-local.sh "HEAD^1" HEAD > "$state/checks.out" 2>&1 || code=$?
      cat "$state/checks.out" >&2
      # A rule the quick checks left to the change's own run is a rule not
      # checked here, so the part is never carried on the rest alone.
      notrun=$(awk '/^Not run here:/ { on = 1; next } on && /^  - / { sub(/^  - /, ""); sub(/ \([^()]*\)$/, ""); printf "%s%s", sep, $0; sep = ", "; next } { on = 0 }' "$state/checks.out")
      [ -z "$notrun" ] || [ "$code" -eq 1 ] || continue ;;
    *[!A-Za-z0-9._-]*) code=2 ;;
    *) sh scripts/ci/test-parts.sh run "$part" || code=$? ;;
  esac
  if [ "$code" -eq 0 ]; then carried="$carried $part"
  elif [ "$part" = checks ] && [ "$code" -eq 3 ]; then unfinished="$unfinished $part"
  else failed="$failed $part"; fi
done

[ -z "$failed" ] || verdict failure "Failed:$failed. Passed:${carried:- none}." 1
[ -z "$notrun" ] || verdict failure "Some checks can run only in the change's own run, so this one is not checked: $notrun." 1
[ -z "$unfinished" ] || verdict error "Did not finish in time (not a failure):$unfinished. Passed:${carried:- none}." 1
verdict success "Passed:$carried" 0
