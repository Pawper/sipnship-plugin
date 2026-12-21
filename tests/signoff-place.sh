# The last check of a change has a place of its own where ci.yml gives it one (spec 009, "A place for the last
# step"). Maya's rooftop-garden app has two build machines and one runner registered with the single mark
# "signoff". Sourced by the test-parts block; every case that runs the queue's code runs it under set -e, in a
# checkout of its own, with stand-ins for gh that record each call and can be made to fail.
so_ci="$root/templates/scripts/ci"
so_lib="$so_ci/signoff-lib.sh"
. "$so_lib"
so_dir=$(mktemp -d)
mkdir -p "$so_dir/.github/workflows" "$so_dir/q"
cat > "$so_dir/.github/workflows/ci.yml" <<'SOCI'
jobs:
  checks:
    runs-on: ${{ fromJSON(vars.CI_KEEP_RUNNER == 'on' && '["self-hosted","windows","pr"]' || '["self-hosted","windows"]') }}
  ci-passed:
    name: CI passed
    runs-on: ${{ fromJSON(vars.CI_SIGNOFF_RUNNER == 'on' && '["signoff"]' || '["self-hosted","windows"]') }}
SOCI
# The stand-ins read what GitHub answers from files in the checkout, and write every call to "calls".
cat > "$so_dir/stubs.sh" <<'SOSTUB'
so_calls=./calls
say() { printf 'say %s\n' "$1" >> "$so_calls"; }
set_repo_var() { printf 'set %s %s\n' "$1" "$2" >> "$so_calls"; [ ! -f ./refuse ]; }
gh_write() {
  printf 'gh_write %s\n' "$*" >> "$so_calls"
  case "$*" in
    *variables/CI_SIGNOFF_RUNNER*) [ -f ./var ] || return 1; cat ./var ;;
    *variables/CI_KEEP_RUNNER*) echo off ;;
    *actions/runners\?*) cat ./runners.tsv 2>/dev/null ;;
    *) : ;;
  esac
}
gh() {
  printf 'gh %s\n' "$*" >> "$so_calls"
  [ ! -f ./ghfail ] || return 1
  case "$*" in *"-X POST"*/rerun*) [ ! -f ./postfail ] || return 1 ;; esac
  case "$*" in
    *workflows/ci.yml/runs*) cat ./runs.tsv 2>/dev/null ;;
    *pulls\?state=open*) cat ./open.tsv 2>/dev/null ;;
    *actions/runners*) cat ./runners.tsv 2>/dev/null ;;
    *matching-refs/queue/paused-*) cat ./paused 2>/dev/null ;;
    */force-cancel*) [ ! -f ./ends ] || { echo completed > ./runstatus; sed 's/\tCI passed\tqueued\t\t/\tCI passed\tcompleted\tcancelled\t/' ./jobs.tsv > ./jobs.new && mv ./jobs.new ./jobs.tsv; } ;;
    *actions/runs/*/jobs*) cat ./jobs.tsv 2>/dev/null ;;
    *actions/runs/[0-9]*) cat ./runstatus 2>/dev/null ;;
    *) : ;;
  esac
}
SOSTUB
# so_case FILES... -- COMMANDS: a fresh case: the named answer files written from the so_* variables, then COMMANDS
# run under set -e with the stand-ins and the shipped helpers; prints the calls made and "exit N".
so_set() { printf '%s\n' "$2" > "$so_dir/$1"; }
so_fresh() { for so_f in calls var runners.tsv runs.tsv open.tsv jobs.tsv refuse ghfail postfail seen ends runstatus paused diag out; do [ ! -f "$so_dir/$so_f" ] || mv "$so_dir/$so_f" "$so_dir/q/$so_f.$$.$(date +%s%N 2>/dev/null || date +%s)"; done; : > "$so_dir/calls"; }
so_run() {
  (cd "$so_dir" && SIGNOFF_SEEN_FILE="$so_dir/seen" SIGNOFF_RESTART_SECONDS=0 sh -ec ". ./stubs.sh; . '$so_lib'; $1" >/dev/null 2>&1; echo "exit $?" >> "$so_dir/calls")
  cat "$so_dir/calls"
}
so_place_on=$(printf '1\tgarden-1\tonline\tself-hosted,windows,pr\tfalse\n2\tgarden-2\tonline\tself-hosted,windows,pr\tfalse\n9\tgarden-signoff\tonline\tsignoff\tfalse')
so_place_off=$(printf '1\tgarden-1\tonline\tself-hosted,windows,pr\tfalse\n2\tgarden-2\tonline\tself-hosted,windows,pr\tfalse\n9\tgarden-signoff\toffline\tsignoff\tfalse')

# 1. The marks have one home, the sign-off job's own line, and the switch asks for exactly those.
eq "the marks are read from the sign-off job's own line, and a workflow that names no place has none" "signoff|" \
  "$(signoff_marks "$so_dir/.github/workflows/ci.yml")|$(signoff_marks "$root/templates/.github/workflows/ci.yml")"
so_two="$so_dir/q/two.yml"; sed 's/\[\"signoff\"\]/["signoff","fast"]/' "$so_dir/.github/workflows/ci.yml" > "$so_two"
eq "with two marks named, a runner carrying only one never turns the switch on; one carrying both does" "signoff,fast||on" \
  "$(signoff_marks "$so_two")|$(signoff_runner_var "$so_place_on" off "$(signoff_marks "$so_two")")|$(signoff_runner_var "$(printf '9\tgarden-signoff\tonline\tsignoff,fast')" off "$(signoff_marks "$so_two")")"
eq "a runner registered as the guide says, with the one mark and no default ones, turns it on; build machines alone never do" "on|off" \
  "$(signoff_runner_var "$so_place_on" off signoff)|$(signoff_runner_var "$(printf '1\tgarden-1\tonline\tself-hosted,windows,pr')" on signoff)"
if [ -f "$root/../.github/workflows/ci.yml" ]; then
  eq "this project's sign-off job asks for the one mark alone while the switch is on, and any machine otherwise" "signoff|1" \
    "$(signoff_marks "$root/../.github/workflows/ci.yml")|$(awk '$0 == "  ci-passed:" {f=1; next} /^  [a-z-]*:$/ {f=0} f && /^    runs-on:/' "$root/../.github/workflows/ci.yml" | grep -c "vars.CI_SIGNOFF_RUNNER == 'on' && '\[\"signoff\"\]' || '\[\"self-hosted\",\"windows\"\]'")"
fi

# 2. The helpers ship with the queue, and a queue without them keeps working.
eq "the helpers are listed with the queue's own files" "queue" "$(awk '/^feature / { f = $2 } $0 == "scripts/ci/signoff-lib.sh" { print f }' "$root/templates/OWNED.txt")"
so_bare="$so_dir/q/bare"; mkdir -p "$so_bare"; cp -R "$so_ci/." "$so_bare/"; mv "$so_bare/signoff-lib.sh" "$so_bare/signoff-lib.sh.aside"
eq "a checkout without them still loads the queue under set -e, with no place and every runner a build machine" "garden-1 ok" \
  "$(cd "$so_dir" && sh -ec "here='$so_bare'; . '$so_bare/batch-lib.sh'; signoff_runner_keep yes x; printf '%s ' \"\$(signoff_build_runners garden-1)\"; echo ok" 2>&1)"
eq "and there a runner list with carriage returns is handed on without them, as the helpers do" "0" \
  "$(cd "$so_dir" && sh -ec "here='$so_bare'; . '$so_bare/batch-lib.sh'; cr=\$(printf '\r.'); cr=\${cr%.}; signoff_build_runners \"1\${cr}\" | od -c | grep -c '\\\\r' || true" 2>&1)"

# 3 and 9. The queue's own wiring: on, off, a refused write said once, a failed read leaving it alone.
so_fresh; so_set runners.tsv "$so_place_on"
eq "the place online and the switch never made: the queue turns it on and says so" "set CI_SIGNOFF_RUNNER on|1|exit 0" \
  "$(so_run 'signoff_runner_keep yes "$(cat runners.tsv)"' | grep -E '^set|^exit' | sed -n '1p' | tr -d '\n')|$(grep -c 'say runners: the sign-off place is on.' "$so_dir/calls")|$(tail -n 1 "$so_dir/calls")"
so_fresh; so_set runners.tsv "$so_place_off"; so_set var on
eq "the place gone offline with the switch on: the queue turns it off" "set CI_SIGNOFF_RUNNER off" "$(so_run 'signoff_runner_keep yes "$(cat runners.tsv)"' | grep '^set')"
so_fresh; so_set runners.tsv "$so_place_on"; so_set refuse yes
eq "a refused write, two rounds of one drain: tried each round, said once, and the drain goes on" "2|1|exit 0" \
  "$(so_run 'signoff_runner_keep yes "$(cat runners.tsv)"; signoff_runner_keep yes "$(cat runners.tsv)"' | grep -c '^set CI_SIGNOFF_RUNNER on')|$(grep -c 'should be on' "$so_dir/calls")|$(tail -n 1 "$so_dir/calls")"
so_fresh; so_set runners.tsv "$so_place_off"; so_set var on
eq "a failed read of the runners leaves the switch as it was, with no call" "exit 0" "$(so_run 'signoff_runner_keep no ""')"
so_fresh
eq "a project whose workflow names no place: no call at all" "exit 0" "$(cd "$so_dir/q" && mkdir -p .github/workflows && cp "$root/templates/.github/workflows/ci.yml" .github/workflows/ && cp ../stubs.sh . && SIGNOFF_SEEN_FILE="$so_dir/seen" sh -ec ". ./stubs.sh; . '$so_lib'; signoff_runner_keep yes x" >/dev/null 2>&1; echo "exit $?"; cat calls 2>/dev/null)"

# The queue's real runner_labels_keep, so the order of its lines is what is tested.
so_keep() {
  (cd "$so_dir" && HOME="$so_dir/q" SIGNOFF_SEEN_FILE="$so_dir/seen" sh -ec "tab=\$(printf '\t'); flaky_dir='$so_dir/q'; log_file='$so_dir/q/log'; gh_err=/dev/null; here='$so_ci'; . '$so_ci/batch-lib.sh'; . ./stubs.sh; . '$so_ci/queue/runs.sh'; runner_labels_keep" >/dev/null 2>&1; echo "exit $?" >> "$so_dir/calls")
  cat "$so_dir/calls"
}
so_fresh; so_set var on; : > "$so_dir/runners.tsv"
eq "no runner registered at all: the queue still turns the switch off before it returns" "set CI_SIGNOFF_RUNNER off|exit 0" "$(so_keep | grep -E '^set CI_SIGNOFF|^exit' | tr '\n' '|' | sed 's/|$//')"

# 5. The place is no build machine: never counted online, never kept for landing.
so_fresh; so_set var on; so_set runners.tsv "$so_place_on"
so_out=$(so_keep)
eq "with two build machines and the place online, one build machine is kept and the place is never labelled" "1|0|exit 0" \
  "$(printf '%s\n' "$so_out" | grep -c 'actions/runners/1/labels/pr')|$(printf '%s\n' "$so_out" | grep -c 'actions/runners/9/')|$(printf '%s\n' "$so_out" | tail -n 1)"
eq "the place is left out of the build machines, and every runner is one where the workflow names no place" "1 2|1 2 9" \
  "$(signoff_build_runners "$so_place_on" signoff | cut -f1 | tr '\n' ' ' | sed 's/ $//')|$(signoff_build_runners "$so_place_on" "" | cut -f1 | tr '\n' ' ' | sed 's/ $//')"

# The queue's real readers of the machines, the place idle and every build machine busy, then offline.
so_count() {
  (cd "$so_dir" && HOME="$so_dir/q" sh -ec "tab=\$(printf '\t'); flaky_dir='$so_dir/q'; gh_err=/dev/null; here='$so_ci'; . '$so_ci/batch-lib.sh'; . ./stubs.sh; . '$so_ci/queue/runs.sh'; . '$so_ci/queue/rush-levels.sh'
    printf '%s|%s|%s|%s|' \"\$(idle_runner_count)\" \"\$(online_runners)\" \"\$(idle_runners)\" \"\$(rush_machine_free)\"" 2>/dev/null; echo "exit $?")
}
so_fresh; so_set runners.tsv "$(printf '1\tgarden-1\tonline\tself-hosted,windows,pr\ttrue\n2\tgarden-2\tonline\tself-hosted,windows\ttrue\n9\tgarden-signoff\tonline\tsignoff\tfalse')"
eq "every build machine busy and the place idle: no machine is free, two are online, and the queue never reads an outage" "0|2|no||exit 0" "$(so_count)"
so_fresh; so_set runners.tsv "$(printf '1\tgarden-1\toffline\tself-hosted,windows,pr\tfalse\n2\tgarden-2\toffline\tself-hosted,windows\tfalse\n9\tgarden-signoff\tonline\tsignoff\tfalse')"
eq "every build machine offline and the place online: none online, so the queue's stop for no machine still fires" "0|0|no||exit 0" "$(so_count)"
so_fresh; so_set ghfail yes
eq "the machines unread: unknown, never a count, and nothing ends" "0|unknown|unknown||exit 0" "$(so_count)"
so_fresh; so_set runners.tsv "$(printf '1\tgarden-1\tonline\tself-hosted,windows,pr\ttrue\n9\tgarden-signoff\tonline\tsignoff\tfalse')"
eq "a project whose workflow names no place counts every runner, as before: two online, one busy, one free" "2 1 1" \
  "$(cd "$so_dir/q" && mkdir -p .github/workflows && cp "$root/templates/.github/workflows/ci.yml" .github/workflows/ && cp ../stubs.sh ../runners.tsv . && sh -ec "here='$so_ci'; . '$so_ci/batch-lib.sh'; . ./stubs.sh; build_runner_counts | tr '\t' ' '" 2>/dev/null)"
so_list="$(printf 'garden-1\tonline\ttrue\tself-hosted,windows\ngarden-signoff\tonline\tfalse\tsignoff')"
eq "the machine helpers and the audit read the same filter, labels fourth: the place is left out" "garden-1" "$(signoff_build_runners "$so_list" signoff | cut -f1)"
eq "the runner watch, the runner doctor and both copies of the audit count through it" "1 1 2 2" \
  "$(grep -c 'signoff_build_runners "$listed"' "$so_ci/runner-watch.sh") $(grep -c 'signoff_build_runners "$runners"' "$so_ci/runner-doctor.sh") $(grep -c 'build_only "$(GH_TOKEN' "$root/templates/scripts/ci/nightly-audit-runners.sh") $(if [ -f "$root/../scripts/ci/nightly-audit-runners.sh" ]; then grep -c 'build_only "$(GH_TOKEN' "$root/../scripts/ci/nightly-audit-runners.sh"; else echo 2; fi)"

# 3. A sign-off left waiting for a place that has gone is started again on an ordinary machine.
eq "a queued sign-off asking for the place is stopped; one stopped before any machine took it is started again" "cancel|rerun 702|" \
  "$(signoff_stranded_act "$(printf '701\ttests\tcompleted\tsuccess\tself-hosted,windows\tgarden-1\n70\tCI passed\tqueued\t\tsignoff\t')" signoff in_progress)|$(signoff_stranded_act "$(printf '702\tCI passed\tcompleted\tcancelled\tsignoff\t')" signoff completed)|$(signoff_stranded_act "$(printf '703\tCI passed\tcompleted\tcancelled\tself-hosted,windows\t')" signoff completed)"
so_rescue_setup() {
  so_fresh; so_set runners.tsv "$so_place_off"; so_set open.tsv "$(printf 'beds-reminders\taaa')"
  so_set runs.tsv "$(printf '71\t%s\t%s\tbeds-reminders\taaa' "$1" "$2")"; so_set jobs.tsv "$3"
}
so_rescue_setup in_progress none "$(printf '70\tCI passed\tqueued\t\tsignoff\t')"; so_set var on
eq "the place gone with a sign-off queued for it: its run is stopped, said in the log, under set -e" "1|1|exit 0" \
  "$(so_run 'signoff_runner_keep yes "$(cat runners.tsv)"' | grep -c 'actions/runs/71/force-cancel')|$(grep -c 'say runners: a sign-off on beds-reminders waited' "$so_dir/calls")|$(tail -n 1 "$so_dir/calls")"
so_rescue_setup completed cancelled "$(printf '702\tCI passed\tcompleted\tcancelled\tsignoff\t')"; so_set var off; so_set seen "$(date +%s)"
eq "once the run has ended and the switch is off, its sign-off alone is started again, which takes an ordinary machine" "1|0" \
  "$(so_run 'signoff_runner_keep yes "$(cat runners.tsv)"' | grep -c 'actions/jobs/702/rerun')|$(grep -c 'force-cancel' "$so_dir/calls")"
so_rescue_setup completed cancelled "$(printf '702\tCI passed\tcompleted\tcancelled\tsignoff\t')"; so_set var on; so_set refuse yes
eq "while the switch is still on, nothing is started again, since it would ask for the place once more" "0|exit 0" \
  "$(so_run 'signoff_runner_keep yes "$(cat runners.tsv)"' | grep -c '/rerun')|$(tail -n 1 "$so_dir/calls")"
so_rescue_setup in_progress none "$(printf '70\tCI passed\tqueued\t\tsignoff\t')"; so_set var on; so_set open.tsv "$(printf 'beds-reminders\tbbb')"
eq "a run for a commit its pull request has moved past is left alone" "0" "$(so_run 'signoff_runner_keep yes "$(cat runners.tsv)"' | grep -c 'force-cancel')"
so_rescue_setup in_progress none "$(printf '70\tCI passed\tqueued\t\tsignoff\t')"; so_set var on
eq "the same run at its pull request's head is stopped: the case above is left alone for its commit alone" "1" "$(so_run 'signoff_runner_keep yes "$(cat runners.tsv)"' | grep -c 'force-cancel')"
so_rescue_setup in_progress none "$(printf '70\tCI passed\tqueued\t\tsignoff\t')"; so_set var on; so_set runners.tsv "$so_place_on"
eq "with the place online, nothing is stopped and the runs are not even read" "0" "$(so_run 'signoff_runner_keep yes "$(cat runners.tsv)"' | grep -c '^gh ')"
so_rescue_setup in_progress none ""; so_set var off; so_set runners.tsv "$(printf '1\tgarden-1\tonline\tself-hosted,windows,pr')"
eq "a project that never had the place on, and has no runner carrying its mark, makes no call for it" "0" "$(so_run 'signoff_runner_keep yes "$(cat runners.tsv)"' | grep -c '^gh ')"
so_rescue_setup in_progress none "$(printf '70\tCI passed\tqueued\t\tsignoff\t')"; so_set var on; so_set ghfail yes
eq "every call refused: nothing is stopped, and the drain goes on" "0|exit 0" "$(so_run 'signoff_runner_keep yes "$(cat runners.tsv)"' | grep -c '^gh api -X POST')|$(tail -n 1 "$so_dir/calls")"
so_rescue_setup in_progress none "$(printf '70\tCI passed\tqueued\t\tsignoff\t')"; so_set var on
eq "looked at once in ten minutes of one drain, not every round" "1" "$(so_run 'signoff_runner_keep yes "$(cat runners.tsv)"; signoff_runner_keep yes "$(cat runners.tsv)"' | grep -c 'workflows/ci.yml/runs')"

so_tests_done="$(printf '701\ttests\tcompleted\tsuccess\tself-hosted,windows\tgarden-1')"
so_rescue_setup in_progress none "$(printf '%s\n70\tCI passed\tqueued\t\tsignoff\t' "$so_tests_done")"; so_set var on; so_set ends yes
so_out=$(so_run 'signoff_runner_keep yes "$(cat runners.tsv)"')
eq "in one step the run is stopped, and once it has ended its sign-off alone starts again: never the whole run" "1|1|0|exit 0" \
  "$(printf '%s\n' "$so_out" | grep -c 'runs/71/force-cancel')|$(printf '%s\n' "$so_out" | grep -c 'actions/jobs/70/rerun')|$(printf '%s\n' "$so_out" | grep -c 'run rerun\|runs/71/rerun')|$(printf '%s\n' "$so_out" | tail -n 1)"
eq "a sign-off is never stopped while a test of its run is still going" "" \
  "$(signoff_stranded_act "$(printf '701\ttests\tin_progress\t\tself-hosted,windows\tgarden-1\n70\tCI passed\tqueued\t\tsignoff\t')" signoff in_progress)"
so_rescue_setup completed cancelled "$(printf '%s\n70\tCI passed\tcompleted\tcancelled\tsignoff\t' "$so_tests_done")"; so_set var off; so_set seen "$(date +%s)"
so_set paused "$(printf 'refs/queue/paused-12-71-1764900000-for-13')"
eq "a run stopped by a pause for a rushed change is left for the pause to start again" "0|exit 0" \
  "$(so_run 'signoff_runner_keep yes "$(cat runners.tsv)"' | grep -c '/rerun')|$(tail -n 1 "$so_dir/calls")"
so_rescue_setup completed cancelled "$(printf '701\ttests\tcompleted\tcancelled\tself-hosted,windows\t\n70\tCI passed\tcompleted\tcancelled\tsignoff\t')"; so_set var off; so_set seen "$(date +%s)"
eq "a run whose tests were stopped too was ended on purpose, and nothing in it is started again" "0" \
  "$(so_run 'signoff_runner_keep yes "$(cat runners.tsv)"' | grep -c '/rerun')"

# The queue's own wait on a run it finds stopped (queue/runs.sh, wait_for_run): the real loop, its readers stood in.
so_wait() {
  (cd "$so_dir" && HOME="$so_dir/q" SIGNOFF_SEEN_FILE="$so_dir/seen" sh -ec "tab=\$(printf '\t'); flaky_dir='$so_dir/q'; gh_err=/dev/null; here='$so_ci'; wait_minutes=5; . '$so_ci/batch-lib.sh'; . ./stubs.sh; . '$so_ci/queue/runs.sh'
    rate_guard() { :; }; rate_stop() { :; }; record_flaky() { :; }; sleep() { :; }; latest_run() { printf '71\tcompleted\tcancelled'; }
    diagnose() { d=\$(cat ./diag 2>/dev/null || echo 0); echo \$((d + 1)) > ./diag; [ \"\$d\" = 0 ] || return 0; echo 'canceled'; return 4; }
    wait_for_run 12 beds-reminders" >/dev/null 2>&1; echo "exit $?" >> "$so_dir/calls")
  cat "$so_dir/calls"
}
so_fresh; so_set jobs.tsv "$(printf '%s\n70\tCI passed\tcompleted\tcancelled\tsignoff\t' "$so_tests_done")"; so_set var off
so_out=$(so_wait)
eq "the queue waiting on a run whose sign-off was stopped starts that job alone, and never runs every part again" "1|0|exit 0" \
  "$(printf '%s\n' "$so_out" | grep -c 'actions/jobs/70/rerun')|$(printf '%s\n' "$so_out" | grep -c '^gh_write run rerun')|$(printf '%s\n' "$so_out" | tail -n 1)"
so_fresh; so_set jobs.tsv "$(printf '701\ttests\tcompleted\tcancelled\tself-hosted,windows\t\n70\tCI passed\tcompleted\tcancelled\tsignoff\t')"; so_set var off
eq "a run stopped for any other reason is run again whole, as before" "0|1" \
  "$(so_wait | grep -c 'actions/jobs/70/rerun')|$(grep -c '^gh_write run rerun 71' "$so_dir/calls")"
so_fresh; so_set jobs.tsv "$(printf '%s\n70\tCI passed\tcompleted\tcancelled\tsignoff\t' "$so_tests_done")"; so_set var off; so_set postfail yes
eq "a start of the one job that GitHub refuses is never taken for done: the whole run is run again, as before" "1|1|exit 0" \
  "$(so_wait | grep -c 'actions/jobs/70/rerun')|$(grep -c '^gh_write run rerun 71' "$so_dir/calls")|$(tail -n 1 "$so_dir/calls")"
so_fresh; so_set jobs.tsv "$(printf '%s\n70\tCI passed\tcompleted\tcancelled\tsignoff\t' "$so_tests_done")"; so_set var on; so_set runners.tsv "$so_place_on"
eq "a sign-off stopped by a person while the place is online starts again there, with the switch on: no fifty-minute wait" "1|0" \
  "$(so_wait | grep -c 'actions/jobs/70/rerun')|$(grep -c '^gh_write run rerun' "$so_dir/calls")"
so_fresh; so_set jobs.tsv "$(printf '%s\n70\tCI passed\tcompleted\tcancelled\tsignoff\t' "$so_tests_done")"; so_set var on; so_set runners.tsv "$so_place_off"
eq "with the switch on and the place offline it waits for the switch to go off: nothing started, and never the whole run" "0|0|exit 0" \
  "$(so_wait | grep -c 'actions/jobs/70/rerun')|$(grep -c '^gh_write run rerun' "$so_dir/calls")|$(tail -n 1 "$so_dir/calls")"
eq "a lone landing's wait reads a stopped sign-off the same way" "1 1" \
  "$(grep -c 'signoff_restart "$run_id" || gh_write run rerun "$run_id"' "$so_ci/queue/serial.sh") $(grep -c 'signoff_restart "$run_id" || gh_write run rerun "$run_id"' "$so_ci/queue/runs.sh")"
eq "the stuck-build rescue never reads a sign-off waiting for the place, so it never restarts that whole run" "tests|tests,CI passed" \
  "$(signoff_other_jobs "$(printf '71\t1\ttests\tcompleted\tself-hosted,windows\t100\n71\t1\tCI passed\tqueued\tsignoff\t200')" signoff | cut -f3 | paste -sd, -)|$(signoff_other_jobs "$(printf '71\t1\ttests\tcompleted\tself-hosted,windows\t100\n71\t1\tCI passed\tqueued\tself-hosted,windows\t200')" signoff | cut -f3 | paste -sd, -)"

# 4. No other job can take the place: every runs-on alternative of every job, read from the workflows themselves.
# so_alts FILE: "job<TAB>labels" for each set of labels a job's runs-on could ask for (a superset: every quoted text
# of an expression counts as one, so a mistake can only add a set, never hide one).
so_alts() {
  awk -v q="'" '
    /^jobs:/ { j = 1; next }
    j && /^  [A-Za-z0-9_-]+:[ \t]*$/ { job = $1; sub(":", "", job); next }
    j && /^    runs-on:/ {
      v = $0; sub(/^    runs-on:[ \t]*/, "", v)
      if (index(v, "${{") == 0) { gsub(/[][ ]/, "", v); print job "\t" v; next }
      while (match(v, q "[^" q "]*" q)) {
        t = substr(v, RSTART + 1, RLENGTH - 2); v = substr(v, RSTART + RLENGTH)
        gsub(/[][" ]/, "", t); print job "\t" t
      }
    }' "$1"
}
so_takers() { # FILES...: the jobs with a set of labels the place carries all of
  for so_w in "$@"; do so_alts "$so_w" | awk -F'\t' -v w="$(basename "$so_w")" '{ n = split($2, l, ","); ok = n > 0; for (i = 1; i <= n; i++) if (l[i] != "signoff") ok = 0; if (ok) print w " " $1 }'; done | sort -u
}
eq "in Maya's workflow only the sign-off job could take the place" "ci.yml ci-passed" "$(so_takers "$so_dir/.github/workflows/ci.yml")"
eq "every job of every shipped workflow, the queue's drain among them, asks for a mark the place does not carry" "" "$(so_takers "$root"/templates/.github/workflows/*.yml)"
if [ -d "$root/../.github/workflows" ]; then
  eq "and of this project's own workflows, only its sign-off job could take the place" "ci.yml ci-passed" "$(so_takers "$root"/../.github/workflows/*.yml)"
  eq "every job of this project's workflows was read, the queue's drain and the drive's among them" "yes yes yes" \
    "$(so_alts "$root/../.github/workflows/queue-drain.yml" | grep -q '^drain	self-hosted$' && echo yes) $(so_alts "$root/../.github/workflows/drive-wake.yml" | grep -q '	drive$' && echo yes) $(so_alts "$root/../.github/workflows/ci.yml" | grep -q '^tests	self-hosted,windows,pr$' && echo yes)"
