section 'one part a run and the sign off reads them all'
# scripts/ci/dispatched-run.sh with --part, as ci.yml's dispatched job calls
# it when the runner line places a change's parts side by side: from a copy of
# the dispatched ref's scripts/ci, in a checkout of that ref with an origin,
# from a set -e shell. Each part's word goes on the head under its own name,
# never "CI passed"; the quick checks' run first says every other part the
# change needs and the count; the sign-off reads them and says "CI passed".
pb_dir=$(mktemp -d "$root/../.scratch/pb.XXXXXX")
mkdir -p "$pb_dir/bin" "$pb_dir/line-ci" "$pb_dir/seed/scripts/ci" "$pb_dir/seed/.github/workflows"
# gh: a pull request reads as its head, repositories, branches, labels, title
# and body; the words on a commit come from PB_STATES ("NAME<TAB>STATE<TAB>
# ADDRESS" a line, the newest of each), as names alone or whole as asked;
# each word posted is logged as "NAME|STATE|DESCRIPTION|ADDRESS".
cat > "$pb_dir/bin/gh" <<'PBGHEOF'
#!/bin/sh
case "$*" in
  *"commits/${PB_OLD_SHA:-none}/status"*) printf '%s' "${PB_OLD_STATES:-}"; exit 0 ;;
  *pulls/*) printf '%s\no/r\no/r\nmain\nchange\n\nRaised beds\nCloses #1\n' "$PB_HEAD"; exit 0 ;;
  *commits/*/status*)
    [ "${PB_READ_FAIL:-0}" = 1 ] && exit 1
    case "$*" in *@tsv*) printf '%s' "${PB_STATES:-}" ;; *) printf '%s' "${PB_STATES:-}" | cut -f1 ;; esac
    exit 0 ;;
  *statuses/*)
    st=""; cx=""; ds=""; ur=""
    for a in "$@"; do case "$a" in state=*) st=${a#state=} ;; context=*) cx=${a#context=} ;; description=*) ds=${a#description=} ;; target_url=*) ur=${a#target_url=} ;; esac; done
    printf '%s|%s|%s|%s\n' "$cx" "$st" "$ds" "$ur" >> "$PB_LOG"; exit 0 ;;
esac
exit 0
PBGHEOF
chmod +x "$pb_dir/bin/gh"
for f in dispatched-run.sh dispatched-part.sh job-run.mjs job-run-read.mjs; do cp "$root/templates/scripts/ci/$f" "$pb_dir/line-ci/$f"; done
printf '#!/bin/sh\nprintf "%%s\\n" "${PB_CLASSES:-scripts}"\n' > "$pb_dir/line-ci/classify.sh"
printf '#!/bin/sh\nprintf "%%s\\n" "${PB_MATRIX:-[]}"\n' > "$pb_dir/line-ci/test-parts.sh"
printf 'full_run_decide() { echo "${PB_FULL:-no}"; }\n' > "$pb_dir/line-ci/gate-lib.sh"
# The project's own parts on the merge: the quick checks pass, the test part
# "beds" passes (PB_BEDS=1 fails it), and the app's build names itself.
printf '#!/bin/sh\nexit 0\n' > "$pb_dir/seed/scripts/ci/checks-local.sh"
# PB_SEEN names a file for the names of the settings the test part was given,
# PB_BASE one for the commit of main it ran on.
printf '#!/bin/sh\n[ -z "${PB_SEEN:-}" ] || env | sed "s/=.*//" | sort > "$PB_SEEN"\n[ -z "${PB_BASE:-}" ] || git rev-parse HEAD^1 > "$PB_BASE"\n[ "$2" = beds ] || exit 2\nexit "${PB_BEDS:-0}"\n' > "$pb_dir/seed/scripts/ci/test-parts.sh"
printf '#!/bin/sh\necho "$1" >> "$PB_JOBS"\n' > "$pb_dir/seed/scripts/ci/job-step.sh"
cat > "$pb_dir/seed/.github/workflows/ci.yml" <<'PBCIEOF'
on:
  pull_request:
