section 'a dispatched run never reports a false green'
# scripts/ci/dispatched-run.sh as ci.yml's dispatched job calls it: from a
# copy of the dispatched ref's scripts/ci, in a checkout of that ref with an
# origin, from a set -e shell, with a gh that can refuse.
dr_dir=$(mktemp -d "$root/../.scratch/dr.XXXXXX")
mkdir -p "$dr_dir/bin" "$dr_dir/line-ci" "$dr_dir/seed/scripts/ci"
# gh: DR_PR_FAIL=1 refuses the pull request read, DR_STATUS_FAIL=1 refuses
# every status; each status posted is logged as "STATE DESCRIPTION". A pull
# request reads as its head, its head and base repositories, base and head
# branch, labels, title and body, one a line, as the script's --jq asks.
cat > "$dr_dir/bin/gh" <<'DRGHEOF'
#!/bin/sh
case "$*" in
  *pulls/*)
    [ "${DR_PR_FAIL:-0}" = 1 ] && exit 1
    case "$*" in *pulls/8*) h=$DR_HEAD8 ;; *pulls/9*) h=$DR_HEAD9 ;; *pulls/10*) h=$DR_HEAD10 ;; *) h=$DR_HEAD ;; esac
    printf '%s\n%s\no/r\nmain\n%s\n%s\nRaised beds\nCloses #1\n' "$h" "${DR_HEAD_REPO:-o/r}" "${DR_HEAD_REF:-change}" "${DR_LABELS:-}"; exit 0 ;;
  *check-runs*) n=$(cat "$DR_LOG.n" 2>/dev/null || echo 0); echo $((n + 1)) > "$DR_LOG.n"; if [ "$n" = 0 ]; then printf '%b' "${DR_OWN_RUN:-}"; else printf '%b' "${DR_OWN_AFTER:-${DR_OWN_RUN:-}}"; fi; exit 0 ;;
  *statuses/*)
    [ "${DR_STATUS_FAIL:-0}" = 1 ] && exit 1
    st=""; ds=""
    for a in "$@"; do case "$a" in state=*) st=${a#state=} ;; description=*) ds=${a#description=} ;; esac; done
    printf '%s %s\n' "$st" "$ds" >> "$DR_LOG"; exit 0 ;;
esac
exit 0
DRGHEOF
chmod +x "$dr_dir/bin/gh"
# The trusted copy: the script, and the rules it reads (what the change's
# classes are, the parts they call for, whether it is a full run).
cp "$root/templates/scripts/ci/dispatched-run.sh" "$dr_dir/line-ci/dispatched-run.sh"
cp "$root/templates/scripts/ci/job-run.mjs" "$root/templates/scripts/ci/job-run-read.mjs" "$dr_dir/line-ci/"
# DR_CLASSIFY=fail or empty and DR_MATRIX_FAIL=1 make them fail or answer nothing.
printf '#!/bin/sh\n[ "${DR_CLASSIFY:-}" = fail ] && exit 1\n[ "${DR_CLASSIFY:-}" = empty ] && exit 0\nprintf "%%s\\n" "${DR_CLASSES:-scripts}"\n' > "$dr_dir/line-ci/classify.sh"
printf '#!/bin/sh\n[ "${DR_MATRIX_FAIL:-}" = 1 ] && exit 1\nprintf "%%s\\n" "${DR_MATRIX:-[]}"\n' > "$dr_dir/line-ci/test-parts.sh"
printf 'full_run_decide() { echo "${DR_FULL:-no}"; }\n' > "$dr_dir/line-ci/gate-lib.sh"
# The project's own parts, which run on the merge: checks-local exits
# DR_CHECKS (0 pass, 1 fail, 3 out of time) and records the merge's parents,
# or with DR_KILL=1 stops the run that started it, as a cancel would;
# test-parts passes "beds" and knows no other part.
# DR_NOTRUN=1 has it name a rule it left to the change's own run.
cat > "$dr_dir/seed/scripts/ci/checks-local.sh" <<'DRCHECKSEOF'
#!/bin/sh
[ "${DR_KILL:-}" = 1 ] && kill -9 "$PPID"
[ -z "${DR_SEEN:-}" ] || env | sed 's/=.*//' | sort > "$DR_SEEN.checks"
git rev-parse HEAD^1 HEAD^2 > "$DR_PARENTS"
if [ "${DR_NOTRUN:-}" = 1 ]; then
  printf 'Not run here:\n  - Garden beds named (it needs GitHub'"'"'s own context)\nQuick checks passed: 3 steps in 1s.\n'
