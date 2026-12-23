section 'the line lease is looked at in a small run of its own'
# .github/workflows/line-lease.yml: SipNShip's hold on the order of the checks
# is looked at every five minutes in a run of its own, apart from the queue's
# drain, and costs no machine while the line is off. Its own job is run here
# as GitHub runs it (scripts/ci/job-run.mjs), against a fake GitHub whose
# variables are files. Then scripts/ci/line-audit.sh: the nightly audit's
# words when the line is on and its order could not be given back.
la_dir=$(mktemp -d "$root/../.scratch/la.XXXXXX")
mkdir -p "$la_dir/bin" "$la_dir/vars" "$la_dir/work/sparse/scripts/ci/queue" # the job checks out into a folder of its own, sparse/
la_now=$(date -u +%s)
la_at() { date -u -d "@$((la_now + $1))" +%Y-%m-%dT%H:%M:%SZ; }
cat > "$la_dir/bin/gh" <<'LAGHEOF'
#!/bin/sh
args="$*"
printf 'call %s\n' "$args" >> "$LA_DIR/calls"
name=""; value=""
for a in "$@"; do case "$a" in name=*) name=${a#name=} ;; value=*) value=${a#value=} ;; esac; done
case "$args" in
  *"-X PATCH"*actions/variables/*|*"-X POST"*actions/variables*)
    [ "$GH_TOKEN" = queue ] || { echo "HTTP 403: Resource not accessible by integration" >&2; exit 1; }
    printf 'set %s %s\n' "$name" "$value" >> "$LA_DIR/log"; printf '%s' "$value" > "$LA_DIR/vars/$name"; exit 0 ;;
  *actions/variables/*)
    v=$(printf '%s' "$args" | sed 's#.*actions/variables/\([A-Z_]*\).*#\1#')
    [ -f "$LA_DIR/vars/$v" ] || { echo "HTTP 404: Not Found" >&2; exit 1; }
    cat "$LA_DIR/vars/$v"; exit 0 ;;
  *pulls?state=open*) exit 0 ;;
  *workflows/line-lease.yml/runs*)
    case "${LA_RUNS:-}" in
      missing) echo "HTTP 404: Not Found" >&2; exit 1 ;;
      broken) echo "HTTP 502: Bad Gateway" >&2; exit 1 ;;
    esac
    # Newest first: a skipped run (the switch was off then), then a finished look.
    [ -z "${LA_SKIPPED:-}" ] || printf 'skipped %s\n' "$LA_SKIPPED"
    [ -z "${LA_LAST:-}" ] || printf 'success %s\n' "$LA_LAST"
    exit 0 ;;
esac
echo "fake gh: no answer for $args" >&2
exit 1
LAGHEOF
chmod +x "$la_dir/bin/gh"
cp "$root/templates/scripts/ci/queue/line-lease.sh" "$root/templates/scripts/ci/queue/rules-line.sh" "$root/templates/scripts/ci/queue/rules-batch.sh" "$la_dir/work/sparse/scripts/ci/queue/"
cp "$root/templates/scripts/ci/line-audit.sh" "$la_dir/work/sparse/scripts/ci/"

for la_pair in "shipped:$root/templates/.github/workflows" "repository:$root/../.github/workflows"; do
  la_label=${la_pair%%:*}; la_wf=${la_pair#*:}/line-lease.yml
  [ -d "${la_pair#*:}" ] || continue
  eq "the look has a workflow of its own ($la_label)" "yes" "$([ -f "$la_wf" ] && echo yes)"
  [ -f "$la_wf" ] || continue
  eq "it looks every five minutes, and can be started by hand ($la_label)" "1 1" "$(grep -cF '    - cron: "2-59/5 * * * *"' "$la_wf") $(grep -c '^  workflow_dispatch:' "$la_wf")"
  eq "its job runs only while the switch is on or a hold is a time, so a project with the line off spends no machine ($la_label)" "1" "$(grep -cF "    if: vars.CI_LINE == 'on' || (vars.CI_LINE_UNTIL != '' && vars.CI_LINE_UNTIL != 'none')" "$la_wf")"
  eq "it waits behind no drain: a line of its own, and minutes, not an hour ($la_label)" "1 0 1" "$(grep -c '^  group: line-lease$' "$la_wf") $(grep -c 'queue-drain' "$la_wf") $(grep -c '^    timeout-minutes: 10$' "$la_wf")"
  eq "it may list the open changes and read their statuses, so the checks it gives back reach every change ($la_label)" "1 1 1" "$(grep -c '^  actions: write$' "$la_wf") $(grep -c '^  pull-requests: read$' "$la_wf") $(grep -c '^  statuses: read$' "$la_wf")"
  eq "it runs the queue's own way of giving the order back, with the queue's sign-ins, in the step for Windows and in the one for the rest ($la_label)" "2 2 2" "$(grep -c '^        run: sh scripts/ci/queue/line-lease.sh$' "$la_wf") $(grep -cF 'QUEUE_MERGE_TOKEN: ${{ secrets.QUEUE_TOKEN }}' "$la_wf") $(grep -cF 'QUEUE_APP_KEY: ${{ secrets.QUEUE_APP_KEY }}' "$la_wf")"
done
la_mine=$root/../.github/workflows/line-lease.yml
if [ -f "$la_mine" ]; then
  eq "the repository's copy is the shipped one with its machines and shell filled in" "same" "$( . "$root/scripts/sync/sync-lib.sh"; filled_text "$(cat "$root/templates/.github/workflows/line-lease.yml")" '[self-hosted, windows]' "'C:\PROGRA~1\Git\bin\bash.exe --noprofile --norc -eo pipefail {0}'" | cmp -s - "$la_mine" && echo same)"
fi
eq "the plugin ships the workflow, the audit's words and the job runner" "1 1 1 1" "$(grep -cx '.github/workflows/line-lease.yml' "$root/templates/OWNED.txt") $(grep -cx 'scripts/ci/line-audit.sh' "$root/templates/OWNED.txt") $(grep -cx 'scripts/ci/job-run.mjs' "$root/templates/OWNED.txt") $(grep -cx 'scripts/ci/job-run-read.mjs' "$root/templates/OWNED.txt")"
eq "the look's job says what it is for, in the words the dashboard shows" "1" "$(grep -c '^lease | ' "$root/templates/.github/jobs.txt")"

# The look itself: the workflow's own job, run as GitHub runs it.
# la_look SWITCH UNTIL: "LOG" after one look (an empty variable is unset).
la_look() {
  : > "$la_dir/log"
  rm -f "$la_dir/vars/CI_LINE" "$la_dir/vars/CI_LINE_UNTIL"
  [ -z "$1" ] || printf '%s' "$1" > "$la_dir/vars/CI_LINE"
  [ -z "$2" ] || printf '%s' "$2" > "$la_dir/vars/CI_LINE_UNTIL"
  (
    cd "$la_dir/work" || exit 1
    export PATH="$la_dir/bin:$PATH" LA_DIR="$la_dir" GH_REPO=maya/rooftop-garden GH_TOKEN=workflow JOB_SHELL='sh -e {0}' JOB_SECRETS='{"QUEUE_TOKEN":"queue"}'
    node "$root/templates/scripts/ci/job-run.mjs" run "$root/templates/.github/workflows/line-lease.yml" lease >/dev/null 2>&1
    printf '%s|%s' "$?" "$(tr '\n' ';' < "$la_dir/log")"
  )
}
eq "a hold that ran out: the look turns the switch off and clears the hold, so pushes start their own checks" "0|set CI_LINE off;set CI_LINE_UNTIL none;" "$(la_look on "$(la_at -900)")"
# While the switch stays on, the one write a look makes is the queue's own proof that it may write: a throwaway
# variable holding the time. Its time is left out here, so the line reads the same on every run.
la_plain() { sed 's/\(set CI_LINE_PROBE\) [^;]*;/\1;/'; }
eq "a hold still a time: the look leaves the switch and the hold as they are, and writes only its proof that it may write" "0|set CI_LINE_PROBE;" "$(la_look on "$(la_at 600)" | la_plain)"
eq "a switch set by hand with no hold is left as it is, with only that proof written" "0|set CI_LINE_PROBE;" "$(la_look on none | la_plain)"

# The nightly audit's words. la_audit SWITCH UNTIL [VAR=VALUE ...]: what it says.
la_audit() {
  : > "$la_dir/calls"
  la_sw=$1; la_until=$2; shift 2
  (
    export PATH="$la_dir/bin:$PATH" LA_DIR="$la_dir" GH_REPO=maya/rooftop-garden GH_TOKEN=workflow LINE_AUDIT_NOW="$la_now" LINE_SIGNIN=yes LA_LAST="$(la_at -300)" CI_LINE="$la_sw" CI_LINE_UNTIL="$la_until"
    for kv in "$@"; do export "$kv"; done
    sh -e "$la_dir/work/sparse/scripts/ci/line-audit.sh" 2>&1
  )
}
eq "a project whose switch is off hears nothing, and nothing is asked of GitHub" "|0" "$(la_audit off "$(la_at -9000)" LINE_SIGNIN=no LA_RUNS=missing)|$(grep -c . "$la_dir/calls")"
eq "nor one whose switch was never set" "|0" "$(la_audit "" "" LINE_SIGNIN=no)|$(grep -c . "$la_dir/calls")"
eq "on, held, with a sign-in and a recent look: nothing to say" "" "$(la_audit on "$(la_at 300)")"
eq "a hold that ran out a few minutes ago is the look's to handle, not the audit's" "" "$(la_audit on "$(la_at -300)")"
la_said=$(la_audit on "$(la_at -1500)")
eq "a hold that ran out and was not given back is said, with how long ago" "1 1" "$(printf '%s\n' "$la_said" | grep -c '^SipNShip keeps the order in which your build machines take checks, and:$') $(printf '%s\n' "$la_said" | grep -c '^- Its hold on the order ran out 25 minutes ago and the order was not given back, so new pushes may be waiting for checks nobody starts.$')"
eq "a hold that cannot be read is said as run out" "1" "$(la_audit on "after the tomatoes" | grep -c 'cannot be read, so it counts as run out')"
eq "a switch turned on by hand, with no hold, is said: nothing turns it off" "1 1" "$(la_audit on "" | grep -c 'turned on by hand') $(la_audit on none | grep -c 'turned on by hand')"
eq "no sign-in that may change the switch is said" "1" "$(la_audit on "$(la_at 300)" LINE_SIGNIN=no | grep -c '^- The queue has no sign-in that may change the project.s settings on GitHub')"
eq "a look that has not finished in half an hour is said, with how long" "1" "$(la_audit on "$(la_at 300)" "LA_LAST=$(la_at -2700)" | grep -c 'last finished a look 45 minutes ago')"
eq "a look that never finished is said" "1" "$(la_audit on "$(la_at 300)" LA_LAST= | grep -c 'has not finished a look in the last half hour')"
eq "a switch turned on less than half an hour ago: its looks have not had the time, so nothing is said of them" "" "$(la_audit on "$(la_at 300)" LA_LAST= "LA_SKIPPED=$(la_at -600)")"
eq "nor of an old look, while the switch has been on less than half an hour" "" "$(la_audit on "$(la_at 300)" "LA_LAST=$(la_at -7200)" "LA_SKIPPED=$(la_at -600)")"
eq "a switch turned on longer ago than that, with no look since: said" "1" "$(la_audit on "$(la_at 300)" LA_LAST= "LA_SKIPPED=$(la_at -3000)" | grep -c 'has not finished a look in the last half hour')"
eq "a look that is not set up is said" "1" "$(la_audit on "$(la_at 300)" LA_RUNS=missing | grep -c 'is not set up here')"
eq "a read GitHub refused says nothing about the look, and the audit goes on" "" "$(la_audit on "$(la_at 300)" LA_RUNS=broken)"
eq "the words name no setting, file or number a person would not know" "0" "$(la_audit on none LINE_SIGNIN=no LA_RUNS=missing | grep -c 'CI_LINE\|\.yml\|\.sh\|#[0-9]')"
for la_pair in "shipped:$root/templates/.github/workflows/audit.yml" "repository:$root/../.github/workflows/audit.yml"; do
  la_label=${la_pair%%:*}; la_wf=${la_pair#*:}; la_sh=${la_wf%/.github/workflows/audit.yml}/scripts/ci/nightly-audit.sh
  [ -f "$la_wf" ] || continue
  eq "the nightly audit says the line's words, reading the switch, the hold and the queue's sign-ins ($la_label)" "1 1 1 1 1" "$(grep -c 'sh scripts/ci/line-audit.sh)$' "$la_sh") $(grep -c 'if \[ -n "\$runnerline" \]; then body=' "$la_sh") $(grep -cF 'CI_LINE: ${{ vars.CI_LINE }}' "$la_wf") $(grep -cF 'CI_LINE_UNTIL: ${{ vars.CI_LINE_UNTIL }}' "$la_wf") $(grep -cF "LINE_SIGNIN: \${{ (secrets.QUEUE_TOKEN != '' || (secrets.QUEUE_APP_ID != '' && secrets.QUEUE_APP_KEY != '')) && 'yes' || steps.app.outputs.line || 'no' }}" "$la_wf")"
done
eq "the repository's copy of the audit's words is the shipped one" "same" "$([ -f "$root/../scripts/ci/line-audit.sh" ] || { echo same; exit 0; }; cmp -s "$root/templates/scripts/ci/line-audit.sh" "$root/../scripts/ci/line-audit.sh" && echo same)"
mv "$la_dir" "$la_dir.done"