defaults:
  run:
    shell: sh -e {0}
jobs:
  checks:
    if: github.event_name == 'pull_request' && vars.CI_LINE != 'on'
    steps:
      - run: echo rules
  classify:
    if: github.event_name == 'pull_request' && vars.CI_LINE != 'on'
    outputs:
      classes: ${{ steps.classes.outputs.classes }}
      parts: ${{ steps.classes.outputs.parts }}
      full: ${{ steps.classes.outputs.full }}
    steps:
      - id: classes
        run: |
          classes=$(sh scripts/ci/classify.sh "HEAD^1" "${{ github.sha }}")
          echo "classes=$classes" >> "$GITHUB_OUTPUT"
          . scripts/ci/gate-lib.sh
          echo "full=$(full_run_decide x x "$classes")" >> "$GITHUB_OUTPUT"
          echo "parts=$(sh scripts/ci/test-parts.sh matrix "$classes")" >> "$GITHUB_OUTPUT"
  app:
    needs: classify
    if: github.event_name == 'pull_request' && needs.classify.outputs.full == 'yes' && contains(needs.classify.outputs.classes, 'app')
    steps:
      - name: The production build
        run: sh scripts/ci/job-step.sh "app ${{ github.event.pull_request.number }}"
  tests:
    needs: [gate, classify]
    if: ${{ !cancelled() && (needs.classify.outputs.parts || needs.gate.outputs.parts || '[]') != '[]' }}
    steps:
      - run: echo parts
PBCIEOF
(
  git init -q --bare "$pb_dir/origin.git"
  cd "$pb_dir/seed" && git init -q -b main . && git config user.email t@example.com && git config user.name t
  echo beds > plan.txt && git add -A && git commit -q -m base && git remote add origin "$pb_dir/origin.git"
  git checkout -q -b change && echo soil > soil.txt && git add soil.txt && git commit -q -m soil
  git push -q origin change:refs/pull/7/head && git checkout -q main && git push -q origin main
  git tag sent && echo water > water.txt && git add water.txt && git commit -q -m water && git push -q origin main
  git clone -q "$pb_dir/origin.git" "$pb_dir/repo"
) >/dev/null 2>&1
pb_head=$(git -C "$pb_dir/seed" rev-parse change)
# Main when the line sent the change's first part, and main now, moved on since.
pb_sent=$(git -C "$pb_dir/seed" rev-parse sent)
pb_main=$(git -C "$pb_dir/seed" rev-parse main)
pb_url="https://github.com/o/r/actions/runs/900"
pb_runs="https://github.com/o/r/actions/runs/"
pb_tab=$(printf '\t')
# pb_run ARGS... -- [VAR=VALUE ...]: "CODE|WORD;WORD;..." as the job would end.
# An empty argument does not survive this harness, so the parts word the
# job passes beside --part (ignored there) is "none" here.
pb_run() {
  : > "$pb_dir/log"; : > "$pb_dir/jobs"
  (
    set -e
    # A stand-in run is given only what its case names, never what the job running this test was handed: a pull
    # request's own checks job has a BASE of its own, and a sent run has all of these.
    unset BASE HEAD PR PARTS PART RUN_URL
    cd "$pb_dir/repo"
    export PATH="$pb_dir/bin:$PATH" PB_LOG="$pb_dir/log" PB_HEAD="$pb_head" PB_JOBS="$pb_dir/jobs" DISPATCHED_STATE="$pb_dir/state"
    pb_args=""
    while [ "$#" -gt 0 ] && [ "$1" != -- ]; do pb_args="$pb_args$1
"; shift; done
    [ "$#" -eq 0 ] || shift
    for kv in "$@"; do export "$kv"; done
    code=0
    set -f
    IFS='
'
    sh "$pb_dir/line-ci/dispatched-run.sh" $pb_args >/dev/null 2>&1 || code=$?
    printf '%s|%s' "$code" "$(tr '\n' ';' < "$PB_LOG")"
  )
}
eq "the quick checks' run says every other part the change needs, naming no run, then its own result with the count" \
  "0|CI part: checks|pending|Running this part|$pb_url;CI part: beds|pending|Waiting for a machine in line|;CI part: app|pending|Waiting for a machine in line|;CI part: checks|pending|Running the quick checks (3 parts in all)|$pb_url;CI part: checks|success|Passed: checks (3 parts in all)|$pb_url;" \
  "$(pb_run --part checks 7 none "$pb_url" -- PB_FULL=yes PB_CLASSES=app 'PB_MATRIX=["beds"]')"
