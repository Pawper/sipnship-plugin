section 'the line lease gives the checks back to github'
# scripts/ci/queue/rules-line.sh and scripts/ci/queue/line-lease.sh: when
# SipNShip's hold on the order of a repository's checks runs out, the queue's
# own run turns the switch off and gives every change the switch left without
# its checks its own run once more. A fake gh stands for GitHub: the
# variables live as files, every write and re-run is logged.
ll_dir=$(mktemp -d "$root/../.scratch/ll.XXXXXX")
mkdir -p "$ll_dir/bin" "$ll_dir/vars" "$ll_dir/gh"
. "$root/templates/scripts/ci/queue/rules-line.sh"
ll_now=$(date -u +%s)
ll_past=$(date -u -d "@$((ll_now - 600))" +%Y-%m-%dT%H:%M:%SZ)
ll_future=$(date -u -d "@$((ll_now + 600))" +%Y-%m-%dT%H:%M:%SZ)

eq "a lease at or before now has run out" "yes" "$(line_lease_lapsed "$ll_past" "$ll_now")"
eq "a lease after now holds" "no" "$(line_lease_lapsed "$ll_future" "$ll_now")"
eq "a lease that is present but cannot be read counts as run out, never as kept for ever" "yes" "$(line_lease_lapsed "when the beds are watered" "$ll_now")"
eq "a lease of digits alone is no date and time, so it counts as run out" "yes" "$(line_lease_lapsed 2359 "$ll_now")"
eq "no lease is left alone (a switch set by hand)" "leave" "$(line_lease_lapsed "" "$ll_now")"
eq "a cleared lease, the word none, is left alone" "leave" "$(line_lease_lapsed none "$ll_now")"
ll_tab=$(printf '\t')
eq "a first run whose classify was skipped is stranded" "yes" "$(line_run_stranded completed 1 "classify${ll_tab}skipped
tests${ll_tab}skipped")"
eq "a first run whose checks were skipped is stranded" "yes" "$(line_run_stranded completed 1 "classify${ll_tab}success
checks${ll_tab}skipped")"
eq "a run that is run again already is never run a third time" "no" "$(line_run_stranded completed 2 "classify${ll_tab}skipped")"
eq "a run still going is left to finish" "no" "$(line_run_stranded in_progress 1 "classify${ll_tab}skipped")"
eq "a run whose checks ran is not stranded" "no" "$(line_run_stranded completed 1 "classify${ll_tab}success
checks${ll_tab}failure")"
eq "a first run still going with its checks skipped is waited for" "yes" "$(line_run_unended in_progress 1 "classify${ll_tab}skipped")"
eq "an ended run, a run again, or one whose checks run is not waited for" "no no no" "$(line_run_unended completed 1 "classify${ll_tab}skipped") $(line_run_unended queued 2 "classify${ll_tab}skipped") $(line_run_unended queued 1 "classify${ll_tab}success")"

# The fake GitHub. Variables: one file each under vars/, missing is a 404.
# LL_WRITE_FAIL=1 refuses every variable write; LL_VARS_TOKEN, when set, is
# the one sign-in that may read or write them. LL_RENEW=1 has SipNShip renew
# its hold (the lease, then the switch on) while the open changes are read.
# LL_RUNS_FAIL=SHA refuses the read of that head's newest run. Open changes come from
# gh/pulls (NUMBER<TAB>SHA), each head's newest run from gh/run-SHA
# (ID<TAB>STATUS<TAB>ATTEMPT) and its jobs from gh/jobs-ID.
cat > "$ll_dir/bin/gh" <<'LLGHEOF'
#!/bin/sh
args="$*"
method=GET
case "$args" in *"-X PATCH"*) method=PATCH ;; *"-X POST"*) method=POST ;; esac
name=""; value=""
for a in "$@"; do case "$a" in name=*) name=${a#name=} ;; value=*) value=${a#value=} ;; esac; done
case "$method $args" in
  *actions/variables*)
    [ -z "${LL_VARS_TOKEN:-}" ] || [ "$GH_TOKEN" = "$LL_VARS_TOKEN" ] || { echo "HTTP 403: Resource not accessible by integration" >&2; exit 1; } ;;