fi

# 6. The audit counts only sign-offs that ran, speaks plainly, and says nothing where there is no place.
eq "a sign-off cancelled while it waited is not counted; one that passed or failed is" "|9|9" \
  "$(signoff_lag "$(printf 'tests\t1200\tsuccess\nCI passed\t1900\tcancelled')")|$(signoff_lag "$(printf 'tests\t1200\tsuccess\nCI passed\t1209\tsuccess')")|$(signoff_lag "$(printf 'tests\t1200\tfailure\nCI passed\t1209\tfailure')")"
so_line=$(signoff_slow_line "$(signoff_slow_runs "$(printf '71\t9\n72\t568\n74\t61')" 60)")
eq "the audit's line says how many and the longest, with no file, run number or variable in it" "1|0|" \
  "$(printf '%s' "$so_line" | grep -c 'In 2 recent run(s) .* the longest 568 seconds')|$(printf '%s' "$so_line" | grep -c '[/#_]\|\.sh\|7[124]')|$(signoff_slow_line "")"
eq "the audit speaks only where the workflow names a place and it is on, in both copies, and asks for the conclusion" "1 1 1 1" \
  "$(for so_a in "$root/templates/scripts/ci/nightly-audit-runners.sh" "$root/../scripts/ci/nightly-audit-runners.sh"; do [ -f "$so_a" ] || { printf '1 1 '; continue; }; printf '%s ' "$(grep -c "if \[ \"\$SIGNOFF_RUNNER\" = on \] && grep -q 'vars.CI_SIGNOFF_RUNNER' .github/workflows/ci.yml" "$so_a")"; done | sed 's/ $//') $(grep -c 'SIGNOFF_RUNNER: \${{ vars.CI_SIGNOFF_RUNNER }}' "$root/templates/.github/workflows/audit.yml") $(grep -c '(.conclusion // "")\] | @tsv' "$root/templates/scripts/ci/nightly-audit-runners.sh")"