eq "a part that already has its own word is not said again" \
  "0|CI part: checks|pending|Running this part|$pb_url;CI part: checks|pending|Running the quick checks (2 parts in all)|$pb_url;CI part: checks|success|Passed: checks (2 parts in all)|$pb_url;" \
  "$(pb_run --part checks 7 none "$pb_url" -- 'PB_MATRIX=["beds"]' "PB_STATES=CI part: beds${pb_tab}success${pb_tab}${pb_runs}901")"
eq "a change that needs only the quick checks says one part in all" \
  "0|CI part: checks|pending|Running this part|$pb_url;CI part: checks|pending|Running the quick checks (1 part in all)|$pb_url;CI part: checks|success|Passed: checks (1 part in all)|$pb_url;" \
  "$(pb_run --part checks 7 none "$pb_url")"
eq "the quick checks' run that cannot read the words on the commit ends in an error, never a green with parts unsaid" \
  "1|CI part: checks|pending|Running this part|$pb_url;CI part: checks|error|Could not say on the commit which parts this change needs; run it again.|$pb_url;" \
  "$(pb_run --part checks 7 none "$pb_url" -- 'PB_MATRIX=["beds"]' PB_READ_FAIL=1)"
eq "a test part runs alone and says its result under its own name, never as CI passed" \
  "0|CI part: beds|pending|Running this part|$pb_url;CI part: beds|success|Passed: beds|$pb_url;" \
  "$(pb_run --part beds 7 none "$pb_url" -- 'PB_MATRIX=["beds"]')"
eq "a run of one part gives the part none of the sending's settings, the run's own or its sign-in" \
  "0|CI part: beds|pending|Running this part|$pb_url;CI part: beds|success|Passed: beds|$pb_url;|0" \
  "$(pb_run --part beds 7 none "$pb_url" -- 'PB_MATRIX=["beds"]' "PB_SEEN=$pb_dir/seen" PR=7 PARTS= PART=beds "HEAD=$pb_head" "RUN_URL=$pb_url" GH_TOKEN=garden-key GH_REPO=maya/rooftop-garden)|$(grep -cxE 'PR|PARTS|PART|HEAD|BASE|RUN_URL|GH_TOKEN|GH_REPO|SECRETS_JSON|VARS_JSON|JOB_.*|CHECKS_LOCAL_BODY|CHECKS_LOCAL_OFFLINE' "$pb_dir/seen")"
eq "a test part that fails says so under its own name" \
  "1|CI part: beds|pending|Running this part|$pb_url;CI part: beds|failure|Failed: beds. Passed: none.|$pb_url;" \
  "$(pb_run --part beds 7 none "$pb_url" -- 'PB_MATRIX=["beds"]' PB_BEDS=1)"
eq "the app's build runs alone as the workflow writes it" \
  "0|CI part: app|pending|Running this part|$pb_url;CI part: app|success|Passed: app|$pb_url;|app 7;" \
  "$(pb_run --part app 7 none "$pb_url" -- PB_FULL=yes PB_CLASSES=app)|$(tr '\n' ';' < "$pb_dir/jobs")"
eq "a part the change does not need passes with nothing run" \
  "0|CI part: app|pending|Running this part|$pb_url;CI part: app|success|Not needed by this change, so nothing was run.|$pb_url;|" \
  "$(pb_run --part app 7 none "$pb_url")|$(cat "$pb_dir/jobs")"
