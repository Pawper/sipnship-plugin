section 'the CI template is three jobs on a pull request, and the screens job where mocks have routes'
. "$root/scripts/sync/sync-lib.sh"
ciy=$(cat "$root/templates/.github/workflows/ci.yml")
eq "its jobs" "gate
checks
classify
app
tests
tests-linux
screens
ci-passed
dispatched
full
report-red
report-green" "$(workflow_jobs "$ciy")"
eq "CI passed waits on checks, classify, app, tests, the Linux tests and screens" "1" "$(printf '%s\n' "$ciy" | grep -c 'needs: \[checks, classify, app, tests, tests-linux, screens]')"
eq "one checkout in gate, checks, classify, app, tests, the Linux tests, screens, CI passed, dispatched, full and report-red and report-green" "12" "$(printf '%s\n' "$ciy" | grep -c 'uses: actions/checkout@v4')"
eq "a newer push cancels an older pull request run, and a newer send for one change the older send, never a gate" "1" "$(printf '%s\n' "$ciy" | grep -cF "cancel-in-progress: \${{ github.event_name == 'pull_request' || (github.event_name == 'workflow_dispatch' && (inputs.pr != '' || github.ref_name != github.event.repository.default_branch)) }}")"
eq "nothing else is ever cancelled by a newer run" "1" "$(printf '%s\n' "$ciy" | grep -c 'cancel-in-progress:')"
eq "a run dispatched on a branch other than the default one is replaced by a newer one there (#3659)" "1" "$(printf '%s\n' "$ciy" | grep -cF "github.ref_name != github.event.repository.default_branch && format('ref-{0}', github.ref_name)")"
eq "gate runs share one group" "1" "$(printf '%s\n' "$ciy" | grep -c "|| 'gate' }}")"
eq "every rule script still runs" "8" "$(for f in classify.sh line-endings.sh status/check.sh numbering-check.sh spec-check.sh setup-check.sh shared-check.sh delete-check.sh; do printf '%s\n' "$ciy" | grep -q "$f" && echo x; done | grep -c x)"
eq "the env check still runs" "1" "$(printf '%s\n' "$ciy" | grep -c 'client-env-check.sh')"

