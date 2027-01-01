section 'a part red with no failing test says why, and a red the next run clears is recorded as a flake'
. "$root/templates/scripts/ci/run-lib.sh"
. "$root/templates/scripts/ci/failure-lib.sh"
. "$root/templates/scripts/ci/gate-lib.sh"
. "$root/templates/scripts/ci/flake-lib.sh"
# The case from Maya's rooftop-garden app's own checks: a suite that finished green and was then ended from outside.
nf_killed=$(printf 'ok    the beds are watered\nok    no process started by this suite is still running\n\n1049 passed, 0 failed\n')
eq "a part whose tests all passed and was then stopped from outside says so in one line" "1" "$(failure_lines "$nf_killed" "$(printf '%s\n' "$nf_killed" | tail -n 3)" | grep -c '^No test failed: all 1049 passed, and the part.s shell was then stopped from outside')"
eq "that line leads the last lines" "No test failed" "$(failure_lines "$nf_killed" "x" | head -n 1 | cut -c1-14)"
nf_code=$(printf 'Part shell-5: x\nPart shell-5 ended with exit code 137: it was killed from outside (exit 137).\n')
eq "a part that names its exit code is read by it" "No test failed: the part ended because it was killed from outside (exit 137)." "$(no_failing_test_say "$nf_code")"
eq "an exit code is said in words" "it ran out of its time bound (exit 124)|the shell crashed (exit 139)|it ended with exit 5" "$(exit_words 124)|$(exit_words 139)|$(exit_words 5)"
eq "a part with a failing test names the test and no other cause" "0" "$(failure_lines "$(printf 'FAIL  watering.test.ts > waters the north bed\n1 passed, 1 failed\n')" "x" | grep -c 'No test failed')"
eq "a part that ended with a test failure (exit 1) and names no test says nothing of the kind" "" "$(no_failing_test_say "$(printf 'Part shell-5 ended with exit code 1: a test failed (exit 1).\n')")"
nf_dir=$(mktemp -d)
cp "$root/templates/scripts/ci/test-parts.sh" "$root/templates/scripts/ci/lib.sh" "$root/templates/scripts/ci/reach-lib.sh" "$root/templates/scripts/ci/failure-lib.sh" "$root/templates/scripts/ci/run-lib.sh" "$nf_dir/"
printf '!parts all water=exit 137\n' > "$nf_dir/classes.txt"
nf_run=$(sh "$nf_dir/test-parts.sh" run water 2>&1); nf_rc=$?
eq "test-parts.sh run ends with the part's own exit code" "137" "$nf_rc"
eq "and says why in one line" "1" "$(printf '%s\n' "$nf_run" | grep -c '^Part water ended with exit code 137: it was killed from outside (exit 137)\.$')"
# The flake: the very next run on main cleared the red with no fix.
fk_red=$(red_note test abc1234 https://github.com/maya/rooftop-garden/actions/runs/101 no "watering.test.ts > waters the north bed")
eq "a red note names each failed test on a line of its own" "Failed test: watering.test.ts > waters the north bed" "$(printf '%s\n' "$fk_red" | grep '^Failed test:')"
eq "a red note with no test names is as it was" "1" "$(red_note test abc1234 https://x/actions/runs/1 no "" | grep -c 'Fix it before merging')"
eq "one red run and a green one after it is a flake" "yes" "$(flake_decision "$fk_red")"
eq "two red runs are not (a fix was tried or it stayed red)" "no" "$(flake_decision "$(printf '%s\n%s\n' "$fk_red" "$(red_note test def5678 https://github.com/maya/rooftop-garden/actions/runs/102 no x)")")"
fk_note=$(flake_note "$fk_red" https://github.com/maya/rooftop-garden/actions/runs/103)
eq "the flake note says the very next run cleared it, and names the test" "1 1" "$(printf '%s\n' "$fk_note" | grep -c '^Flake: main went green on the very next run') $(printf '%s\n' "$fk_note" | grep -c '^Flaky test: watering.test.ts > waters the north bed$')"
eq "an issue already holding a flake note is not noted twice" "no" "$(flake_decision "$(printf '%s\n%s\n' "$fk_red" "$fk_note")")"
eq "a flake whose run kept no test name says so" "1" "$(flake_note "x" https://x/actions/runs/1 | grep -c '^Flaky test: not named')"
eq "the audit lists a test that flaked more than once in a week, and not one that flaked once" "watering.test.ts > waters the north bed flaked 2 times in the last week" "$(flaky_report "$(printf '%s\n%s\n%s\n' "$fk_note" "$fk_note" "Flaky test: harvest.test.ts > logs a harvest")")"
eq "report-green records the flake before it closes the issue, through the one script" "1 1 1" "$(grep -c 'report-flake.sh' "$root/templates/.github/workflows/ci.yml") $(awk '/report-flake.sh/ { a = NR } /report-green.sh/ { b = NR } END { print (a > 0 && a < b) ? 1 : 0 }' "$root/templates/.github/workflows/ci.yml") $(grep -c 'sh scripts/ci/report-green.sh' "$root/templates/.github/workflows/ci.yml")"
eq "the nightly audit runs the flaky-test check" "2" "$(grep -c 'flaky-audit.sh' "$root/templates/scripts/ci/nightly-audit.sh")"
eq "the red report reads the failed tests from the run's annotations" "2" "$(grep -c "annotations" "$root/templates/scripts/ci/report-red.sh")"
# #3117: "for n in $(gh issue list ...); do gh issue close ...; done" once hid
# a transient network error from the list call inside a step that still
# reported green, leaving a red-main issue open with no comment for over an
# hour. report-green.sh reads with REST, retries a failed list, and never
# silently does nothing: a read that fails three times fails the step.
rg_stub=$(mktemp -d); mkdir -p "$rg_stub/bin"
cat > "$rg_stub/bin/gh" <<'RGGH'
#!/bin/sh
printf '%s\n' "$*" >> "$AP_DIR/calls"
case "$*" in
  *"issues?labels=ci-red"*) printf '%s\n' "${RG_OPEN:-}" ;;
  *"issues/42/comments?per_page"*) printf '%s' "${RG_BODY:-}" ;;
  *"issues/42 --jq"*) printf '%s' "${RG_BODY:-}" ;;
  *) exit 0 ;;