esac
case "$method $args" in
  "PATCH "*actions/variables/*|"POST "*actions/variables*)
    [ "${LL_WRITE_FAIL:-0}" = 1 ] && { echo "HTTP 403: Resource not accessible by integration" >&2; exit 1; }
    printf 'set %s %s\n' "$name" "$value" >> "$LL_LOG"; printf '%s' "$value" > "$LL_DIR/vars/$name"; exit 0 ;;
  "POST "*/rerun*)
    id=$(printf '%s' "$args" | sed 's#.*actions/runs/\([0-9]*\)/rerun.*#\1#')
    printf 'rerun %s\n' "$id" >> "$LL_LOG"; exit 0 ;;
  "GET "*actions/variables/*)
    v=$(printf '%s' "$args" | sed 's#.*actions/variables/\([A-Z_]*\).*#\1#')
    [ -f "$LL_DIR/vars/$v" ] || { echo "HTTP 404: Not Found" >&2; exit 1; }
    cat "$LL_DIR/vars/$v"; exit 0 ;;
  "GET "*pulls?state=open*)
    [ "${LL_RENEW:-0}" != 1 ] || { printf '%s' "$LL_RENEWED" > "$LL_DIR/vars/CI_LINE_UNTIL"; printf on > "$LL_DIR/vars/CI_LINE"; printf 'renewed by SipNShip\n' >> "$LL_LOG"; }
    cat "$LL_DIR/gh/pulls" 2>/dev/null; exit 0 ;;
  "GET "*workflows/ci.yml/runs*)
    sha=$(printf '%s' "$args" | sed 's#.*head_sha=\([0-9a-z]*\).*#\1#')
    [ "${LL_RUNS_FAIL:-}" != "$sha" ] || { echo "HTTP 502: Bad Gateway" >&2; exit 1; }
    cat "$LL_DIR/gh/run-$sha" 2>/dev/null; exit 0 ;;
  "GET "*/jobs*)
    id=$(printf '%s' "$args" | sed 's#.*actions/runs/\([0-9]*\)/jobs.*#\1#')
    cat "$LL_DIR/gh/jobs-$id" 2>/dev/null; exit 0 ;;
