section 'a failing job says what failed, and a failed check cancels the run'
. "$root/templates/scripts/ci/failure-lib.sh"
fr_fx="$root/tests/fixtures/failure"
fr_ci="$root/templates/.github/workflows/ci.yml"
eq "only the checks job cancels the run, through the API, never gh run cancel" "0 1 1" "$(grep -c 'gh run cancel' "$fr_ci") $(grep -c 'failure-report.sh cancel' "$fr_ci") $(grep -c 'actions/runs/\$GITHUB_RUN_ID/cancel' "$root/templates/scripts/ci/failure-report.sh")"
eq "a job cancelled after its own step failed is reported failed, not cancelled because of it" "1 0" "$(run_report "$(printf '11\tchecks\tcompleted\tcancelled\tgarden-1\tFail when STATUS.md is stale\n12\ttests (watering)\tcompleted\tcancelled\tgarden-2\t')" "" | grep -c '^### checks failed$') $(run_report "$(printf '11\tchecks\tcompleted\tcancelled\tgarden-1\tFail when STATUS.md is stale\n12\ttests (watering)\tcompleted\tcancelled\tgarden-2\t')" "" | grep -c '^- checks$')"
eq "and the one cancelled with no step failed is cancelled because of it" "1" "$(run_report "$(printf '11\tchecks\tcompleted\tcancelled\tgarden-1\tFail when STATUS.md is stale\n12\ttests (watering)\tcompleted\tcancelled\tgarden-2\t')" "" | grep -c '^- tests (watering)$')"
fr_stop=$(printf '11\tchecks\tcompleted\tcancelled\tgarden-1\t\n12\ttests (watering)\tcompleted\tcancelled\tgarden-2\t\n13\tclassify\tcompleted\tsuccess\tgarden-1\t')
fr_real=$(printf '11\tchecks\tcompleted\tcancelled\tgarden-1\tFail when STATUS.md is stale\n13\tclassify\tcompleted\tsuccess\tgarden-1\t')
eq "cancelled with no step failed is stopped, not failed; a step that failed first, or a failure, is failed; all green is none" "stopped failed failed none" "$(run_verdict "$fr_stop") $(run_verdict "$fr_real") $(run_verdict "$(printf '11\tapp\tcompleted\tfailure\tgarden-1\tBuild')") $(run_verdict "$(printf '13\tclassify\tcompleted\tsuccess\tgarden-1\t')")"
eq "the summary job words a stopped run as cancelled, not as a failed check" "1 1" "$(grep -c 'Cancelled, not failed' "$fr_ci") $(grep -c 'failure-report.sh verdict' "$fr_ci")"
eq "every job that can fail says what failed, the tests job with its part's log" "5 2" "$(grep -c 'run: sh scripts/ci/failure-report.sh job' "$fr_ci") $(grep -c 'failure-report.sh job "$RUNNER_TEMP/part.log"' "$fr_ci")"
eq "the report job names the failed job" "1" "$(grep -c 'run: sh scripts/ci/failure-report.sh run' "$fr_ci")"
. "$root/templates/scripts/pr-lib.sh"
eq "a size failure beside cancelled jobs reads as the file and its count, never as cancelled" "checks: a file grew past its size limit: packages/service/src/picture.ts, 703 of 400 lines" "$(pr_red_say checks 'Fail when a change grows a source file past its size limit' 'packages/service/src/picture.ts has 703 lines, over the limit of 400, and this change adds to it (it had 702). Split before you add: move one unit.')"
eq "a new file over its limit reads the same way" "checks: a file grew past its size limit: lib/beds.ts, 90 of 40 lines" "$(pr_red_say checks 'size' 'lib/beds.ts is new and has 90 lines, over the limit of 40. Split before you add.')"
eq "any other failed step is named with its line" "checks: Fail when STATUS.md is stale failed: STATUS.md is out of date" "$(pr_red_say checks 'Fail when STATUS.md is stale' 'STATUS.md is out of date')"
eq "pr-checks reads the annotations through REST only" "0 1" "$(grep -c '^[^#]*\(gh pr \|gh project\|graphql\)' "$root/templates/scripts/pr-checks.sh") $(grep -c 'check-runs/\$id/annotations' "$root/templates/scripts/pr-checks.sh")"
eq "pr-checks never calls the check-runs list a token without Checks access is refused" "0" "$(grep -c 'commits/[^ ]*check-runs' "$root/templates/scripts/pr-checks.sh")"
pc_dir=$(mktemp -d); mkdir -p "$pc_dir/bin"
cat > "$pc_dir/bin/gh" <<'GH'
#!/bin/sh
case "$*" in
  *pulls/*) echo abc123 ;;
  *check-runs/11/annotations*) [ -z "$NO_CHECKS" ] || { echo "HTTP 403" >&2; exit 1; }; printf 'checks failed at Fail when a change grows a source file past its size limit\tpackages/service/src/picture.ts has 703 lines, over the limit of 400, and this change adds to it (it had 702). Split before you add.\n' ;;
  *annotations*) ;;
  *actions/jobs/13*) echo 'Fail when STATUS.md is stale' ;;
  *actions/runs/900/jobs*) [ -z "$WAKE_ONLY" ] || { printf 'classify\tsuccess\t14\nCI passed\tsuccess\t15\nnotice\tcancelled\t16\n'; exit 0; }; printf 'checks\tcancelled\t11\ntests\tcancelled\t12\nCI passed\tfailure\t13\n' ;;
  *actions/runs\?head_sha*) echo 900 ;;
  *commits/*/check-runs*) echo 'gh: Resource not accessible by personal access token (HTTP 403)' >&2; exit 1 ;;