fi
exit "${DR_CHECKS:-0}"
DRCHECKSEOF
# "seen" records the names of the settings it was given; "nested" is a test
# of this very kind of run, as the plugin's own suite has, run inside a run
# the line sent: a dispatched run of its own for pull request 9.
cat > "$dr_dir/seed/scripts/ci/test-parts.sh" <<'DRPARTSEOF'
#!/bin/sh
case "$2" in
  beds) exit 0 ;;
  seen) env | sed 's/=.*//' | sort > "$DR_SEEN"; exit 0 ;;
  nested) DR_LOG="$DR_NESTED" DR_HEAD="$DR_HEAD9" DR_MATRIX='[]' DISPATCHED_STATE="$DR_NESTED.state" sh "$DR_LINE_CI/dispatched-run.sh" 9 checks >/dev/null 2>&1; exit $? ;;
esac
echo "no test part named $2" >&2
exit 2
DRPARTSEOF
# The project's own workflow: classify as ci.yml writes it, and an app job
# (its build exits DR_APP) and a screens job that a full run of the app
# holds; a "fence" job with a step no dispatched run can take.
printf '#!/bin/sh\necho "$1" >> "$DR_JOBS"\nexit "${DR_APP:-0}"\n' > "$dr_dir/seed/scripts/ci/job-step.sh"
mkdir -p "$dr_dir/seed/.github/workflows"
cat > "$dr_dir/seed/.github/workflows/ci.yml" <<'DRCIEOF'
on:
  pull_request:
defaults:
  run:
    shell: sh -e {0}
jobs:
  checks:
    if: github.event_name == 'pull_request' && vars.CI_LINE != 'on'
    steps:
      - run: echo rules
  classify:
    if: github.event_name == 'pull_request' && vars.CI_LINE != 'on'
    outputs:
      classes: ${{ steps.classes.outputs.classes }}
      parts: ${{ steps.classes.outputs.parts }}
      full: ${{ steps.classes.outputs.full }}
    steps:
      - uses: actions/checkout@v4
      - id: classes
        name: Classify the change
        env:
          HEAD_REF: ${{ github.head_ref }}
          LABELS: ${{ join(github.event.pull_request.labels.*.name, ',') }}
        run: |
          classes=$(sh scripts/ci/classify.sh "HEAD^1" "${{ github.sha }}")
          echo "classes=$classes" >> "$GITHUB_OUTPUT"
          . scripts/ci/gate-lib.sh
          full=$(full_run_decide "$HEAD_REF" "$LABELS" "$classes")
          echo "full=$full" >> "$GITHUB_OUTPUT"
          parts=$(sh scripts/ci/test-parts.sh matrix "$classes")
          echo "parts=$parts" >> "$GITHUB_OUTPUT"
  app:
    needs: classify
    if: github.event_name == 'pull_request' && needs.classify.outputs.full == 'yes' && contains(needs.classify.outputs.classes, 'app')
    steps:
      - uses: actions/checkout@v4
      - name: The production build
        run: sh scripts/ci/job-step.sh "app ${{ github.event.pull_request.number }}"
  tests:
    needs: [gate, classify]
    if: ${{ !cancelled() && (needs.classify.outputs.parts || needs.gate.outputs.parts || '[]') != '[]' }}
    steps:
      - run: echo parts
  screens:
    needs: classify
    if: github.event_name == 'pull_request' && needs.classify.outputs.full == 'yes' && contains(needs.classify.outputs.classes, 'app')
    steps:
      - name: Render each screen
        run: sh scripts/ci/job-step.sh screens
  fence:
    if: github.event_name == 'pull_request' && contains(needs.classify.outputs.classes, 'fence')
    steps:
      - uses: actions/setup-node@v4