esac
RGGH
chmod +x "$rg_stub/bin/gh"
: > "$rg_stub/calls"
rg_out=$(AP_DIR="$rg_stub" RG_OPEN=42 RG_BODY="Main's check on cafed00d was red" PATH="$rg_stub/bin:$PATH" GH_REPO=maya/rooftop sh "$root/../scripts/ci/report-green.sh" 900 cafed00d 2>&1)
eq "a green run closes the open red-main issue and names the same commit passing" "yes yes" "$(printf '%s' "$rg_out" | grep -q 'closed #42' && echo yes) $(grep -q 'state=closed' "$rg_stub/calls" && echo yes)"
rg_note=$(grep 'issues/42/comments -f body=' "$rg_stub/calls" | head -n 1)
eq "the closing note says the same commit passed, since the issue named it" "1" "$(printf '%s' "$rg_note" | grep -c 'the same commit passed')"
rm -rf "$rg_stub"
rg2_stub=$(mktemp -d); mkdir -p "$rg2_stub/bin"
cat > "$rg2_stub/bin/gh" <<'RG2GH'
#!/bin/sh
case "$*" in
  *"issues?labels=ci-red"*) echo "network error" >&2; exit 1 ;;
esac
RG2GH
chmod +x "$rg2_stub/bin/gh"
rg2_out=$(PATH="$rg2_stub/bin:$PATH" GH_REPO=maya/rooftop sh "$root/../scripts/ci/report-green.sh" 901 cafed00d 2>&1); rg2_rc=$?
eq "a read that keeps failing fails the step, rather than silently closing nothing" "1 yes" "$rg2_rc $(printf '%s' "$rg2_out" | grep -q 'after three tries' && echo yes)"
rm -rf "$rg2_stub"
# sipnship#3139: main's second attempt went green, report-green.sh found the
# open issue, but a one-off network failure on the PATCH close alone (no
# retry there) left it open with every machine free until a person closed it
# by hand. The close, and the comment after it, now retry the same way the
# list read above does. One test per order of attempts: the close succeeding
# on its first try, and succeeding only on a second try after one failure.
rg3_stub=$(mktemp -d); mkdir -p "$rg3_stub/bin"
cat > "$rg3_stub/bin/gh" <<'RG3GH'
#!/bin/sh
printf '%s\n' "$*" >> "$AP_DIR/calls"
case "$*" in
  *"issues?labels=ci-red"*) printf '%s\n' "${RG_OPEN:-}" ;;
  *"issues/42/comments?per_page"*) printf '%s' "${RG_BODY:-}" ;;
  *"issues/42 --jq"*) printf '%s' "${RG_BODY:-}" ;;
  *"-X PATCH"*"issues/42"*)
    rg3_n=$(cat "$AP_DIR/patch-tries" 2>/dev/null || echo 0); rg3_n=$((rg3_n + 1))
    echo "$rg3_n" > "$AP_DIR/patch-tries"
    [ "$rg3_n" -ge 2 ] || { echo "network error" >&2; exit 1; }
    exit 0 ;;
  *) exit 0 ;;