# 6b. The audit says plainly when the setting disagrees with the machines (the app could not write it), with the step
# that mends it, and nothing when they agree or the workflow names no place.
so_pl=$(printf '1\tsignoff\tonline\tsignoff\n2\tbuild-a\tonline\tself-hosted,windows')
so_say=$(signoff_unkept_line "$so_pl" signoff off)
eq "a place online while the setting is off is said once, in words with no file, variable name or number, and names the step" "1 0 1" \
  "$(printf '%s' "$so_say" | grep -c 'Variables: read and write') $(printf '%s' "$so_say" | grep -c '[/#_]\|\.sh\|CI_') $(printf '%s' "$so_say" | grep -c "app's own settings")"
eq "nothing is said when the setting agrees, when no place is named, or when the place is offline and the setting is off" "|||" \
  "$(signoff_unkept_line "$so_pl" signoff on)|$(signoff_unkept_line "$so_pl" "" off)|$(signoff_unkept_line "$(printf '1\tsignoff\toffline\tsignoff')" signoff off)|"
eq "the audit says it only with a token that can read the runners, in both copies" "1 1" \
  "$(for so_a in "$root/templates/scripts/ci/nightly-audit-runners.sh" "$root/../scripts/ci/nightly-audit-runners.sh"; do [ -f "$so_a" ] || { printf '1 '; continue; }; printf '%s ' "$(grep -c 'signoff_unkept_line "\$so_all"' "$so_a")"; done | sed 's/ $//')"

