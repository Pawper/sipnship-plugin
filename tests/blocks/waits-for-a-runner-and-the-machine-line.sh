section 'waits for a runner and the machine line'
. "$root/templates/scripts/ci/batch-lib.sh"
. "$root/templates/scripts/ci/run-lib.sh"
wl_dir=$(mktemp -d); wl_now=1800000000
waits_append "$wl_dir/q/waits.tsv" $((wl_now - 31 * 86400)) "run 1: old" 3 3 9
waits_append "$wl_dir/q/waits.tsv" $((wl_now - 3600)) "run 2: test" 3 3 4
eq "a wait is written, and one past thirty days is trimmed" "1 run 2: test 3 3 4" "$(wc -l < "$wl_dir/q/waits.tsv" | tr -d ' ') $(cut -f3-6 "$wl_dir/q/waits.tsv" | tr '\t' ' ')"
waits_append "$wl_dir/q/waits.tsv" $((wl_now - 60)) "run 3: lint	x" 3 3 2
eq "newest last, a tab in the job name kept out of the columns" "2 run 3: lint x" "$(wc -l < "$wl_dir/q/waits.tsv" | tr -d ' ') $(tail -n 1 "$wl_dir/q/waits.tsv" | cut -f3)"
waits_append "$wl_dir/q/waits.tsv" $((wl_now - 30)) "run 4: app" 3 3 1
eq "the brief line, from the log" "Jobs waited for a runner 3 times this week, 4 minutes at most, when all 3 were busy." "$(waits_line "$(cat "$wl_dir/q/waits.tsv")" "$wl_now")"
eq "no wait this week, no line" "" "$(waits_line "$(printf '%s\t-\tj\t3\t3\t5' $((wl_now - 8 * 86400)))" "$wl_now")"
eq "no log, no line" "" "$(waits_line "" "$wl_now")"
eq "some runners idle is said so" "Jobs waited for a runner once this week, 1 minute at most, with up to 2 of 3 busy." "$(waits_line "$(printf '%s\t-\tj\t2\t3\t1' $((wl_now - 60)))" "$wl_now")"
eq "the machine line" "16 cores, 9 runner(s) on this machine across repositories, 2 busy now; the rule allows 8 (one per two cores)" "$(machine_line 16 9 2)"
eq "one over the rule" "1" "$(machine_over 16 9)"
eq "at the rule is not over" "0" "$(machine_over 16 8)"
eq "odd cores round down" "1" "$(machine_over 5 3)"
eq "the brief prints the machine line only past the rule" "L|" "$(machine_brief_line "$(printf '1\t16\t9\t2\tL')")|$(machine_brief_line "$(printf '1\t16\t8\t2\tL')")"
br_fix=$(cat "$root/tests/fixtures/runners-registered.tsv")
eq "the brief names a registered runner offline" "2 of 3 online; garden-3 offline." "$(brief_runner_line "$br_fix" 16)"
eq "the brief says nothing when all are online within the rule" "" "$(brief_runner_line "$(printf 'a\tonline\tfalse\nb\tonline\tfalse')" 16)"
eq "the brief says when none is online" "1" "$(brief_runner_line "$(printf 'a\toffline\tfalse\nb\toffline\tfalse')" 16 | grep -c 'none of the 2')"
eq "the brief says when one is all there is" "1 of 1 online; one runner makes every job wait for the last." "$(brief_runner_line "$(printf 'a\tonline\tfalse')" 16)"
eq "the brief judges against the cores" "3 of 3 online; 4 cores allow 2 (one per two cores)." "$(brief_runner_line "$(printf 'a\tonline\tfalse\nb\tonline\tfalse\nc\tonline\tfalse')" 4)"
eq "the scan exclusions for a rooftop-garden runner" "C:\\actions-runner-rooftop-garden
C:\\actions-runner-rooftop-garden\\garden-3\\_work
C:\\Program Files\\Git
C:\\node
D:\\pnpm" "$(scan_exclusions 'C:\actions-runner-rooftop-garden' garden-3 'C:\Program Files\Git' 'C:\node' 'D:\pnpm')"
eq "a missing tool leaves its line out" "3" "$(scan_exclusions 'C:\r' g 'C:\Git' '' '' | wc -l | tr -d ' ')"
eq "the scan warning names the runner" "1" "$(scan_warning_line garden-3 | grep -c "^scan exclusions missing on garden-3: garden-3's work folder is scanned by the antivirus; a shell suite runs two to four times slower")"
eq "the brief says which runners lack exclusions" "scan exclusions missing on garden-3" "$(brief_scan_line "$(scan_warning_line garden-3)")"
eq "a later present line clears the brief" "" "$(brief_scan_line "$(scan_warning_line garden-3; echo 'scan exclusions present on garden-3')")"
eq "no comments, no scan line" "" "$(brief_scan_line "")"
eq "add-runner adds the exclusions and never removes one, and unpacks with tar, checking its result, never with Expand-Archive" "2 0 0 1" "$(grep -c 'Add-MpPreference -ExclusionPath' "$root/templates/scripts/ci/add-runner.ps1") $(grep -c 'Remove-MpPreference' "$root/templates/scripts/ci/add-runner.ps1") $(grep -c '^ *Expand-Archive' "$root/templates/scripts/ci/add-runner.ps1") $(grep -c 'tar -xf \$zip -C \$dir; if (\$LASTEXITCODE -ne 0)' "$root/templates/scripts/ci/add-runner.ps1")"
eq "add-runner -Count takes one to twenty and not with -Name" "1 1 1" "$(grep -c '\[ValidateRange(0, 20)\]\[int\]\$Count = 0' "$root/templates/scripts/ci/add-runner.ps1") $(grep -c 'Give -Name for one runner or -Count for several, not both' "$root/templates/scripts/ci/add-runner.ps1") $(grep -c 'Give -Name NAME for one runner or -Count N for several' "$root/templates/scripts/ci/add-runner.ps1")"
eq "-Count names runners by the next free names, counting GitHub's list and the folders under the root" "1 1 1" "$(grep -c 'function Get-FreeRunnerNames' "$root/templates/scripts/ci/add-runner.ps1") $(grep -c 'actions/runners" --paginate' "$root/templates/scripts/ci/add-runner.ps1") $(grep -c 'Get-ChildItem -Path \$Root -Directory' "$root/templates/scripts/ci/add-runner.ps1")"
eq "all the runners share one elevated run and one exclusion, set after the last is installed" "1 1" "$(grep -c '^foreach (\$runnerName in \$names)' "$root/templates/scripts/ci/add-runner.ps1") $(grep -c '^if (\$installed.Count -gt 0) {' "$root/templates/scripts/ci/add-runner.ps1")"
eq "the worktrees grant happens once, inside that same elevated run" "1 1" "$(grep -c 'Grant-WorktreesAccess (Get-WorktreesDir' "$root/templates/scripts/ci/add-runner.ps1") $(awk '/^if \(\$installed.Count -gt 0\) \{/{b=1} b&&/Grant-WorktreesAccess \(Get-WorktreesDir/{n++} /^}/{b=0} END{print n+0}' "$root/templates/scripts/ci/add-runner.ps1")"
eq "the worktrees grant says how many worktrees it found and that it may take minutes, before it starts" "1 1" "$(awk '/Found \$found worktrees in \$Dir\. Giving the runners access may take a few minutes/ { a++ } /& icacls \$Dir \/grant/ { if (a == 1) b++ } END { print a + 0, b + 0 }' "$root/templates/scripts/ci/add-runner.ps1")"
eq "the queue's tidy says when a worktree could not be removed, not only when one was" "1" "$(grep -c "grep -E '^(removed|skipped|git let go|leftover)' || true" "$root/templates/scripts/ci/queue/serial.sh")"
eq "a runner that failed is named after the others keep their exclusion" "1" "$(grep -c 'Runner \$runnerName was not added' "$root/templates/scripts/ci/add-runner.ps1")"
eq "the brief names an old runners key once" "1|" "$(brief_runner_key_line '{ "runners": 3 }' | grep -c 'no longer read')|$(brief_runner_key_line '{}')"
eq "the brief reads no count from the file" "0" "$(cat "$root"/hooks/scripts/session-brief*.sh | grep -c 'runner_count')"
eq "the queue logs its waits" "1" "$(grep -c 'waits_append .scratch/queue/waits.tsv' "$mq_all")"
rt_jobs="checks	1000	1100
checks	2000	2300
app	2100	2400
lonely	3000	3500
checks	4000	4090"
eq "a job beside another is timed against its quiet time" "checks	2000	300	90	1" "$(runner_timings "$rt_jobs" | grep '	2000	')"
eq "a job alone is its own quiet time" "lonely	3000	500	500	0" "$(runner_timings "$rt_jobs" | grep '^lonely')"
eq "a job alone has nothing beside it" "checks	1000	100	90	0" "$(runner_timings "$rt_jobs" | grep '	1000	')"
eq "a job never seen alone has no quiet time and is left out" "0" "$(runner_timings "$rt_jobs" | grep -c '^app')"
eq "a bad line is dropped" "" "$(runner_timings 'x	abc	5')"
eq "the watch writes the timings beside the machine file" "1" "$(grep -c 'timings.tsv' "$root/templates/scripts/ci/runner-watch.sh")"
eq "the watch prints the machine line" "1" "$(grep -c 'echo "machine line: $mline"' "$root/templates/scripts/ci/runner-watch.sh")"
eq "the watch counts CI runs and agent sessions into the pool record" "1 1 1" "$(grep -c 'ci_runs_since "\$runs" "\$last_pool"' "$root/templates/scripts/ci/runner-watch.sh") $(grep -c 'agent_sessions_since "\$last_pool"' "$root/templates/scripts/ci/runner-watch.sh") $(grep -c 'pool_record "\$now" "\$meas" "\$ci_runs" "\$sessions"' "$root/templates/scripts/ci/runner-watch.sh")"
eq "the brief reads the waits log and the machine file" "1 1" "$(grep -c 'waits_line "$(tail -n 500' "$root/hooks/scripts/session-brief-local.sh") $(grep -c 'machine_brief_line "$(head -n 1' "$root/hooks/scripts/session-brief-local.sh")"
mv "$wl_dir" "$wl_dir.done" 2>/dev/null || true

# The sign-off place is never a build machine to the brief or the drive's plan (hooks/scripts/build-machines-lib.sh):
# a garden whose two build machines are off and whose place is online is told none is online, and the drive counts 0.
# Run the way they run: s_runners as the brief's slot calls it, build_machines_online as plan.sh does, under set -e,
# in a project whose ci.yml names the place, with a stand-in GitHub that answers what the list's call asks for.
bm_dir=$(mktemp -d); mkdir -p "$bm_dir/.github/workflows"
printf '%s\n' "jobs:" "  ci-passed:" "    name: CI passed" "    runs-on: \${{ fromJSON(vars.CI_SIGNOFF_RUNNER == 'on' && '[\"signoff\"]' || '[\"self-hosted\",\"windows\"]') }}" > "$bm_dir/.github/workflows/ci.yml"
bm_gh() { gh() { case "$*" in *actions/runners*) printf 'garden-1\toffline\tfalse\tself-hosted,windows\ngarden-2\toffline\tfalse\tself-hosted,windows\ngarden-signoff\tonline\tfalse\tself-hosted,signoff\n' ;; *) return 1 ;; esac; }; run_bounded() { shift; "$@"; }; add() { printf '%s\n' "$1"; }; }
bm_lib=$root/templates/scripts/ci/signoff-lib.sh
eq "the brief says no build machine is online while only the sign-off place is" "1" "$( (set -e; cd "$bm_dir"; bm_gh; have_gh=yes; here=$root/hooks/scripts; gh_repo=""; . "$root/hooks/scripts/session-brief-network.sh"; s_runners) 2>&1 | grep -c 'none of the 2 self-hosted runners is online')"
eq "the drive's plan counts no build machine online then" "0" "$( (set -e; cd "$bm_dir"; bm_gh; . "$root/hooks/scripts/build-machines-lib.sh"; x=$(build_machines_online "$bm_lib"); echo "$x") 2>&1)"
eq "and a list it cannot read is unknown, never 0" "|" "$( (set -e; cd "$bm_dir"; gh() { return 1; }; . "$root/hooks/scripts/build-machines-lib.sh"; x=$(build_machines_online "$bm_lib"); echo "$x|") 2>&1)"
eq "a project whose workflow names no place counts every runner" "1" "$( (set -e; cd "$(mktemp -d)"; bm_gh; . "$root/hooks/scripts/build-machines-lib.sh"; x=$(build_machines_online "$bm_lib"); echo "$x") 2>&1)"
eq "the drive's plan reads the build machines this way" "1" "$(grep -c 'runners_online=$(build_machines_online "$here/../../templates/scripts/ci/signoff-lib.sh")' "$root/scripts/drive/plan.sh")"
mv "$bm_dir" "$bm_dir.done" 2>/dev/null || true