esac
RG3GH
chmod +x "$rg3_stub/bin/gh"
: > "$rg3_stub/calls"
rg3_out=$(AP_DIR="$rg3_stub" RG_OPEN=42 RG_BODY="Main's check on cafed00d was red" PATH="$rg3_stub/bin:$PATH" GH_REPO=maya/rooftop sh "$root/../scripts/ci/report-green.sh" 902 cafed00d 2>&1)
eq "a close that fails on its first attempt still closes on its second attempt, and still names the same commit" "yes 2 1" "$(printf '%s' "$rg3_out" | grep -q 'closed #42' && echo yes) $(cat "$rg3_stub/patch-tries") $(grep -c 'issues/42/comments -f body=.*the same commit passed' "$rg3_stub/calls")"
rm -rf "$rg3_stub"
rg4_stub=$(mktemp -d); mkdir -p "$rg4_stub/bin"
cat > "$rg4_stub/bin/gh" <<'RG4GH'
#!/bin/sh
case "$*" in
  *"issues?labels=ci-red"*) printf '%s\n' "${RG_OPEN:-}" ;;
  *"issues/42/comments?per_page"*) printf '%s' "${RG_BODY:-}" ;;
  *"issues/42 --jq"*) printf '%s' "${RG_BODY:-}" ;;
  *"-X PATCH"*"issues/42"*) echo "network error" >&2; exit 1 ;;
  *) exit 0 ;;
esac
RG4GH
chmod +x "$rg4_stub/bin/gh"
rg4_out=$(RG_OPEN=42 RG_BODY="Main's check on cafed00d was red" PATH="$rg4_stub/bin:$PATH" GH_REPO=maya/rooftop sh "$root/../scripts/ci/report-green.sh" 903 cafed00d 2>&1)
eq "a close that keeps failing says so plainly, rather than a green main looking red with nothing said" "yes" "$(printf '%s' "$rg4_out" | grep -q 'Could not close #42 after three tries' && echo yes)"
rm -rf "$rg4_stub"
# The reproduction sipnship#3139 asked for: a run of main fails (report-red.sh
# opens the red-main issue), and its second attempt passes (report-green.sh
# closes the same issue, naming the same commit). One fake gh, stateful
# across both scripts, stands in for GitHub.
rgl_stub=$(mktemp -d); mkdir -p "$rgl_stub/bin"
cat > "$rgl_stub/bin/gh" <<'RGLGH'
#!/bin/sh
printf '%s\n' "$*" >> "$AP_DIR/calls"
case "$*" in
  *"-X POST repos/{owner}/{repo}/issues -f title="*)
    for rgl_a in "$@"; do case "$rgl_a" in body=@*) cat "${rgl_a#body=@}" > "$AP_DIR/issue_body" ;; esac; done
    printf 'open\n' > "$AP_DIR/issue_state"
    printf '55\n' > "$AP_DIR/issue_number"
    echo 55
    exit 0 ;;
esac
case "$*" in
  *"head_sha="*"per_page=10"*) printf 'false' ;;
  *"actions/runs/"*"/jobs"*) : ;;
  *"issues?labels=ci-red&state=open&per_page=1 "*|*"issues?labels=ci-red&state=open&per_page=20"*)
    [ "$(cat "$AP_DIR/issue_state" 2>/dev/null)" = open ] && cat "$AP_DIR/issue_number" ;;
  *"issues/55 --jq"*) cat "$AP_DIR/issue_body" 2>/dev/null ;;
  *"issues/55/comments?per_page"*) cat "$AP_DIR/issue_comments" 2>/dev/null ;;
  *"-X PATCH"*"issues/55"*) printf 'closed\n' > "$AP_DIR/issue_state" ;;
  *"issues/55/comments -f body="*) : ;;
  *) : ;;
esac
exit 0
RGLGH
chmod +x "$rgl_stub/bin/gh"
: > "$rgl_stub/calls"
AP_DIR="$rgl_stub" RED_NO_AGAIN=1 PATH="$rgl_stub/bin:$PATH" GITHUB_REF=refs/heads/main GH_REPO=maya/rooftop sh "$root/../scripts/ci/report-red.sh" result success success failure 501 feed1234 >/dev/null 2>&1
eq "a run of main that fails opens the red-main issue, naming the commit and the run" "open yes" "$(cat "$rgl_stub/issue_state") $(grep -qF 'feed1234' "$rgl_stub/issue_body" && grep -qF 'actions/runs/501' "$rgl_stub/issue_body" && echo yes)"
rgl_green=$(AP_DIR="$rgl_stub" PATH="$rgl_stub/bin:$PATH" GH_REPO=maya/rooftop sh "$root/../scripts/ci/report-green.sh" 501 feed1234 2>&1)
eq "its second attempt passing closes the same issue, naming the same commit passed on a second try" "closed yes" "$(cat "$rgl_stub/issue_state") $(printf '%s' "$rgl_green" | grep -qF 'closed #55' && echo yes)"
eq "the closing comment says the same commit passed, not just that main is green" "1" "$(grep -c 'issues/55/comments -f body=.*was reported red, and the same commit passed' "$rgl_stub/calls")"
rm -rf "$rgl_stub"
eq "the plugin's template copy of report-green.sh matches the project's" "same" "$(cmp -s "$root/templates/scripts/ci/report-green.sh" "$root/../scripts/ci/report-green.sh" && echo same || echo differ)"
block_end