# 7. The measuring step can never turn the sign-off red, and gives up after twenty seconds.
if [ -f "$root/../.github/workflows/ci.yml" ]; then
  so_step=$(awk '/- name: Record how long this sign-off waited after the last test/ {f=1} f && /^      # Decided by what happened/ {exit} f' "$root/../.github/workflows/ci.yml")
  eq "the step carries continue-on-error, a one-minute limit, a twenty-second read and a helper load that cannot fail it" "1 1 1 1" \
    "$(printf '%s\n' "$so_step" | grep -c '^        continue-on-error: true$') $(printf '%s\n' "$so_step" | grep -c '^        timeout-minutes: 1$') $(printf '%s\n' "$so_step" | grep -c 'timeout 20 gh api') $(printf '%s\n' "$so_step" | grep -c '\. scripts/ci/signoff-lib.sh || exit 0')"
  so_body="$so_dir/q/step.sh"; printf '%s\n' "$so_step" | awk '/run: \|/ {f=1; next} f' | sed 's/^          //; s/\${{ [^}]* }}/x/g' > "$so_body"
  so_bin="$so_dir/q/bin"; mkdir -p "$so_bin" "$so_dir/q/nolib"; printf '#!/bin/sh\nexit 1\n' > "$so_bin/gh"; chmod +x "$so_bin/gh"
  eq "run as GitHub runs it, with no helper to load: it ends green and writes nothing" "0|" \
    "$(cd "$so_dir/q/nolib" && GITHUB_STEP_SUMMARY="$so_dir/q/summary1" bash --noprofile --norc -eo pipefail "$so_body" >/dev/null 2>&1; echo $?)|$(cat "$so_dir/q/summary1" 2>/dev/null)"
  mkdir -p "$so_dir/q/withlib/scripts/ci"; cp "$so_lib" "$so_dir/q/withlib/scripts/ci/"
  eq "with the helper and a read that fails: it ends green and writes nothing" "0|" \
    "$(cd "$so_dir/q/withlib" && PATH="$so_bin:$PATH" GITHUB_STEP_SUMMARY="$so_dir/q/summary2" bash --noprofile --norc -eo pipefail "$so_body" >/dev/null 2>&1; echo $?)|$(cat "$so_dir/q/summary2" 2>/dev/null)"
fi

# 8. The guide agrees with itself, and says the section is only for a workflow that asks for it.
eq "the guide no longer says the sign-off takes any machine, kept ones too; it says the place is only where ci.yml asks, never the drive's" "0 1 1 1" \
  "$(grep -c 'takes any machine, kept ones too' "$so_ci/RUNNERS.md") $(grep -c "This applies only where a project's own \`ci.yml\` asks for it" "$so_ci/RUNNERS.md") $(grep -c "never the drive's" "$so_ci/RUNNERS.md") $(grep -c "'\[\"signoff\"\]'" "$so_ci/RUNNERS.md")"