esac
GH
chmod +x "$pc_dir/bin/gh"
pc_out=$(cd "$pc_dir" && PATH="$pc_dir/bin:$PATH" sh "$root/templates/scripts/pr-checks.sh" 7 2>&1)
eq "a checks job cancelled with an error annotation reads as that failure, with the rule and file" "checks: a file grew past its size limit: packages/service/src/picture.ts, 703 of 400 lines" "$(printf '%s\n' "$pc_out" | grep '^checks: ')"
eq "and the rollup is red, with checks shown failed and a bare cancel still cancelled" "red 1 1" "$(printf '%s\n' "$pc_out" | tail -n 1) $(printf '%s\n' "$pc_out" | grep -c '^  checks  *failure$') $(printf '%s\n' "$pc_out" | grep -c '^  tests  *cancelled$')"
pc_out=$(cd "$pc_dir" && NO_CHECKS=1 PATH="$pc_dir/bin:$PATH" sh "$root/templates/scripts/pr-checks.sh" 7 2>&1)
eq "a token with no checks access still gets the run names, the failing step and a plain note" "1 1 red" "$(printf '%s\n' "$pc_out" | grep -c "^CI passed: .*can't read check-run annotations") $(printf '%s\n' "$pc_out" | grep -c '^  CI passed  *failure$') $(printf '%s\n' "$pc_out" | tail -n 1)"
pc_out=$(cd "$pc_dir" && WAKE_ONLY=1 PATH="$pc_dir/bin:$PATH" sh "$root/templates/scripts/pr-checks.sh" 7 2>&1); pc_rc=$?
eq "a green CI with a cancelled queue-wake job on the same commit reads green" "green" "$(printf '%s\n' "$pc_out" | tail -n 1)"
eq "the failing job finds itself by its runner" "102" "$(own_job "$(cat "$fr_fx/jobs-running.tsv")" garden-2 | cut -f1)"
fr_lines=$(tail -n 3 "$fr_fx/part.txt")
fr_sum=$(failure_summary 'tests (watering)' 'Run the watering part' "$fr_lines")
eq "its summary names the job, the step and the test's last lines" "1 1 1" "$(printf '%s\n' "$fr_sum" | grep -c '^### tests (watering) failed$') $(printf '%s\n' "$fr_sum" | grep -c '^The step that failed: Run the watering part$') $(printf '%s\n' "$fr_sum" | grep -c 'got:      0 litres')"
eq "its annotation is one workflow command, the lines escaped" "::error title=tests (watering) failed at Run the watering part::FAIL  the morning round waters the herbs%0A  expected: 2 litres%0A  got:      0 litres (50%25 of the tank)" "$(failure_annotation 'tests (watering)' 'Run the watering part' "$fr_lines")"
eq "without a log it points at the job log" "1" "$(failure_summary checks 'Fail when STATUS.md is stale' '' | grep -c 'the job log has the details')"
fr_rep=$(run_report "$(cat "$fr_fx/jobs-one-part-failed.tsv")" "$(printf 'tests (watering)\tFAIL  the morning round waters the herbs%%0A  got:      0 litres')")
eq "a run where one part fails reports that part failed and the others cancelled" "1 1 1 1 1 0" "$(printf '%s\n' "$fr_rep" | grep -c '^### tests (watering) failed$') $(printf '%s\n' "$fr_rep" | grep -c 'The step that failed: Run the watering part') $(printf '%s\n' "$fr_rep" | grep -c 'waters the herbs%0A  got') $(printf '%s\n' "$fr_rep" | grep -c '^- tests (beds)$') $(printf '%s\n' "$fr_rep" | grep -c '^- tests (sensors)$') $(printf '%s\n' "$fr_rep" | grep -c 'app')"
eq "a green run reports no failure" "No job failed." "$(run_report "$(printf '101\tchecks\tcompleted\tsuccess\tgarden-1\t')" '')"

