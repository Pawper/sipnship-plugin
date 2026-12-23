section 'runner watch'
runs=$(printf '11\tCI\tfeature\tqueued\t1000\n12\tCI\tmain\tqueued\t1500\n13\tCI\tother\tin_progress\t100\n14\tCI\tx\tqueued\t1900\n')
eq "runs queued past ten minutes, oldest first" "11	CI	feature	16
12	CI	main	8" "$(stuck_runs "$runs" 2000 5)"
eq "nothing stuck" "" "$(stuck_runs "$runs" 1100 10)"
eq "an offline runner and a lone online one" "Runner build-2 is offline.
Only 1 of 2 self-hosted runner(s) online; one runner makes every job wait for the last." "$(runner_problems "$(printf 'build-1\tonline\tfalse\nbuild-2\toffline\tfalse\n')")"
eq "two online runners are fine" "" "$(runner_problems "$(printf 'build-1\tonline\ttrue\nbuild-2\tonline\tfalse\n')")"
eq "no runners listed, nothing said" "" "$(runner_problems '')"


# Maya's rooftop-garden app has a Linux build machine named "garden-7". When the Linux inside the computer stops, its
# start task stands at Ready; the watch starts it again and says since when, never as a silent offline row.
eq "a started-again machine says so, with since-when" "1" "$(linux_offline_line garden-7 1000 yes | grep -c 'garden-7 has been offline since .*run again and it should be back within minutes')"
eq "one that could not be started again asks for a look" "1" "$(linux_offline_line garden-7 1000 no | grep -c 'already running.*needs a look')"
eq "the watch starts the task only when it is not running and not just printing" "2" "$(grep -c -E 'Start-ScheduledTask -TaskName \("SipNShip Linux runner|lx_state" != Running' "$root/templates/scripts/ci/machine-offline-lib.sh")"
