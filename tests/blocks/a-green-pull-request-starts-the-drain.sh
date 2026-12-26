section 'a green pull request starts the drain'
qd_wf="$root/templates/.github/workflows/queue-drain.yml"
qd_live=$(grep -v '^ *#' "$qd_wf")
eq "the drain also starts when the CI workflow completes" "1 1" "$(printf '%s\n' "$qd_live" | grep -c '^  workflow_run:') $(printf '%s\n' "$qd_live" | grep -c '^    workflows: \[CI\]$')"
eq "on completed only" "1" "$(printf '%s\n' "$qd_live" | grep -c '^    types: \[completed\]$')"
eq "both jobs run for it only when a pull request's run finished" "2 2" "$(printf '%s\n' "$qd_live" | grep -c "github.event.workflow_run.event == 'pull_request'") $(printf '%s\n' "$qd_live" | grep -c "contains(fromJSON('\[\"failure\", \"cancelled\", \"timed_out\"\]'), github.event.workflow_run.conclusion)")"
# A cancelled pull request run starts no drain (each took a runner to
# be cancelled by the group); a green one does, and so does a batch's run
# whatever it ended as, since only the drain finishes a batch. Never a skipped one.
eq "a green or red run, or a batch's run ending, starts a drain; cancelled and skipped start none" "2 2 0" "$(printf '%s\n' "$qd_live" | grep -c "github.event.workflow_run.conclusion == 'success'") $(printf '%s\n' "$qd_live" | grep -c "startsWith(github.event.workflow_run.head_branch, 'batch-')") $(printf '%s\n' "$qd_live" | grep -c "skipped")"
eq "the schedule and the manual start stay" "1 1" "$(printf '%s\n' "$qd_live" | grep -c 'cron: "7 \*/2 \* \* \*"') $(printf '%s\n' "$qd_live" | grep -c '^  workflow_dispatch:')"
eq "the recent-drain skip applies to the schedule only, so a green check is never skipped" "1 1 1 1" "$(printf '%s\n' "$qd_live" | grep -c 'if \[ -n "\$last_s" \] && \[ "\$RUN_KIND" = schedule \]') $(printf '%s\n' "$qd_live" | grep -c 'if \[ "\$RUN_KIND" = schedule \]; then') $(printf '%s\n' "$qd_live" | grep -c "^          RUN_KIND: .*inputs.scheduled == 'true'.*'schedule' || github.event_name }}$") $(printf '%s\n' "$qd_live" | grep -c 'case "\$RUN_KIND" in schedule')"
eq "the one-drain group still never cancels" "1 1" "$(printf '%s\n' "$qd_live" | grep -c "^  group: .*|| 'queue-drain' }}$") $(printf '%s\n' "$qd_live" | grep -c 'cancel-in-progress: false')"
eq "it never runs hosted" "0" "$(printf '%s\n' "$qd_live" | grep -c 'ubuntu-latest\|macos-latest')"