pb_green="CI part: checks${pb_tab}success${pb_tab}${pb_runs}900
CI part: beds${pb_tab}success${pb_tab}${pb_runs}901
CI part: app${pb_tab}success${pb_tab}${pb_runs}902"
eq "the sign-off says CI passed only when every part the change needs passed on its head" \
  "0|CI passed|pending|Reading the result of each part|$pb_url;CI passed|success|Passed: checks beds app.|$pb_url;" \
  "$(pb_run --part signoff 7 none "$pb_url" -- PB_FULL=yes PB_CLASSES=app 'PB_MATRIX=["beds"]' "PB_STATES=$pb_green")"
pb_signoff="1|CI passed|pending|Reading the result of each part|$pb_url;CI passed"
eq "a part that failed and one that did not finish each fail CI passed, by name" \
  "$pb_signoff|failure|Failed: beds. Did not finish: app. Passed: checks.|$pb_url;" \
  "$(pb_run --part signoff 7 none "$pb_url" -- PB_FULL=yes PB_CLASSES=app 'PB_MATRIX=["beds"]' "PB_STATES=CI part: checks${pb_tab}success${pb_tab}${pb_runs}900
CI part: beds${pb_tab}failure${pb_tab}${pb_runs}901
CI part: app${pb_tab}error${pb_tab}${pb_runs}902")"
eq "a part the change needs and the line never sent, or still waiting, fails CI passed, so it is never skipped unseen; the waiting one is said not run" \
  "1|CI passed|pending|Reading the result of each part|$pb_url;CI part: beds|error|Not run: this change's checks ended without it|$pb_url;CI passed|failure|Never ran: beds app. Passed: checks.|$pb_url;" \
  "$(pb_run --part signoff 7 none "$pb_url" -- PB_FULL=yes PB_CLASSES=app 'PB_MATRIX=["beds"]' "PB_STATES=CI part: checks${pb_tab}success${pb_tab}${pb_runs}900
CI part: beds${pb_tab}pending${pb_tab}${pb_tab}Waiting for a machine in line")"
eq "a part whose own run found it not needed counts as never run when the sign-off needs it" \
  "$pb_signoff|failure|Never ran: beds. Passed: checks.|$pb_url;" \
  "$(pb_run --part signoff 7 none "$pb_url" -- 'PB_MATRIX=["beds"]' "PB_STATES=CI part: checks${pb_tab}success${pb_tab}${pb_runs}900${pb_tab}Passed: checks (2 parts in all)
CI part: beds${pb_tab}success${pb_tab}${pb_runs}901${pb_tab}Not needed by this change, so nothing was run.")"
eq "a part running on a machine is never said not run" \
  "$pb_signoff|failure|Never ran: beds. Passed: checks.|$pb_url;" \
  "$(pb_run --part signoff 7 none "$pb_url" -- 'PB_MATRIX=["beds"]' "PB_STATES=CI part: checks${pb_tab}success${pb_tab}${pb_runs}900
CI part: beds${pb_tab}pending${pb_tab}${pb_runs}901${pb_tab}Running this part")"
eq "a green word from anywhere but this repository's own runs counts for nothing" \
  "$pb_signoff|failure|Never ran: beds. Passed: checks.|$pb_url;" \
  "$(pb_run --part signoff 7 none "$pb_url" -- 'PB_MATRIX=["beds"]' "PB_STATES=CI part: checks${pb_tab}success${pb_tab}${pb_runs}900
CI part: beds${pb_tab}success${pb_tab}https://example.com/o/r/actions/runs/1")"
eq "a sign-off that cannot read the parts' results is an error, never a green" \
  "$pb_signoff|error|Could not read the result of each part; run it again.|$pb_url;" \
  "$(pb_run --part signoff 7 none "$pb_url" -- PB_READ_FAIL=1)"
eq "a part's name with odd characters is refused before anything is said" "2|" "$(pb_run --part 'be ds' 7 none "$pb_url")"
mkdir -p "$pb_dir/hung/dispatched-7-beds" && printf '%s\n' "$pb_head" > "$pb_dir/hung/dispatched-7-beds/sha"
eq "a part's run that ended before its result leaves an error under the part's own name" \
  "1|CI part: beds|error|The run ended before it reached a verdict; run it again.|$pb_url;" \
  "$(pb_run --ended --part beds 7 "$pb_url" -- "DISPATCHED_STATE=$pb_dir/hung")"
