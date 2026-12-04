section 'runner watch'
runs=$(printf '11\tCI\tfeature\tqueued\t1000\n12\tCI\tmain\tqueued\t1500\n13\tCI\tother\tin_progress\t100\n14\tCI\tx\tqueued\t1900\n')
eq "runs queued past ten minutes, oldest first" "11	CI	feature	16
12	CI	main	8" "$(stuck_runs "$runs" 2000 5)"
eq "nothing stuck" "" "$(stuck_runs "$runs" 1100 10)"
eq "an offline runner and a lone online one" "Runner build-2 is offline.
Only 1 of 2 self-hosted runner(s) online; one runner makes every job wait for the last." "$(runner_problems "$(printf 'build-1\tonline\tfalse\nbuild-2\toffline\tfalse\n')")"
eq "two online runners are fine" "" "$(runner_problems "$(printf 'build-1\tonline\ttrue\nbuild-2\tonline\tfalse\n')")"
eq "no runners listed, nothing said" "" "$(runner_problems '')"

