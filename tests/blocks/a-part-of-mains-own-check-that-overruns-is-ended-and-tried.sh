section 'a part of main'"'"'s own check that overruns is ended and tried again (#3092)'
. "$root/templates/scripts/ci/queue/rescue.sh"
mo_rules="!length shell-2=234 queue-console=212 shell-5=191 shell-3=176 shell-1-4=155 packages=95 web=56"
eq "a measured part's usual length is its classes.txt minutes, rounded up" "4" "$(part_minutes queue-console "$mo_rules")"
eq "a part classes.txt does not measure has no usual length" "" "$(part_minutes gate "$mo_rules")"
eq "a matrix job's own part name comes out of its display name" "queue-console" "$(overrun_part 'tests (queue-console)')"
eq "a job with no matrix part of its own has none" "" "$(overrun_part gate)"
mo_now=1793430000
mo_jobs=$(printf '901\t9001\ttests (queue-console)\t%s\n901\t9002\ttests (shell-2)\t%s\n' $((mo_now - 2160)) $((mo_now - 400)))
eq "a part running more than three times its usual length is a candidate; one still inside it is not" "901|9001|tests (queue-console)|36|4" "$(overrun_candidates "$mo_jobs" "$mo_now" "$mo_rules" | tr '\t' '|')"
eq "main's gate and full jobs, which classes.txt does not measure, are never candidates however long they run" "" "$(overrun_candidates "$(printf '901\t9003\tgate\t%s\n' $((mo_now - 10800)))" "$mo_now" "$mo_rules")"
eq "the one line said on the drain and the Queue tab" "The tests (queue-console) part of the check on main has run 36 minutes, more than three times its usual 4; cancelled and started again, so it does not hold the check on main for hours." "$(overrun_say 'tests (queue-console)' 36 4)"
mo_dir=$(mktemp -d)
mo_run() {
  (
    say() { printf 'said: %s\n' "$*" >> "$mo_dir/said"; }
    queue_notice() { printf '%s\n' "$*" >> "$mo_dir/notice"; }
    gh_write() { printf '%s\n' "$*" >> "$mo_dir/calls"; gh "$@"; }
    gh() {
      case "$*" in
        *"ci.yml/runs?branch=main&status=in_progress"*) printf '9001\n' ;;
        *"actions/runs/9001/jobs?per_page=100"*) printf '9001\t90011\ttests (queue-console)\t%s\n' "$((mo_now - 2160))" ;;
        *"-X POST repos/{owner}/{repo}/actions/jobs/90011/cancel"*) : ;;
        *"actions/jobs/90011 --jq .status"*) echo completed ;;
        *"-X POST repos/{owner}/{repo}/actions/jobs/90011/rerun"*) : ;;
      esac
    }
    base=main
    QUEUE_OVERRUN_DONE="$mo_dir/overrun.tsv"; export QUEUE_OVERRUN_DONE
    main_overrun_rescue "$mo_rules" "$mo_now"
  )
}
mo_run
eq "a part hung past three times its own length is cancelled" "1" "$(grep -c 'jobs/90011/cancel' "$mo_dir/calls")"
eq "and, once the cancel has ended, started again, once" "1" "$(grep -c 'jobs/90011/rerun' "$mo_dir/calls")"
eq "the drain says so" "1" "$(grep -c 'queue-console) part of the check on main has run 36 minutes' "$mo_dir/said")"
eq "and the Queue tab too, for a builder who never reads the log" "1" "$(grep -c 'queue-console) part' "$mo_dir/notice")"
eq "the run and part are kept, so a second hang in the same run is left for a person" "1" "$(grep -c '^9001	tests (queue-console)' "$mo_dir/overrun.tsv")"
mo_run
eq "a part already started again once is never rescued twice in the same run" "1 1" "$(grep -c 'jobs/90011/cancel' "$mo_dir/calls") $(grep -c 'jobs/90011/rerun' "$mo_dir/calls")"
# overrun_finish on its own: a cancel still ending is tried again at the next call, never dropped.
of_dir=$(mktemp -d); of_status=in_progress
( gh() { case "$*" in *"--jq .status"*) echo "$of_status" ;; *"/rerun"*) echo rerun >> "$of_dir/calls" ;; esac; }
  gh_write() { gh "$@"; echo "$*" >> "$of_dir/calls"; }; say() { :; }
  overrun_pending=' 777'; overrun_finish; echo "$overrun_pending" > "$of_dir/pending-1"
  of_status=completed; overrun_finish; echo "$overrun_pending" > "$of_dir/pending-2" )
eq "a cancel still ending is left pending, not dropped" " 777" "$(cat "$of_dir/pending-1")"
eq "once it has ended, the job starts again and is no longer pending" "1 " "$(grep -c 'jobs/777/rerun' "$of_dir/calls") $(cat "$of_dir/pending-2")"
eq "the drain's own rescue checks main's overrun every round, before the place order's gate" "1" "$(grep -c '^  main_overrun_rescue "\$rules"' "$root/templates/scripts/ci/queue/rescue.sh")"
eq "the wait for a quiet main checks it too, at every poll" "1" "$(sed -n '/^wait_quiet_main()/,/^}/p' "$root/templates/scripts/ci/queue/quiet-main.sh" | grep -c 'main_overrun_rescue "\$rules" "\$q_now"')"
# One full check of main at a time (#6128, undoing #3092 on purpose): a landing's and the backstop's share a group, the
# hourly quiet-time look, which mostly skips, never pushes one out, and the backstop's text is the gate's own name for it.
for mo_f in "$root/../.github/workflows/ci.yml" "$root/templates/.github/workflows/ci.yml"; do
  eq "a landing's check of main and the two-hourly backstop share one group, the hourly look keeps its own" "1 0 1" "$(grep -cF "|| (github.event_name == 'workflow_dispatch' || github.event.schedule == '15 */2 * * *') && 'gate-main' || 'gate' }}" "$mo_f") $(grep -c "format('gate-{0}', github.sha)" "$mo_f") $(grep -c "GATE_BACKSTOP_CRON: '15 \*/2 \* \* \*'" "$mo_f")"
done
eq "a pull request's newer run cancels its older one, a newer send for one change the older send, and a newer one on a branch the older; nothing else does" "2 2" "$(grep -cF "cancel-in-progress: \${{ github.event_name == 'pull_request' || (github.event_name == 'workflow_dispatch' && (inputs.pr != '' || github.ref_name != github.event.repository.default_branch)) }}" "$root/../.github/workflows/ci.yml" "$root/templates/.github/workflows/ci.yml" | awk -F: '{ s += $NF } END { print s }') $(grep -c 'cancel-in-progress:' "$root/../.github/workflows/ci.yml" "$root/templates/.github/workflows/ci.yml" | awk -F: '{ s += $NF } END { print s }')"
eq "the plugin's own copies of the rescue and the wait for a quiet main match the project's" "same same" "$(cmp -s "$root/templates/scripts/ci/queue/rescue.sh" "$root/../scripts/ci/queue/rescue.sh" && echo same || echo differ) $(cmp -s "$root/templates/scripts/ci/queue/quiet-main.sh" "$root/../scripts/ci/queue/quiet-main.sh" && echo same || echo differ)"