eq "one run that names needed still runs every part in turn and says CI passed at the end" \
  "0|CI passed|pending|Running the checks this change needs|$pb_url;CI passed|success|Passed: checks beds|$pb_url;" \
  "$(pb_run 7 needed "$pb_url" -- 'PB_MATRIX=["beds"]')"
# One base for every part of one sending: a part joins the change with the
# commit of main the line named for it, never main as it is when its run starts.
eq "a part with a base named joins the change with that commit of main, and its words say it" \
  "0|CI part: beds|pending|Running this part|$pb_url#on-$pb_sent;CI part: beds|success|Passed: beds|$pb_url#on-$pb_sent;|$pb_sent" \
  "$(pb_run --part beds 7 none "$pb_url" -- 'PB_MATRIX=["beds"]' "BASE=$pb_sent" "PB_BASE=$pb_dir/base")|$(cat "$pb_dir/base")"
eq "with none named, it joins main as it is now" "$pb_main" "$(pb_run --part beds 7 none "$pb_url" -- 'PB_MATRIX=["beds"]' "PB_BASE=$pb_dir/base" >/dev/null; cat "$pb_dir/base")"
eq "a base main does not hold is an error, and nothing runs" \
  "1|CI part: beds|pending|Running this part|$pb_url#on-$pb_head;CI part: beds|error|Could not find the version of main this change is checked against; run it again.|$pb_url#on-$pb_head;" \
  "$(pb_run --part beds 7 none "$pb_url" -- 'PB_MATRIX=["beds"]' "BASE=$pb_head")"
eq "a base that is not a commit's id is refused before anything is said" "2|" "$(pb_run --part beds 7 none "$pb_url" -- 'BASE=main; echo')"
pb_on="CI part: checks${pb_tab}success${pb_tab}${pb_runs}900#on-$pb_sent
CI part: beds${pb_tab}success${pb_tab}${pb_runs}901#on-"
eq "the sign-off says CI passed when every part was proved against the base of its sending" \
  "0|CI passed|pending|Reading the result of each part|$pb_url#on-$pb_sent;CI passed|success|Passed: checks beds.|$pb_url#on-$pb_sent;" \
  "$(pb_run --part signoff 7 none "$pb_url" -- 'PB_MATRIX=["beds"]' "BASE=$pb_sent" "PB_STATES=$pb_on$pb_sent")"
eq "and refuses a part proved against another commit of main, naming it" \
  "1|CI passed|pending|Reading the result of each part|$pb_url#on-$pb_sent;CI passed|failure|Checked against another version of main: beds. Passed: checks.|$pb_url#on-$pb_sent;" \
  "$(pb_run --part signoff 7 none "$pb_url" -- 'PB_MATRIX=["beds"]' "BASE=$pb_sent" "PB_STATES=$pb_on$pb_main")"
eq "the repository's copy of the part's script is the template's" "same" "$(if [ ! -f "$root/../scripts/ci/dispatched-part.sh" ] || cmp -s "$root/templates/scripts/ci/dispatched-part.sh" "$root/../scripts/ci/dispatched-part.sh"; then echo same; fi)"
# A part the line sent twice (GitHub held the first run): the run that starts after the other passed runs nothing and says
# no "pending", which would hide that pass (#6709). It says the same pass again from its own address, so the line hears
# the run it sent. The same for the sign-off and its "CI passed".
pb_had() { printf '%s%s%s%s%s#on-%s' "$1" "$pb_tab" "$2" "$pb_tab" "${pb_runs}801" "${3:-$pb_sent}"; }
pb_late() { pb_run --part "$1" 7 none "$pb_url" -- 'PB_MATRIX=["beds"]' "BASE=$pb_sent" "PB_STATES=$2"; }
pb_said() { case "$1" in *'|success|'*|*'|failure|'*|*'|pending|'*) echo ran ;; *) echo "$1" ;; esac; }
eq "a second run of a part that has passed on this head and base only says that pass again" \
  "0|CI part: beds|success|Passed: beds|$pb_url#on-$pb_sent;" "$(pb_late beds "$(pb_had 'CI part: beds' success)${pb_tab}Passed: beds")"