esac
echo "fake gh: no answer for $args" >&2
exit 1
LLGHEOF
chmod +x "$ll_dir/bin/gh"
# Maya's rooftop-garden app: three open changes. "Water schedule reminders"
# (41) had its checks skipped by the switch; "Seed swap board" (42) was run
# again already; "Shade cloth sizes" (43) ran its checks.
printf '41\taaaa41\n42\tbbbb42\n43\tcccc43\n' > "$ll_dir/gh/pulls"
printf '501\tcompleted\t1\n' > "$ll_dir/gh/run-aaaa41"
printf 'classify\tskipped\nchecks\tskipped\nCI passed\tfailure\n' > "$ll_dir/gh/jobs-501"
printf '502\tcompleted\t2\n' > "$ll_dir/gh/run-bbbb42"
printf 'classify\tskipped\n' > "$ll_dir/gh/jobs-502"
printf '503\tcompleted\t1\n' > "$ll_dir/gh/run-cccc43"
printf 'classify\tsuccess\nchecks\tsuccess\n' > "$ll_dir/gh/jobs-503"
ll_first() { ll_v=$(cat); printf "%s" "${ll_v%%|*}"; }
# ll_run SWITCH UNTIL [VAR=VALUE ...]: the live variables (an empty one is
# unset), then the script as the step runs it, under sh -e so a command that
# fails on an ordinary path ends it; "LOG|OUTPUT", the output's last line
# "exit N".
ll_run() {
  : > "$ll_dir/log"
  rm -f "$ll_dir/vars/CI_LINE" "$ll_dir/vars/CI_LINE_UNTIL"
  [ -z "$1" ] || printf '%s' "$1" > "$ll_dir/vars/CI_LINE"
  [ -z "$2" ] || printf '%s' "$2" > "$ll_dir/vars/CI_LINE_UNTIL"
  shift 2
  (
    export PATH="$ll_dir/bin:$PATH" LL_LOG="$ll_dir/log" LL_DIR="$ll_dir" GH_REPO=maya/rooftop-garden GH_TOKEN=workflow QUEUE_MERGE_TOKEN=queue
    for kv in "$@"; do export "$kv"; done
    out=$(sh -e "$root/templates/scripts/ci/queue/line-lease.sh" 2>&1; echo "exit $?")
    printf '%s|%s' "$(tr '\n' ';' < "$ll_dir/log")" "$out"
  )
}
ll_out=$(ll_run on "$ll_future" "CI_LINE_UNTIL_SNAPSHOT=$ll_past")
eq "a lease renewed after the run started is read live and left alone" "|" "$(printf '%s' "$ll_out" | ll_first)|"
eq "it says how long SipNShip keeps the order" "1" "$(printf '%s' "$ll_out" | grep -c 'SipNShip keeps the order of your checks until')"
ll_out=$(ll_run on "$ll_past")
eq "a lease run out turns the switch off, gives only the stranded first run its checks back, then clears the lease to none" "set CI_LINE off;rerun 501;set CI_LINE_UNTIL none;" "${ll_out%%|*}"
eq "it says so in plain words" "1 1" "$(printf '%s' "$ll_out" | grep -c "hold on the order of your checks ran out at") $(printf '%s' "$ll_out" | grep -c '^1 change had its own checks started again.$')"
eq "a lease that cannot be read turns the switch off the same way" "set CI_LINE off;rerun 501;set CI_LINE_UNTIL none;" "$(ll_run on "after the tomatoes" | ll_first)"
eq "the switch off with the lease still a time is left to SipNShip, which is turning it off or on this minute" "" "$(ll_run off "$ll_future" | ll_first)"
eq "the switch off with the lease run out goes straight to giving the checks back" "rerun 501;set CI_LINE_UNTIL none;" "$(ll_run off "$ll_past" | ll_first)"
eq "a renewal while the changes are read keeps SipNShip's hold: the lease is never cleared under it" "set CI_LINE off;renewed by SipNShip;rerun 501;" "$(ll_run on "$ll_past" LL_RENEW=1 "LL_RENEWED=$ll_future" | ll_first)"
eq "and the switch it wrote on again stays on with its lease" "on $ll_future" "$(cat "$ll_dir/vars/CI_LINE") $(cat "$ll_dir/vars/CI_LINE_UNTIL")"
printf '501\tin_progress\t1\n' > "$ll_dir/gh/run-aaaa41"
ll_out=$(ll_run on "$ll_past")
eq "a run still going without its checks keeps the lease, so a later run starts it once it ends" "set CI_LINE off;|1" "$(printf '%s' "$ll_out" | ll_first)|$(printf '%s' "$ll_out" | grep -c 'still running without their checks')"
printf '501\tcompleted\t1\n' > "$ll_dir/gh/run-aaaa41"
eq "the next run, once it ended, starts it and clears the lease" "set CI_LINE off;rerun 501;set CI_LINE_UNTIL none;" "$(ll_run on "$ll_past" | ll_first)"
eq "a QUEUE_TOKEN that may not change variables gives way to the sign-in the drain uses" "set CI_LINE off;rerun 501;set CI_LINE_UNTIL none;" "$(ll_run on "$ll_past" LL_VARS_TOKEN=drain QUEUE_SIGNIN_TOKEN=drain | ll_first)"
eq "with no QUEUE_TOKEN at all, the drain's sign-in turns it off" "set CI_LINE off;rerun 501;set CI_LINE_UNTIL none;" "$(ll_run on "$ll_past" LL_VARS_TOKEN=drain QUEUE_MERGE_TOKEN= QUEUE_SIGNIN_TOKEN=drain | ll_first)"
eq "a switch set on by hand with no lease is left alone" "" "$(ll_run on "" | ll_first)"
eq "a switch set on by hand with the lease cleared is left alone" "" "$(ll_run on none | ll_first)"
eq "nothing is ever written empty" "0" "$(for s in "on $ll_past" "off $ll_past" "on x"; do ll_run $s >/dev/null; cat "$ll_dir/log"; done | grep -c '^set [A-Z_]* *$')"
ll_out=$(ll_run on "$ll_past" LL_WRITE_FAIL=1)
eq "a refused write warns in plain words and starts nothing" "|1" "$(printf '%s' "$ll_out" | ll_first)|$(printf '%s' "$ll_out" | grep -c "::warning.*::SipNShip could not hand the order of your checks back to GitHub, so new pushes wait for their checks. The next run of the queue tries again.$")"
eq "GitHub's own refusal goes to the log, never into the warning a person sees" "1 0 1" "$(printf '%s' "$ll_out" | grep -c '::warning') $(printf '%s' "$ll_out" | grep '::warning' | grep -c 'HTTP') $(printf '%s' "$ll_out" | grep -c '^Why the switch could not be turned off: HTTP 403')"
ll_out=$(ll_run on "$ll_past" QUEUE_MERGE_TOKEN=)
eq "with no sign-in that may write variables it says so plainly" "|1" "$(printf '%s' "$ll_out" | ll_first)|$(printf '%s' "$ll_out" | grep -c "could not be turned off: the queue has no sign-in here that may change the repository's variables")"
eq "the switch is read without regard to case, as GitHub's own expressions read it" "set CI_LINE off;rerun 501;set CI_LINE_UNTIL none;" "$(ll_run ON "$ll_past" | ll_first)"
ll_out=$(ll_run on "$ll_past" LL_RUNS_FAIL=aaaa41)
eq "a change whose newest run cannot be read is missed, never taken as having no run: nothing is started and the lease stays" "set CI_LINE off;|1|$ll_past" "$(printf '%s' "$ll_out" | ll_first)|$(printf '%s' "$ll_out" | grep -c "^1 change(s) could not be read or started, so SipNShip's hold stays")|$(cat "$ll_dir/vars/CI_LINE_UNTIL")"
eq "under sh -e it ends whole, the failed read too, as every case above does with its last line said" "exit 0" "$(printf '%s' "$ll_out" | tail -n 1)"
# The service reads a skip of these two jobs by their check names, which are
# the job ids only while neither job has a name of its own; the queue's step
# makes no call while neither variable is set.
for ll_pair in "template:$root/templates/.github" "repository:$root/../.github"; do
  ll_label=${ll_pair%%:*}; ll_gh=${ll_pair#*:}
  [ -f "$ll_gh/workflows/ci.yml" ] || continue
  for ll_job in classify checks; do
    eq "ci.yml's $ll_job job has no name of its own ($ll_label)" "0" "$(awk -v j="  $ll_job:" '$0 == j { on = 1; next } on && /^  [a-z]/ { exit } on' "$ll_gh/workflows/ci.yml" | grep -c '^    name:')"
    eq "ci.yml's $ll_job job is the one the switch skips ($ll_label)" "1" "$(awk -v j="  $ll_job:" '$0 == j { on = 1; next } on && /^  [a-z]/ { exit } on' "$ll_gh/workflows/ci.yml" | grep -cF "vars.CI_LINE != 'on'")"
  done
  eq "the queue checks the lease only while the switch is on or a lease is a time ($ll_label)" "1 1" "$(grep -cF "        if: \${{ !cancelled() && (vars.CI_LINE == 'on' || (vars.CI_LINE_UNTIL != '' && vars.CI_LINE_UNTIL != 'none')) }}" "$ll_gh/workflows/queue-drain.yml") $(grep -c 'run: sh scripts/ci/queue/line-lease.sh' "$ll_gh/workflows/queue-drain.yml")"
  eq "it runs after the queue signs in, and is handed that sign-in ($ll_label)" "yes 1" "$(awk '/id: app$/ { a = NR } /run: sh scripts\/ci\/queue\/line-lease.sh/ { l = NR } END { print (a && l > a) ? "yes" : "no" }' "$ll_gh/workflows/queue-drain.yml") $(grep -cF 'QUEUE_SIGNIN_TOKEN: ${{ steps.app.outputs.token }}' "$ll_gh/workflows/queue-drain.yml")"
done
eq "the repository's copies are the template's" "same same" "$(for f in rules-line.sh line-lease.sh; do if [ ! -f "$root/../scripts/ci/queue/$f" ] || cmp -s "$root/templates/scripts/ci/queue/$f" "$root/../scripts/ci/queue/$f"; then printf 'same '; fi; done | sed 's/ $//')"
mv "$ll_dir" "$ll_dir.done"
