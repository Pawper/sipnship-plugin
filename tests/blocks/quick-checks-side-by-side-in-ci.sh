section 'quick checks side by side in CI'
# Slow, and kept (#5632): the checks are made-up ones, and only this proves CI's side-by-side step keeps each check's result and settings.
# The checks job runs its steps side by side in one step, the same runner and
# the same list as the push guard (scripts/ci/checks-local.sh --ci), and each
# "Fail when ..." step after it shows its own check's result under its own
# name without running it again. A small repository of Maya's rooftop-garden
# app: one check fails on a dry bed, one is slow, one fails when it is handed
# a token its step never had, one needs its step's token, one kills itself in
# a storm, and some are left to their own steps (marked to run in order, a
# setting the side-by-side step lacks or sets otherwise, no kept result).
qs=$(mktemp -d)
# The checks job's steps, NAME|ENV|COMMAND, in order; SHA stands for github.sha.
qs_steps='Fail when the beds are not watered||sh scripts/ci/check-log.sh sh scripts/ci/water-check.sh "$BASE" "SHA"
Fail when the trellis is slow to check||sh scripts/ci/check-log.sh sh scripts/ci/trellis-check.sh
Fail when the seed list is stale||sh scripts/ci/check-log.sh sh scripts/ci/seed-check.sh "$BASE"
Fail when the gate is left open||sh scripts/ci/check-log.sh sh scripts/ci/gate-check.sh
Fail when the hose cannot be reached|GH_TOKEN: ${{ github.token }}|sh scripts/ci/check-log.sh sh scripts/ci/hose-check.sh
Fail when the scarecrow falls over||sh scripts/ci/check-log.sh sh scripts/ci/scarecrow-check.sh
Fail when the compost is turned too early||sh scripts/ci/check-log.sh sh scripts/ci/compost-check.sh
Fail when the frost line is crossed|FROST_LINE: ${{ vars.FROST_LINE }}|sh scripts/ci/check-log.sh sh scripts/ci/frost-check.sh
Fail when the rain gauge is misread|GH_TOKEN: ${{ secrets.RAIN_TOKEN }}|sh scripts/ci/check-log.sh sh scripts/ci/rain-check.sh
Fail when the soil is too acid||sh scripts/ci/check-log.sh sh scripts/ci/soil-check.sh
Fail when the shed is left unlocked||sh scripts/ci/shed-check.sh'
qs_checks="water trellis seed gate hose scarecrow compost frost rain soil shed"
(
  cd "$qs" && git init -q -b main && git config user.email t@t && git config user.name t && git config core.autocrlf false
  mkdir -p .github/workflows scripts/ci
  cp "$root"/templates/scripts/ci/*.sh "$root"/templates/scripts/ci/*.txt scripts/ci/
  for c in $qs_checks; do
    printf '#!/bin/sh\necho x >> "$QS_COUNT/%s"\n' "$c" > "scripts/ci/$c-check.sh"
  done
  printf 'if grep -q dry beds.txt; then echo "Bed 3 is dry: water it before the frost."; exit 1; fi\necho "Every bed is watered."\n' >> scripts/ci/water-check.sh
  printf 'sleep 3\necho "The trellis stands."\n: > "$QS_COUNT/trellis.done"\n' >> scripts/ci/trellis-check.sh # waits-on-clock-ok: CI gives no allowance, so a slow check is waited for and passes however long it takes
  # Like a check that reads issues when it holds a token: its step has none, so it must not see one.
  printf 'if [ -n "${GH_TOKEN+set}${PR_NUMBER+set}${PR_BODY+set}" ]; then echo "The gate check was handed a token or a body its step never had."; exit 1; fi\n' >> scripts/ci/gate-check.sh
  # Before a push no check has a token (no network calls there); in CI it keeps its own.
  printf '[ -z "${CHECK_LOG_KEEP:-}" ] || [ "$GH_TOKEN" = garden-token ] || { echo "The hose check lost its own token."; exit 1; }\n' >> scripts/ci/hose-check.sh
  printf 'if grep -q storm beds.txt; then kill -9 $$; fi\n' >> scripts/ci/scarecrow-check.sh
  printf '[ -z "${QS_ORDER:-}" ] || [ -f "$QS_COUNT/trellis.done" ] || { echo "The compost was turned while the trellis was still being checked."; exit 1; }\n' >> scripts/ci/compost-check.sh
  {
    printf 'name: CI\non: pull_request\njobs:\n  checks:\n    runs-on: RUNS_ON\n    env:\n      BASE: HEAD^1\n    steps:\n'
    printf '      - uses: actions/checkout@v4\n      - id: classes\n        name: Classify the change\n        run: echo classes\n'
    printf '      - id: quick\n        name: Run the quick checks side by side\n        env:\n          GH_TOKEN: ${{ github.token }}\n'
    printf '          PR_NUMBER: ${{ github.event.pull_request.number }}\n'
    printf '        run: CHECKS_DONE='"'"'${{ runner.temp }}/checks-done'"'"' sh scripts/ci/checks-local.sh --ci "$BASE" "${{ github.sha }}"\n'
    printf '%s\n' "$qs_steps" | while IFS='|' read -r name env cmd; do
      printf '      - name: %s\n' "$name"
      case "$name" in *compost*) printf '        # In order: it turns the compost, which a check beside it would read half made.\n' ;; esac
      [ -z "$env" ] || printf '        env:\n          %s\n' "$env"
      # The soil step sets a value in its run block before its check: only its own step runs it right.
      case "$name" in *soil*) printf '        run: |\n          export SOIL_PH=6\n          %s\n' "$cmd"; continue ;; esac
      printf '        run: %s\n' "$(printf '%s' "$cmd" | sed 's/SHA/${{ github.sha }}/')"
    done
    printf '      - name: Say what failed\n        if: failure()\n        run: sh scripts/ci/failure-report.sh job "$RUNNER_TEMP/check.log"\n'
  } > .github/workflows/ci.yml
  printf 'tomatoes wet\n' > beds.txt
  git add -A && git commit -q -m base
  git checkout -q -b dry && printf 'tomatoes dry\n' > beds.txt && git commit -qam dry
  git checkout -q main && git checkout -q -b storm && printf 'tomatoes storm\n' > beds.txt && git commit -qam storm
  git checkout -q main && git checkout -q -b wet && printf 'tomatoes wet\nbasil wet\n' > beds.txt && git commit -qam wet
) >/dev/null 2>&1
# qs_key RT ARGS...: the file a check's kept result has, by its command line.
qs_key() { qs_k=$1; shift; printf '%s/checks-done/%s' "$qs_k" "$(printf '%s\n' "$@" | cksum | tr ' ' _)"; }
# qs_job BRANCH RUNNER_TEMP [TAMPER]: the checks job as GitHub runs it: the
# side-by-side step (with a token), then each "Fail when ..." step in order
# with its own settings, stopping at the first that fails. TAMPER runs between
# the two. Prints the side-by-side step's words, "job rc=N", the step it failed
# at, and how many times each check ran.
qs_job() {
  qs_rt=$2
  (
    cd "$qs" && git checkout -q "$1" || exit 1
    export RUNNER_TEMP="$qs_rt" GITHUB_ENV="$qs_rt/env" BASE='HEAD^1' QS_COUNT="$qs_rt" CHECKS_LOCAL_SECONDS=1
    sha=$(git rev-parse HEAD)
    GH_TOKEN=garden-token PR_NUMBER= sh scripts/ci/checks-local.sh --ci "$BASE" "$sha" 2>&1; echo "quick rc=$?"
    [ -z "${3:-}" ] || eval "$3"
    CHECKS_DONE=$(sed -n 's/^CHECKS_DONE=//p' "$GITHUB_ENV"); export CHECKS_DONE
    rc=0
    while IFS='|' read -r name env cmd; do
      cmd=$(printf '%s' "$cmd" | sed "s/SHA/$sha/")
      case "$env" in GH_TOKEN:*github.token*) tok=garden-token ;; GH_TOKEN:*) tok=rain-token ;; *) tok="" ;; esac
      if [ -n "$tok" ]; then step_rc=0; GH_TOKEN=$tok eval "$cmd" > "$qs_rt/step.out" 2>&1 || step_rc=1
      else step_rc=0; (unset GH_TOKEN; eval "$cmd") > "$qs_rt/step.out" 2>&1 || step_rc=1; fi
      if [ "$step_rc" != 0 ]; then rc=1; echo "failed at: $name"; break; fi
    done <<EOF
$qs_steps
EOF
    echo "job rc=$rc"
    for c in $qs_checks; do printf '%s=%s ' "$c" "$(grep -c x "$qs_rt/$c" 2>/dev/null || echo 0)"; done; echo
  )
}
qs_rt=$(mktemp -d)
qs_dry=$(qs_job dry "$qs_rt")
eq "the side-by-side step itself never fails: a failure is its check's own step's" "1" "$(printf '%s\n' "$qs_dry" | grep -c '^quick rc=0$')"
eq "a check that fails side by side is named there by its own step's name" "1" "$(printf '%s\n' "$qs_dry" | grep -c '^Failed: Fail when the beds are not watered$')"
eq "the job ends non-zero at that check's own step, as before" "job rc=1|failed at: Fail when the beds are not watered" "$(printf '%s\n' "$qs_dry" | grep '^job rc=')|$(printf '%s\n' "$qs_dry" | grep '^failed at: ')"
eq "and its check log holds the check's own words for the report" "1" "$(grep -c 'Bed 3 is dry: water it before the frost.' "$qs_rt/check.log")"
eq "the failing check ran once: the step showed what was kept" "water=1" "$(printf '%s\n' "$qs_dry" | tail -n 1 | cut -d' ' -f1)"
eq "a slow check is waited for, with no time allowance in CI" "1" "$(printf '%s\n' "$qs_dry" | grep -c '^Passed: Fail when the trellis is slow to check$')"
eq "a check whose step has no token is never handed the side-by-side step's token, number or body" "1" "$(printf '%s\n' "$qs_dry" | grep -c '^Passed: Fail when the gate is left open$')"
eq "a check whose step has the same token keeps it" "1" "$(printf '%s\n' "$qs_dry" | grep -c '^Passed: Fail when the hose cannot be reached$')"
eq "steps marked in order, with a setting the step lacks or sets otherwise, doing more than their check, or keeping no result are left to their own steps" "5" "$(printf '%s\n' "$qs_dry" | grep -cE '^  - Fail when the (compost is turned too early \(marked to run in order\)|frost line is crossed \(this step does not carry its setting FROST_LINE as that step sets it\)|rain gauge is misread \(this step does not carry its setting GH_TOKEN as that step sets it\)|soil is too acid \(its run block has commands only its own step runs\)|shed is left unlocked \(it does not keep its result through check-log.sh\))$')"
qs_wet=$(qs_job wet "$(mktemp -d)")
qs_list=$(cd "$qs" && git checkout -q wet && sh scripts/ci/checks-local.sh --list 'HEAD^1' HEAD 2>&1)
eq "every step on the list that runs side by side ran there, counted" "6 6" "$(printf '%s\n' "$qs_list" | grep -c '^side-by-side ') $(printf '%s\n' "$qs_wet" | grep -cE '^(Passed|Failed): ')"
eq "every check ran exactly once in the whole job, side by side or in its own step" "water=1 trellis=1 seed=1 gate=1 hose=1 scarecrow=1 compost=1 frost=1 rain=1 soil=1 shed=1 " "$(printf '%s\n' "$qs_wet" | tail -n 1)"
eq "a passing job ends zero" "job rc=0" "$(printf '%s\n' "$qs_wet" | grep '^job rc=')"
# A kept result that is missing, or cut off with no exit code, is never read as passed: the step runs its check.
qs_rt2=$(mktemp -d)
qs_lost=$(qs_job wet "$qs_rt2" 'k=$(qs_key "$RUNNER_TEMP" sh scripts/ci/water-check.sh "HEAD^1" "$sha"); mv "$k.rc" "$k.rc.aside"; k=$(qs_key "$RUNNER_TEMP" sh scripts/ci/seed-check.sh "HEAD^1"); : > "$k.rc"')
eq "a step whose kept result is missing or has no exit code runs its own check" "water=2 seed=2 job rc=0" "$(printf '%s\n' "$qs_lost" | tail -n 1 | tr ' ' '\n' | grep -E '^(water|seed)=' | tr '\n' ' ')$(printf '%s\n' "$qs_lost" | grep '^job rc=')"
qs_storm=$(qs_job storm "$(mktemp -d)")
eq "a check killed mid-run is kept as failed, and its own step fails" "1 job rc=1|failed at: Fail when the scarecrow falls over" "$(printf '%s\n' "$qs_storm" | grep -c '^Failed: Fail when the scarecrow falls over$') $(printf '%s\n' "$qs_storm" | grep '^job rc=')|$(printf '%s\n' "$qs_storm" | grep '^failed at: ')"
qs_local=$(cd "$qs" && git checkout -q wet && QS_COUNT=$(mktemp -d) GH_TOKEN=garden-token CHECKS_LOCAL_OFFLINE=1 sh scripts/ci/checks-local.sh 'HEAD^1' HEAD 2>&1)
eq "the push guard runs the same list: every step on it that may run here" "Quick checks passed: $(printf '%s\n' "$qs_list" | grep -vc '^not-run ') steps|0" "$(printf '%s\n' "$qs_local" | tail -n 1 | sed 's/ in [0-9]*s\.$//')|$(printf '%s\n' "$qs_list" | grep -c '^own-step Fail when the gate')"
# A dispatched run is this local list run inside CI, where a step marked "# In order:" installs packages: it waits for the others (#5589).
qs_ord=$(cd "$qs" && git checkout -q wet && QS_ORDER=1 GITHUB_ACTIONS=true QS_COUNT=$(mktemp -d) CHECKS_LOCAL_OFFLINE=1 sh scripts/ci/checks-local.sh 'HEAD^1' HEAD 2>&1)
eq "inside CI a step marked in order runs after the others have ended, and is counted with them" "0|$(printf '%s\n' "$qs_local" | tail -n 1 | sed 's/ in [0-9]*s\.$//')" "$(printf '%s\n' "$qs_ord" | grep -c 'The compost was turned')|$(printf '%s\n' "$qs_ord" | tail -n 1 | sed 's/ in [0-9]*s\.$//')"
eq "a step that sets a value before its check is never run here in part: it is named, not run without its setting" "1 1" "$(printf '%s\n' "$qs_list" | grep -c '^not-run Fail when the soil is too acid (its run block has commands only its own step runs)$') $(printf '%s\n' "$qs_local" | grep -c '^  - Fail when the soil is too acid (its run block has commands only its own step runs)$')"
qs_tpl=$(mkdir -p "$qs/tpl/.github/workflows" && cp "$root/templates/.github/workflows/ci.yml" "$qs/tpl/.github/workflows/" && cp -r "$qs/scripts" "$qs/tpl/" && cd "$qs/tpl" && git init -q -b main && git -c core.autocrlf=false add -A 2>/dev/null && git -c user.email=t@t -c user.name=t commit -qm t && sh scripts/ci/checks-local.sh --list HEAD HEAD 2>&1)
eq "the shipped workflow has the side-by-side step, and every one of its checks runs there" "1 0 yes" "$(grep -c 'checks-local.sh --ci' "$root/templates/.github/workflows/ci.yml") $(printf '%s\n' "$qs_tpl" | grep -c '^own-step ') $([ "$(printf '%s\n' "$qs_tpl" | grep -c '^side-by-side ')" -ge 8 ] && echo yes)"
eq "a setting the job sets and this step sets over leaves a step without its own to its own step" "own-step Fail when the gate is left open" "$(cd "$qs" && sed 's/^      BASE: HEAD^1$/      BASE: HEAD^1\n      GH_TOKEN: ${{ secrets.GARDEN_TOKEN }}/' .github/workflows/ci.yml > "$qs_rt/ci.jobenv" && cp .github/workflows/ci.yml "$qs_rt/ci.kept" && cp "$qs_rt/ci.jobenv" .github/workflows/ci.yml && sh scripts/ci/checks-local.sh --list 'HEAD^1' HEAD 2>&1 | grep 'gate is left open'; cp "$qs_rt/ci.kept" .github/workflows/ci.yml)"
eq "called again in the same repository, it says so and ends, never running its list twice" "rc=0 1" "$(cd "$qs" && CHECKS_LOCAL_RUNNING=$(git rev-parse --show-toplevel) sh scripts/ci/checks-local.sh --ci 'HEAD^1' HEAD > "$qs_rt/again.out" 2>&1; echo "rc=$?") $(grep -c 'already running here' "$qs_rt/again.out")"
# A checks-local.sh from before the side-by-side step (a project that kept its own edited copy while the sync
# carried the new step into its ci.yml) skips the step, since a GitHub expression is on its line; it never
# reads the step as one of its checks and starts itself. Run against a stand-in that only marks it was started.
if git -C "$root/.." cat-file -e 4d3a46ae2:scripts/ci/checks-local.sh 2>/dev/null; then
  qs_old=$(mktemp -d); git -C "$root/.." show 4d3a46ae2:scripts/ci/checks-local.sh > "$qs_old/checks-local-before.sh"
  qs_od=$(mktemp -d)
  (
    cd "$qs_od" && git init -q -b main && git config user.email t@t && git config user.name t && git config core.autocrlf false
    mkdir -p .github/workflows scripts/ci .scratch && cp "$qs"/scripts/ci/*.sh scripts/ci/ && cp "$qs/.github/workflows/ci.yml" .github/workflows/
    printf '#!/bin/sh\necho started >> "$QS_COUNT/self"\n' > scripts/ci/checks-local.sh
    printf '.scratch/\n' > .gitignore && printf 'tomatoes wet\n' > beds.txt && git add -A && git commit -q -m base && printf 'basil wet\n' >> beds.txt && git commit -qam wet
  ) >/dev/null 2>&1
  qs_oc=$(mktemp -d)
  qs_before=$(cd "$qs_od" && QS_COUNT="$qs_oc" CHECKS_LOCAL_OFFLINE=1 sh "$qs_old/checks-local-before.sh" 'HEAD^1' HEAD 2>&1)
  eq "the checks-local.sh before this change skips the side-by-side step and never starts itself" "0 1" "$(grep -c started "$qs_oc/self" 2>/dev/null || echo 0) $(printf '%s\n' "$qs_before" | grep -c 'Run the quick checks side by side (it needs GitHub')"
  (cd "$qs_od" && sed "s#run: CHECKS_DONE='\${{ runner.temp }}/checks-done' sh#run: sh#" .github/workflows/ci.yml > .scratch/ci.bare && cp .scratch/ci.bare .github/workflows/ci.yml) >/dev/null 2>&1
  (cd "$qs_od" && QS_COUNT="$qs_oc" CHECKS_LOCAL_OFFLINE=1 sh "$qs_old/checks-local-before.sh" 'HEAD^1' HEAD >/dev/null 2>&1)
  eq "and with no expression on that line it would have started itself (the case this guards)" "1" "$(grep -c started "$qs_oc/self" 2>/dev/null || echo 0)"
fi
eq "a change whose paths cannot be read fails to classify, never reads as touching nothing" "1" "$(cd "$qs" && sh scripts/ci/classify.sh no-such-commit HEAD >/dev/null 2>&1; echo $?)"
# Every step of the checks job that would run is run here or named under "Not run here", never dropped
# unseen: a node script of the project's runs; a command that is not a project script, a run block with
# none, and one with other commands beside its script, are named, so no step runs only in part; a step that
# runs only on failure is neither. A dispatched run fails on that list.
qs_nr=$(mktemp -d)
(
  cd "$qs_nr" && git init -q -b main && git config user.email t@t && git config user.name t && git config core.autocrlf false
  mkdir -p .github/workflows scripts/ci scripts/jobs && cp "$qs"/scripts/ci/*.sh "$qs"/scripts/ci/*.txt scripts/ci/
  printf 'import { appendFileSync } from "node:fs";\nappendFileSync(process.env.QS_COUNT + "/words", "x\\n");\n' > scripts/jobs/generate.mjs
  {
    printf 'name: CI\non: pull_request\njobs:\n  checks:\n    runs-on: RUNS_ON\n    steps:\n      - uses: actions/checkout@v4\n'
    printf '      - name: Fail when the beds are not watered\n        run: sh scripts/ci/check-log.sh sh scripts/ci/water-check.sh\n'
    printf '      - name: Fail when the plant words are out of date\n        run: node scripts/jobs/generate.mjs --check\n'
    printf '      - name: Fail when the planter does not type-check\n        run: npx tsc --noEmit -p packages/planter\n'
    printf '      - name: Fail when the seed trays are mislabelled\n        run: |\n          cd trays\n          ls\n'
    printf '      - name: Fail when the compost is not turned\n        run: |\n          cd compost\n          sh scripts/ci/water-check.sh\n'
    printf '      - name: Say what failed\n        if: failure()\n        run: npx garden-report\n'
  } > .github/workflows/ci.yml
  printf 'tomatoes wet\n' > beds.txt && git add -A && git commit -q -m base && printf 'basil wet\n' >> beds.txt && git commit -qam wet
) >/dev/null 2>&1
eq "the list names every step that would run: run here, in its own step, or not run here" "not-run Fail when the compost is not turned (its run block has commands only its own step runs);not-run Fail when the planter does not type-check (it runs something other than a project script that is here);not-run Fail when the seed trays are mislabelled (its run block has commands only its own step runs);own-step Fail when the plant words are out of date;side-by-side Fail when the beds are not watered;" "$(cd "$qs_nr" && sh scripts/ci/checks-local.sh --list 'HEAD^1' HEAD 2>&1 | sort | tr '\n' ';')"
qs_nc=$(mktemp -d)
qs_nrun=$(cd "$qs_nr" && QS_COUNT="$qs_nc" CHECKS_LOCAL_OFFLINE=1 sh scripts/ci/checks-local.sh 'HEAD^1' HEAD 2>&1)
eq "before a push and in a dispatched run, a project's node script runs and the steps that cannot are named" "words=1 3|Quick checks passed: 2 steps" "words=$(grep -c x "$qs_nc/words" 2>/dev/null) $(printf '%s\n' "$qs_nrun" | sed -n '/^Not run here:/,/^[^ ]/p' | grep -c '^  - Fail when the \(planter\|seed trays\|compost\)')|$(printf '%s\n' "$qs_nrun" | tail -n 1 | sed 's/ in [0-9]*s\.$//')"
if [ -f "$root/../.github/workflows/ci.yml" ] && [ -f "$root/../scripts/ci/checks-local.sh" ]; then
  # This repository's own checks job: a step missing from the list runs only after a failure. Listed against an empty base, so every class of change holds, whatever this change touched.
  qs_named=$(awk '/^  checks:/ { j = 1; next } j && /^  [A-Za-z_-]+:/ { j = 0 } !j { next }
    function f() { if (n != "" && !u && id != "quick" && id != "classes" && c !~ /failure\(\)/) print n; n = ""; u = 0; id = ""; c = "" }
    /^      - / { f() } /^        name: |^      - name: / { n = $0; sub(/^ *-? *name: /, "", n) } /^        uses: |^      - uses: / { u = 1 }
    /^        id: |^      - id: / { id = $0; sub(/^ *-? *id: /, "", id) } /^        if: / { c = $0 } END { f() }' "$root/../.github/workflows/ci.yml" | sort)
  qs_listed=$(cd "$root/.." && sh scripts/ci/checks-local.sh --list "$(git hash-object -t tree /dev/null)" HEAD 2>/dev/null | sed 's/^[a-z-]* //; s/ ([^()]*)$//' | sort)
  eq "every step of this repository's checks job is on the quick-check list, or runs only after a failure" "" "$(printf '%s\n' "$qs_named" | grep . | while IFS= read -r s; do printf '%s\n' "$qs_listed" | grep -qxF "$s" || printf '%s;' "$s"; done)"
fi
# One rule for whether a run holds its test parts: the classify job decides the matrix by it, and a check
# that leaves its work to a test part asks the same function.
(. "$root/templates/scripts/ci/lib.sh"; . "$root/templates/scripts/ci/gate-lib.sh"; . "$root/templates/scripts/ci/required-parts-lib.sh"
  qs_r=$(printf '!own-run core\n!parts core packages=npx tsc --noEmit -p packages/core\n')
  eq "a run holds its test parts when full or when a class is on the own-run line, and not otherwise" "yes yes no" "$(parts_run_decide yes docs "$qs_r") $(parts_run_decide no 'core docs' "$qs_r") $(parts_run_decide no docs "$qs_r")")
eq "the classify job, in this workflow and the shipped one, decides the test parts by that one rule" "1 1" "$(grep -c 'parts_run_decide "$full" "$classes"' "$root/templates/.github/workflows/ci.yml") $(if [ -f "$root/../.github/workflows/ci.yml" ]; then grep -c 'parts_run_decide "$full" "$classes"' "$root/../.github/workflows/ci.yml"; else echo 1; fi)"
# This repository's own: an added test block is always run alone, even when its test part runs in the same
# run; a package type-checked by a test part of the same run is not type-checked again in the checks job;
# and a change to the Mote's page code has one hard type-check in a run.
if [ -f "$root/../scripts/ci/suite-parts-check.sh" ] && [ -f "$root/../scripts/ci/pkg-typecheck.sh" ]; then
  eq "the package type-check asks the same rule" "1" "$(grep -q 'parts_run_decide "$full" ' "$root/../scripts/ci/pkg-typecheck.sh" && echo 1)"
  qs_sp=$(mktemp -d)
  (
    cd "$qs_sp" && git init -q -b main && git config user.email t@t && git config user.name t && git config core.autocrlf false
    mkdir -p plugin/tests && cp "$root/tests/parts-lib.sh" "$root/tests/suite-text.mjs" "$root/tests/suite-script.mjs" plugin/tests/
    printf '#!/bin/sh\n[ "$1" = --block ] && { : > "$(dirname "$0")/ran-alone"; exit 1; }\nsection '"'"'garden beds'"'"'\n:\n' > plugin/tests/run.sh
    printf 'beds garden beds\n' > plugin/tests/parts.txt
    printf '!own-run plugin\n!parts plugin beds=cd plugin && sh tests/run.sh --part beds\nplugin plugin/*\n' > classes-own.txt
    printf '.gitignore\nclasses-*.txt\nplugin/tests/ran-alone*\n' > .gitignore
    git add -A && git commit -q -m base
    printf "section 'new raised bed'\n:\n" >> plugin/tests/run.sh && printf 'beds new raised bed\n' >> plugin/tests/parts.txt && git commit -qam bed
  ) >/dev/null 2>&1
  qs_own=$(cd "$qs_sp" && HEAD_REF=batch-garden LABELS= SUITE_ROOT="$qs_sp/plugin" SUITE_TOP="$qs_sp" CLASSES_FILE="$qs_sp/classes-own.txt" sh "$root/../scripts/ci/suite-parts-check.sh" 'HEAD^1' 2>&1; echo "rc=$?")
  eq "an added block is run alone even when its test part runs in the same run, and its failure named" "rc=1 1 yes" "$(printf '%s\n' "$qs_own" | tail -n 1) $(printf '%s\n' "$qs_own" | grep -c '^  new raised bed$') $([ -f "$qs_sp/plugin/tests/ran-alone" ] && echo yes || echo no)"
  qs_pk=$(mktemp -d)
  (
    cd "$qs_pk" && git init -q -b main && git config user.email t@t && git config user.name t && git config core.autocrlf false
    mkdir -p scripts/ci packages/core && cp "$root/../scripts/ci/lib.sh" "$root/../scripts/ci/gate-lib.sh" "$root/../scripts/ci/required-parts-lib.sh" scripts/ci/ && printf '{}\n' > packages/core/tsconfig.json
    printf '!own-run core\n!parts core packages=npx tsc --noEmit -p packages/core && npx vitest run packages/core/test\ncore packages/core/*\n' > scripts/ci/classes.txt
    git add -A && git commit -q -m base && printf 'export const beds = 1\n' > packages/core/beds.ts && git add -A && git commit -q -m beds
  ) >/dev/null 2>&1
  qs_pkc() { (cd "$qs_pk" && HEAD_REF= LABELS= PKG_TYPECHECK_FORCE=1 sh "$root/../scripts/ci/pkg-typecheck.sh" 'HEAD^1' HEAD 2>&1; echo "rc=$?"); }
  eq "a package its test part type-checks in the same run is not type-checked again in the checks job" "1 0 rc=0" "$(qs_pkc | grep -c 'packages/core is type-checked by its test part in this same run') $(qs_pkc | grep -c 'could not be installed') $(qs_pkc | tail -n 1)"
  (cd "$qs_pk" && grep -v own-run scripts/ci/classes.txt > classes.tmp && cat classes.tmp > scripts/ci/classes.txt) >/dev/null 2>&1
  eq "with no test part of the run holding it, the checks job still type-checks it" "0 1" "$(qs_pkc | grep -c 'type-checked by its test part') $(qs_pkc | grep -c 'could not be installed')"
  qs_mo=$(mktemp -d)
  (
    cd "$qs_mo" && git init -q -b main && git config user.email t@t && git config user.name t && git config core.autocrlf false
    mkdir -p packages/web/src/mote && printf '{}\n' > packages/web/src/mote/tsconfig.json && git add -A && git commit -q -m base
    printf 'export const sprout = 1\n' > packages/web/src/mote/sprout.ts && git add -A && git commit -q -m sprout
  ) >/dev/null 2>&1
  qs_mtc() { (cd "$qs_mo" && GITHUB_ACTIONS=true sh "$root/../scripts/ci/mote-typecheck.sh" "$@" 2>&1; echo "rc=$?"); }
  eq "in CI, a Mote change with no workspace TypeScript to run fails, never passes unchecked" "rc=1 1" "$(qs_mtc 'HEAD^1' HEAD | tail -n 1) $(qs_mtc 'HEAD^1' HEAD | grep -c 'nothing else in this run checks it')"
  eq "the app job leaves a Mote change to that hard check, once a run" "rc=0 1" "$(qs_mtc --rest 'HEAD^1' HEAD | tail -n 1) $(qs_mtc --rest 'HEAD^1' HEAD | grep -c 'type-checked by the checks job in this same run')"
  eq "the app job checks the Mote itself when it cannot read what the change touched" "rc=1" "$(qs_mtc --rest no-such-commit HEAD | tail -n 1)"
  eq "the Mote's check runs in order in the checks job, since it may install the packages" "1" "$(awk '/name: Fail when the Mote/ { s = 1 } s && /# In order:/ { print; exit }' "$root/../.github/workflows/ci.yml" | grep -c .)"
fi