DRCIEOF
# origin: main, the change as pull request 7, a change that conflicts with
# main as pull request 8, and main moved on after both.
(
  git init -q --bare "$dr_dir/origin.git"
  cd "$dr_dir/seed" && git init -q -b main . && git config user.email t@example.com && git config user.name t
  echo beds > plan.txt && git add -A && git commit -q -m base && git remote add origin "$dr_dir/origin.git"
  git checkout -q -b change && echo soil > soil.txt && git add soil.txt && git commit -q -m soil
  git push -q origin change:refs/pull/7/head
  git checkout -q main && git checkout -q -b clash && echo rocks > plan.txt && git commit -q -am rocks
  git push -q origin clash:refs/pull/8/head
  git checkout -q main && git checkout -q -b paths && echo gravel > paths.txt && git add paths.txt && git commit -q -m paths
  git push -q origin paths:refs/pull/9/head
  git checkout -q main && echo water > water.txt && echo herbs > plan.txt && git add -A && git commit -q -m water
  git push -q origin main
  git push -q origin main:refs/pull/10/head
  git clone -q "$dr_dir/origin.git" "$dr_dir/repo"
) >/dev/null 2>&1
dr_head=$(git -C "$dr_dir/seed" rev-parse change)
dr_head8=$(git -C "$dr_dir/seed" rev-parse clash)
dr_head9=$(git -C "$dr_dir/seed" rev-parse paths)
dr_main=$(git -C "$dr_dir/seed" rev-parse main)
# dr_run ARGS... -- [VAR=VALUE ...]: "CODE|STATUSES" as the job would end.
dr_run() {
  : > "$dr_dir/log"; : > "$dr_dir/summary"
  (
    set -e
    # A stand-in run is given only what its case names, never what the job running this test was handed: a pull
    # request's own checks job has a BASE of its own, and a sent run has all of these.
    unset BASE HEAD PR PARTS PART RUN_URL
    cd "$dr_dir/repo"
    export PATH="$dr_dir/bin:$PATH" DR_LOG="$dr_dir/log" DR_HEAD="$dr_head" DR_HEAD8="$dr_head8" DR_HEAD9="$dr_head9" DR_HEAD10="$dr_main" DR_PARENTS="$dr_dir/parents" DR_JOBS="$dr_dir/jobs"
    : > "$dr_dir/jobs"
    rm -f "$dr_dir/log.n"
    dr_args=""
    while [ "$#" -gt 0 ] && [ "$1" != -- ]; do dr_args="$dr_args$1
"; shift; done
    [ "$#" -eq 0 ] || shift
    for kv in "$@"; do export "$kv"; done
    export GITHUB_STEP_SUMMARY="$dr_dir/summary" DISPATCHED_STATE="${DR_STATE:-$dr_dir/state}"
    code=0
    set -f
    IFS='
'
    sh "$dr_dir/line-ci/dispatched-run.sh" $dr_args >/dev/null 2>&1 || code=$?
    printf '%s|%s' "$code" "$(tr '\n' ';' < "$DR_LOG")"
  )
}
eq "every part the change needs passed: success, naming what passed" "0|pending Running: checks beds;success Passed: checks beds;" "$(dr_run 7 'checks beds' -- 'DR_MATRIX=["beds"]')"
eq "it tested the change merged into main as main is now" "$dr_main $dr_head" "$(tr '\n' ' ' < "$dr_dir/parents" | sed 's/ $//')"
eq "a parts list of only spaces or tabs posts a failure, never a green" "2|failure No parts were named, so nothing was checked.;" "$(dr_run 7 '  	 ')"
eq "a test part the change needs and was not asked for fails, and nothing runs" "1|pending Running: checks;failure Nothing was checked: this run left out some of what the change needs: beds.;" "$(dr_run 7 checks -- 'DR_MATRIX=["beds"]')"
eq "the quick checks are always needed" "1|pending Running: beds;failure Nothing was checked: this run left out some of what the change needs: checks.;" "$(dr_run 7 beds)"
eq "a full run's app build and screens are needed, and a run not asked for them fails before anything runs" "1|pending Running: checks;failure Nothing was checked: this run left out some of what the change needs: app screens.;|" "$(dr_run 7 checks -- DR_FULL=yes DR_CLASSES=app)|$(cat "$dr_dir/jobs")"
eq "asked for them, it runs the app's build and the screens as the workflow writes them, on the change" "0|pending Running: checks app screens;success Passed: checks app screens;|app 7;screens;" "$(dr_run 7 'checks app screens' -- DR_FULL=yes DR_CLASSES=app)|$(tr '\n' ';' < "$dr_dir/jobs")"
eq "an app build that fails fails the status, naming it" "1|pending Running: checks app screens;failure Failed: app screens. Passed: checks.;" "$(dr_run 7 'checks app screens' -- DR_FULL=yes DR_CLASSES=app DR_APP=1)"
eq "a job named outside a full run still runs when asked" "0|pending Running: checks app;success Passed: checks app;" "$(dr_run 7 'checks app')"
eq "a job with a step a dispatched run cannot take fails the status, never a green that carried less, and says it was not run" "1|pending Running: checks fence;failure Could not be run in a run like this: fence. Passed: checks.;" "$(dr_run 7 'checks fence' -- DR_CLASSES=fence)"
eq "the same job, when the change needs it, is needed and fails" "1|pending Running the checks this change needs;failure Could not be run in a run like this: fence. Passed: checks.;" "$(dr_run 7 needed -- DR_CLASSES=fence)"
eq "a part that failed and a part that could not be run are each named" "1|pending Running: checks app fence;failure Failed: app. Could not be run in a run like this: fence. Passed: checks.;" "$(dr_run 7 'checks app fence' -- DR_CLASSES=fence DR_APP=1)"
eq "a part it does not know fails the status" "1|pending Running: checks compost;failure Failed: compost. Passed: checks.;" "$(dr_run 7 'checks compost')"
eq "a part with odd characters fails the status" "1|pending Running: checks b*ds;failure Failed: b*ds. Passed: checks.;" "$(dr_run 7 'checks b*ds')"
eq "a failing checks part fails the status" "1|pending Running: checks;failure Failed: checks. Passed: none.;" "$(dr_run 7 checks -- DR_CHECKS=1)"
eq "checks that ran out of time are an error, not a failure and never a pass" "1|pending Running: checks beds;error Did not finish in time (not a failure): checks. Passed: beds.;" "$(dr_run 7 'checks beds' -- DR_CHECKS=3)"
eq "a status GitHub refused ends the job red" "1|" "$(dr_run 7 checks -- DR_STATUS_FAIL=1)"
eq "a pull request it cannot read ends red, posts nothing, and says so on the run's page" "1|1" "$(dr_run 7 checks -- DR_PR_FAIL=1 | cut -c1-2)$(grep -c 'Could not read pull request 7' "$dr_dir/summary")"
eq "a head newer than the one fetched is never passed" "1|pending Running: checks;failure A newer commit arrived while this ran; it gets its own run.;" "$(dr_run 7 checks -- DR_HEAD=0123456789abcdef0123456789abcdef01234567)"
eq "a change that conflicts with main fails, saying so" "1|pending Running: checks;failure This change conflicts with main; bring it up to date first.;" "$(dr_run 8 checks)"
# A head main already holds (merged another way while its run waited): the run still ends with its word, on main as it is.
eq "a head main already holds is checked on main as it is and gets its word, never a status left pending" "0|pending Running: checks;success Passed: checks;" "$(dr_run 10 checks)"
eq "a change from a fork is refused before anything of it runs" "1|failure This change comes from another copy of the project, so only its own push checks it.;" "$(dr_run 7 checks -- DR_HEAD_REPO=someone/r)"
# "needed": the trusted copy names the parts, so nothing asked for is missing.
eq "needed runs the quick checks and every test part the change calls for" "0|pending Running the checks this change needs;success Passed: checks beds;" "$(dr_run 7 needed -- 'DR_MATRIX=["beds"]')"
eq "needed with no test parts runs the quick checks" "0|pending Running the checks this change needs;success Passed: checks;" "$(dr_run 7 needed)"
eq "a batch whose own full run passed on its head gets the true word, whatever waited there before" "0|success Proven by this batch's own full run.;" "$(dr_run 7 needed -- DR_HEAD_REF=batch-2026-12-24-135905 'DR_OWN_RUN=classify\tsuccess\nchecks\tsuccess\nCI passed\tsuccess\n')"
eq "an earlier pending word on a batch head is replaced by success once its own run passed" "0|success Proven by this batch's own full run.;" "$(dr_run 7 needed -- DR_HEAD_REF=batch-2026-12-24-135905 'DR_OWN_RUN=classify\tsuccess\nchecks\tsuccess\nCI passed\tsuccess\n' DR_EARLIER=pending)"
eq "a batch whose own run passes only after the line began never ends errored: the line's error becomes success" "0|pending Running the checks this change needs;success Proven by this batch's own full run.;" "$(dr_run 7 needed -- DR_HEAD_REF=batch-2026-12-24-135905 DR_CLASSIFY=fail DR_OWN_AFTER='classify\tsuccess\nchecks\tsuccess\nCI passed\tsuccess\n')"
eq "classify and checks passed but the gate is still running: unproven, the line checks as before" "0|pending Running the checks this change needs;success Passed: checks;" "$(dr_run 7 needed -- DR_HEAD_REF=batch-2026-12-24-135905 'DR_OWN_RUN=classify\tsuccess\nchecks\tsuccess\ntests\t\nCI passed\t\n')"
eq "classify and checks passed but the gate failed: unproven, and the line's own error is never turned into success" "1|pending Running the checks this change needs;error Could not work out what this change needs; run it again.;" "$(dr_run 7 needed -- DR_HEAD_REF=batch-2026-12-24-135905 DR_CLASSIFY=fail 'DR_OWN_RUN=classify\tsuccess\nchecks\tsuccess\nCI passed\tfailure\n')"
eq "classify and checks passed, the gate absent: unproven" "0|pending Running the checks this change needs;success Passed: checks;" "$(dr_run 7 needed -- DR_HEAD_REF=batch-2026-12-24-135905 'DR_OWN_RUN=classify\tsuccess\nchecks\tsuccess\n')"
eq "the gate's success with the line's hand-over (classify and checks skipped) is not a proof either" "0|pending Running the checks this change needs;success Passed: checks;" "$(dr_run 7 needed -- DR_HEAD_REF=batch-2026-12-24-135905 'DR_OWN_RUN=classify\tskipped\nchecks\tskipped\nCI passed\tsuccess\n')"
eq "a batch whose own run skipped its checks is checked by the line as before" "0|pending Running the checks this change needs;success Passed: checks;" "$(dr_run 7 needed -- DR_HEAD_REF=batch-2026-12-24-135905 'DR_OWN_RUN=classify\tskipped\nchecks\tskipped\n')"
eq "a change that is no batch is checked by the line whatever its own run did" "0|pending Running the checks this change needs;success Passed: checks;" "$(dr_run 7 needed -- 'DR_OWN_RUN=classify\tsuccess\nchecks\tsuccess\nCI passed\tsuccess\n')"
eq "needed is still refused for a change from a fork" "1|failure This change comes from another copy of the project, so only its own push checks it.;" "$(dr_run 7 needed -- DR_HEAD_REPO=someone/r)"
eq "needed still fails a change that conflicts with main" "1|pending Running the checks this change needs;failure This change conflicts with main; bring it up to date first.;" "$(dr_run 8 needed)"
eq "needed on a full run of the app carries the quick checks, its test parts, the app's build and the screens" "0|pending Running the checks this change needs;success Passed: checks beds app screens;" "$(dr_run 7 needed -- DR_FULL=yes DR_CLASSES=app 'DR_MATRIX=["beds"]')"
eq "a job reads the switch as off, as the change's own run did" "0|pending Running the checks this change needs;success Passed: checks app screens;" "$(dr_run 7 needed -- DR_FULL=yes DR_CLASSES=app 'VARS_JSON={"CI_LINE":"on"}')"
eq "needed with a class list it could not work out is an error" "1|pending Running the checks this change needs;error Could not work out what this change needs; run it again.;" "$(dr_run 7 needed -- DR_CLASSIFY=fail)"
# HEAD: a run sent for a commit the change has moved past says nothing on it.
eq "a run for a commit that is no longer the change's newest ends with no status" "0|1" "$(dr_run 7 needed -- HEAD=0123456789abcdef0123456789abcdef01234567)$(grep -c "no longer the change's newest" "$dr_dir/summary")"
eq "a run for the change's newest commit runs as usual" "0|pending Running the checks this change needs;success Passed: checks;" "$(dr_run 7 needed -- "HEAD=$dr_head")"
# A part is given what its job has in the change's own run: none of what the
# line's sending hands the step (ci.yml's dispatched job), nor this run's own
# settings for the change, nor the sign-in it reports with. A suite that tests
# this very kind of run, run as a part of one, passes as in its own run.
dr_url=https://github.com/maya/rooftop-garden/actions/runs/901
dr_nested=$(dr_run 7 needed -- 'DR_MATRIX=["nested"]' "DR_NESTED=$dr_dir/nested" "DR_LINE_CI=$dr_dir/line-ci" PR=7 PARTS=needed PART= "HEAD=$dr_head" "RUN_URL=$dr_url" GH_TOKEN=garden-key GH_REPO=maya/rooftop-garden GH_PACKAGES_TOKEN=seed-key 'SECRETS_JSON={}' 'VARS_JSON={}')
eq "a dispatched run's own tests, run as a part of a run the line sent, pass as in the change's own run" "0|pending Running the checks this change needs;success Passed: checks nested;|pending Running: checks;success Passed: checks;" "$dr_nested|$(tr '\n' ';' < "$dr_dir/nested")"
eq "a part is given none of the sending's settings, the run's own or its sign-in, and what its job has" "0|pending Running: checks seen;success Passed: checks seen;|0 1|0 1" \
  "$(dr_run 7 'checks seen' -- "DR_SEEN=$dr_dir/seen" PR=7 'PARTS=checks seen' PART= "HEAD=$dr_head" "RUN_URL=$dr_url" GH_TOKEN=garden-key GH_REPO=maya/rooftop-garden GH_PACKAGES_TOKEN=seed-key 'SECRETS_JSON={"WATER_KEY":"k1"}' 'VARS_JSON={}')|$(grep -cxE 'PR|PARTS|PART|HEAD|BASE|RUN_URL|GH_TOKEN|GH_REPO|SECRETS_JSON|VARS_JSON|JOB_.*|CHECKS_LOCAL_BODY|CHECKS_LOCAL_OFFLINE' "$dr_dir/seen") $(grep -cx GH_PACKAGES_TOKEN "$dr_dir/seen")|$(grep -cxE 'PR|PARTS|PART|HEAD|BASE|RUN_URL|GH_TOKEN|GH_REPO|SECRETS_JSON|VARS_JSON|JOB_.*' "$dr_dir/seen.checks") $(grep -cx CHECKS_LOCAL_BODY "$dr_dir/seen.checks")"