eq "so does a second sign-off after CI passed" "0|CI passed|success||$pb_url#on-$pb_sent;" "$(pb_late signoff "$(pb_had 'CI passed' success)")"
eq "a pass under a later pending is still a pass" "0|CI part: beds|success||$pb_url#on-$pb_sent;" "$(pb_late beds "$(pb_had 'CI part: beds' pending)
$(pb_had 'CI part: beds' success)")"
eq "a part whose newest result is red runs" "ran" "$(pb_said "$(pb_late beds "$(pb_had 'CI part: beds' failure)
$(pb_had 'CI part: beds' success)")")"
eq "a sign-off that answered red runs again" "ran" "$(pb_said "$(pb_late signoff "$(pb_had 'CI passed' failure)")")"
eq "a pass against another base does not count" "ran" "$(pb_said "$(pb_late beds "$(pb_had 'CI part: beds' success "$pb_main")")")"
eq "another part's pass does not count" "ran" "$(pb_said "$(pb_late beds "$(pb_had 'CI part: app' success)")")"
# The workflow: a part named makes the job's name carry it and the change,
# its own concurrency group, and both steps pass it on.
for pb_pair in "template:$root/templates/.github/workflows/ci.yml" "repository:$root/../.github/workflows/ci.yml"; do
  pb_label=${pb_pair%%:*}; pb_ci=${pb_pair#*:}
  [ -f "$pb_ci" ] || continue
  pb_job=$(awk '/^  dispatched:/{on=1; next} on && /^  [a-z]/{exit} on' "$pb_ci")
  eq "the dispatched job's name carries the part and the change, and both steps pass the part on ($pb_label)" "1 2 2" \
    "$(printf '%s\n' "$pb_job" | grep -cF "format('dispatched {2}({0}) for #{1}', inputs.part, inputs.pr, inputs.measure != '' && 'measure ' || '')") $(printf '%s\n' "$pb_job" | grep -cF 'PART: ${{ inputs.part }}') $(printf '%s\n' "$pb_job" | grep -cF '${PART:+--part "$PART"}')"
  eq "a dispatch names the base every part joins, and the run is handed it ($pb_label)" "1 1" \
    "$(awk '/^  workflow_dispatch:/{on=1} on && /^      base:$/{n++} /^env:/{on=0} END{print n+0}' "$pb_ci") $(printf '%s\n' "$pb_job" | grep -cF 'BASE: ${{ inputs.base }}')"
  eq "a sign-off fetches the dispatched ref's history alone, and any other run everything ($pb_label)" "1" \
    "$(printf '%s\n' "$pb_job" | grep -cF "fetch-depth: \${{ inputs.part == 'signoff' && 1000000 || 0 }}")"
  eq "a run of one part is replaced only by a newer one of the same part ($pb_label)" "1" "$(grep -cF "format('line-{0}{1}{2}', inputs.pr, inputs.part != '' && format('-{0}', inputs.part) || '', inputs.measure != '' && '-measure' || '')" "$pb_ci")"
done
# After a fix (spec 009 rule 2): a test part that passed on the commit before
# and whose files the fix did not change is carried over, not run again. Read
# from the trusted copy's own classes.txt and lib.sh.
cp "$root/templates/scripts/ci/lib.sh" "$root/templates/scripts/ci/reach-lib.sh" "$pb_dir/line-ci/"
printf 'ci scripts/ci/*\nbeds beds/*\ndocs docs/*\n!parts beds,ci beds=true\n!parts gates gate=true\n' > "$pb_dir/line-ci/classes.txt"
# pb_fix PATH: the change gets one more commit that writes PATH, on top of what it had.
pb_fix() {
  (
    cd "$pb_dir/seed" && git checkout -q change && mkdir -p "$(dirname "$1")" && echo "$1" >> "$1" && git add -A && git commit -q -m fix && git push -q origin change:refs/pull/7/head && git checkout -q main
  ) >/dev/null 2>&1
  pb_old=$pb_head
  pb_head=$(git -C "$pb_dir/seed" rev-parse change)
}
pb_fix docs/notes.md
# pb_before STATE BASE [ADDRESS] [WORD]: the word the commit before has for the part "beds".
pb_before() { printf 'CI part: beds%s%s%s%s#on-%s%s%s' "$pb_tab" "$1" "$pb_tab" "${3:-${pb_runs}801}" "$2" "$pb_tab" "${4:-Passed: beds}"; }
# pb_carry WORD: the quick checks' run over that word; what it says for "beds".
pb_carry() {
  pb_run --part checks 7 none "$pb_url" -- 'PB_MATRIX=["beds"]' "PB_OLD_SHA=$pb_old" "PB_OLD_STATES=$1" ${2:+"$2"} |
    tr ';' '\n' | grep '^CI part: beds|' | cut -d'|' -f2,3
}
pb_waits="pending|Waiting for a machine in line"
pb_carried="success|Carried over from $(printf '%s' "$pb_old" | cut -c1-9): it passed there, and the fix changed none of its files."
eq "a part that passed before and whose files the fix left alone is carried over" "$pb_carried" "$(pb_carry "$(pb_before success "$pb_main")")"
eq "main moved in a file no class names since it passed, so it runs" "$pb_waits" "$(pb_carry "$(pb_before success "$pb_sent")")"
eq "a part that failed before runs" "$pb_waits" "$(pb_carry "$(pb_before failure "$pb_main")")"
eq "a part that did not finish before runs" "$pb_waits" "$(pb_carry "$(pb_before error "$pb_main")")"
eq "a pass that ran nothing carries nothing" "$pb_waits" "$(pb_carry "$(pb_before success "$pb_main" "" "Not needed by this change, so nothing was run.")")"
eq "a pass from anywhere but this repository's runs carries nothing" "$pb_waits" "$(pb_carry "$(pb_before success "$pb_main" https://example.com/o/r/actions/runs/1)")"
eq "a pass that names no base carries nothing" "$pb_waits" "$(pb_carry "CI part: beds${pb_tab}success${pb_tab}${pb_runs}801${pb_tab}Passed: beds")"
eq "a full run carries nothing" "$pb_waits" "$(pb_carry "$(pb_before success "$pb_main")" PB_FULL=yes)"
pb_fix beds/row.txt
eq "a fix in the part's own files runs it" "$pb_waits" "$(pb_carry "$(pb_before success "$pb_main")")"
pb_fix scripts/ci/check.sh
eq "a fix to the checks themselves runs every part" "$pb_waits" "$(pb_carry "$(pb_before success "$pb_main")")"
eq "the sign-off names what it carried over" \
  "0|CI passed|pending|Reading the result of each part|$pb_url;CI passed|success|Carried over from before: beds. Passed: checks.|$pb_url;" \
  "$(pb_run --part signoff 7 none "$pb_url" -- 'PB_MATRIX=["beds"]' "PB_STATES=CI part: checks${pb_tab}success${pb_tab}${pb_runs}900
CI part: beds${pb_tab}success${pb_tab}${pb_runs}901${pb_tab}Carried over from abc123456: it passed there, and the fix changed none of its files.")"
mv "$pb_dir" "$pb_dir.done"

# A run that only measures has a name of its own, so no result is read from it and no landing stops it, and it posts
# nothing on the commit (#7198).
eq "a measuring run reports nothing, in both copies" "1 1" "$(grep -cF '[ -z "$measure" ] || return 0' "$root/../scripts/ci/dispatched-run.sh") $(grep -cF '[ -z "$measure" ] || return 0' "$root/templates/scripts/ci/dispatched-run.sh")"