# A rule the quick checks could not run here is never carried as a pass.
eq "a rule the quick checks left to the change's own run fails the status, never a green" "1|pending Running: checks beds;failure Some checks can run only in the change's own run, so this one is not checked: Garden beds named.;" "$(dr_run 7 'checks beds' -- DR_NOTRUN=1)"
eq "the same with needed" "1|pending Running the checks this change needs;failure Some checks can run only in the change's own run, so this one is not checked: Garden beds named.;" "$(dr_run 7 needed -- DR_NOTRUN=1)"
eq "a real failure is named before a rule left out" "1|pending Running: checks;failure Failed: checks. Passed: none.;" "$(dr_run 7 checks -- DR_NOTRUN=1 DR_CHECKS=1)"
mkdir -p "$dr_dir/hung/dispatched-7" && printf '%s\n' "$dr_head" > "$dr_dir/hung/dispatched-7/sha"
eq "a run that ended before its verdict leaves an error, never a pending status" "1|error The run ended before it reached a verdict; run it again.;" "$(dr_run --ended 7 -- "DR_STATE=$dr_dir/hung")"
eq "after a verdict, the end says nothing more" "0|" "$(dr_run --ended 7 -- "DR_STATE=$dr_dir/state")"
eq "a class list it could not work out is an error, never a pass on the quick checks alone" "1|pending Running: checks;error Could not work out what this change needs; run it again.;" "$(dr_run 7 checks -- DR_CLASSIFY=fail)"
eq "a change that adds nothing to main needs nothing run, and passes in plain words, never \"could not work out\"" "0|pending Running: checks;success Nothing to run: this change adds nothing to main.;" "$(dr_run 10 checks -- DR_CLASSIFY=empty)"
eq "an empty class list is refused the same way" "1|pending Running: checks;error Could not work out what this change needs; run it again.;" "$(dr_run 7 checks -- DR_CLASSIFY=empty)"
eq "a parts list it could not work out is refused the same way" "1|pending Running: checks;error Could not work out what this change needs; run it again.;" "$(dr_run 7 checks -- DR_MATRIX_FAIL=1)"
dr_run 7 checks >/dev/null
dr_stopped=$(dr_run 7 checks -- DR_KILL=1)
eq "a run stopped after an earlier run's verdict never keeps that verdict's marks" "pending Running: checks; 1|error The run ended before it reached a verdict; run it again.;" "${dr_stopped#*|} $(dr_run --ended 7)"
eq "the repository's copies are the template's" "same same same" "$(for f in dispatched-run.sh job-run.mjs job-run-read.mjs; do if [ ! -f "$root/../scripts/ci/$f" ] || cmp -s "$root/templates/scripts/ci/$f" "$root/../scripts/ci/$f"; then printf 'same '; fi; done | sed 's/ $//')"
# "CI passed" is decided by what ran in its own run, never by the switch as it
# is read later; the dispatched job runs its decider from the dispatched ref.
for dr_pair in "template:$root/templates/.github/workflows/ci.yml" "repository:$root/../.github/workflows/ci.yml"; do
  dr_label=${dr_pair%%:*}; dr_ci=${dr_pair#*:}
  [ -f "$dr_ci" ] || continue
  dr_job=$(awk '/^  ci-passed:/{on=1; next} on && /^  [a-z]/{exit} on' "$dr_ci")
  eq "CI passed reads no switch ($dr_label)" "0" "$(printf '%s\n' "$dr_job" | grep -c "CI_LINE ==\|CI_LINE !=")"
  # Checks or classify skipped hands over to the line (a waiting result, never a bare green); the parts a run
  # named but never ran, with the checks run, still fail it.
  eq "CI passed fails when the parts it named did not run, and hands over to the line when the checks or classify were left to it ($dr_label)" "1 1" "$(printf '%s\n' "$dr_job" | grep -cF "if: needs.checks.result != 'skipped' && needs.classify.result == 'success' && needs.classify.outputs.parts != '[]' && needs.tests.result == 'skipped'") $(printf '%s\n' "$dr_job" | grep -cF "if: needs.checks.result == 'skipped' || needs.classify.result == 'skipped'")"
  # Not named as a rule check: the queue starts again a run that was only
  # stopped, and never one whose "Fail when" step failed.
  eq "that step is not named as a rule check, so a stopped run is started again ($dr_label)" "1 0" "$(printf '%s\n' "$dr_job" | grep -c '^      - name: Stop here when the checks this change needs did not run$') $(printf '%s\n' "$dr_job" | grep -c '^      - name: Fail when')"
  dr_job=$(awk '/^  dispatched:/{on=1; next} on && /^  [a-z]/{exit} on' "$dr_ci")
  eq "the dispatched job checks out no pull request code, copies its decider first, has the tests' limit and always ends with a word ($dr_label)" "0 1 1 1" "$(printf '%s\n' "$dr_job" | grep -c 'refs/pull') $(printf '%s\n' "$dr_job" | grep -c 'cp -R scripts/ci "\$RUNNER_TEMP/line-ci"') $(printf '%s\n' "$dr_job" | grep -cF "timeout-minutes: \${{ fromJSON(inputs.measure || '180') }}") $(printf '%s\n' "$dr_job" | grep -c 'dispatched-run.sh" --ended')"
  eq "the dispatched job is told the commit it is for, and a newer dispatch for the same change replaces the older ($dr_label)" "1 1" "$(printf '%s\n' "$dr_job" | grep -cF 'HEAD: ${{ inputs.head }}') $(grep -cF "cancel-in-progress: \${{ github.event_name == 'pull_request' || (github.event_name == 'workflow_dispatch' && (inputs.pr != '' || github.ref_name != github.event.repository.default_branch)) }}" "$dr_ci")"
done
mv "$dr_dir" "$dr_dir.done"
