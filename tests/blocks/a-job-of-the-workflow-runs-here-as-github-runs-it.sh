section 'a job of the workflow runs here as github runs it'
# scripts/ci/job-run.mjs: a dispatched run carries a job of the change's own
# run (the app's build, the screens) by running its steps here, read from the
# workflow as GitHub reads them. Each rule below is GitHub's own; anything it
# cannot read or take is refused, never guessed.
jr_dir=$(mktemp -d "$root/../.scratch/jr.XXXXXX")
mkdir -p "$jr_dir/work/beds"
jr_run="$root/templates/scripts/ci/job-run.mjs"
jr_eval() { ( export JOB_HEAD_REF=batch-tomatoes JOB_LABELS='ci:full,Seedlings' JOB_CLASSES='core app' JOB_FULL=yes; node "$jr_run" eval "$1" 2>&1 ); }
eq "contains reads a text without regard to case" "true" "$(jr_eval "contains(needs.classify.outputs.classes, 'APP')")"
eq "== reads two texts without regard to case" "true" "$(jr_eval "'Garden' == 'garden'")"
eq "|| and && give a value, not only true or false" "x|0" "$(jr_eval "'' || 'x'")|$(jr_eval "0 && 'x'")"
eq "a value that is not there is null, and null equals an empty text" "true" "$(jr_eval "steps.none.outputs.rendered == ''")"
eq "labels read as GitHub lists them" "ci:full,Seedlings" "$(jr_eval "join(github.event.pull_request.labels.*.name, ',')")"
eq "format, startsWith and fromJSON" "batch-1|true|beds" "$(jr_eval "format('{0}-{1}', 'batch', 1)")|$(jr_eval "startsWith(github.head_ref, 'Batch-')")|$(jr_eval "fromJSON('[\"beds\"]')[0]")"
eq "the switch of the line reads as off, as in the change's own run" "true" "$( (export JOB_VARS='{"CI_LINE":"on","SHADE":"cloth"}'; node "$jr_run" eval "vars.CI_LINE != 'on' && vars.SHADE == 'cloth'") )"
eq "a context this run does not have is refused" "2" "$(node "$jr_run" eval "matrix.part" >/dev/null 2>&1; echo $?)"
eq "a function it does not know is refused" "2" "$(node "$jr_run" eval "watered('beds')" >/dev/null 2>&1; echo $?)"
cat > "$jr_dir/ci.yml" <<'JREOF'
on:
  pull_request:
env:
  GARDEN: rooftop
defaults:
  run:
    shell: sh -e {0}
jobs:
  app:
    env:
      BED: ${{ format('{0}-beds', env.GARDEN) }}
    steps:
      - uses: actions/checkout@v4
      - id: plant
        name: Plant
        run: |
          echo "plant $BED $SEEDS ${KEY:-no-key} ${SECRETS_JSON:-}${JOB_SECRETS:-}" >> "$JR_LOG"
          echo "rows=3" >> "$GITHUB_OUTPUT"
          echo "SUN=full" >> "$GITHUB_ENV"
        env:
          SEEDS: ${{ needs.classify.outputs.classes }}
          KEY: ${{ secrets.WATER_KEY }}
      - name: Count the rows
        if: steps.plant.outputs.rows == '3'
        run: echo "rows ${{ steps.plant.outputs.rows }} $SUN" >> "$JR_LOG"
      - name: In the beds
        working-directory: beds
        run: echo "in $(basename "$PWD")" >> "$JR_LOG"
      - id: weed
        name: Weed
        continue-on-error: true
        run: exit 1
      - name: After weeding
        run: echo "after weeding ${{ steps.weed.outcome }} ${{ steps.weed.conclusion }}" >> "$JR_LOG"
      - name: Water
        run: |
          echo water >> "$JR_LOG"
          [ "${JR_DRY:-}" != 1 ]
      - name: Harvest
        run: echo harvest >> "$JR_LOG"
      - name: Say what failed
        if: failure()
        run: echo "said" >> "$JR_LOG"
      - name: Always
        if: always()
        run: echo always >> "$JR_LOG"
  fence:
    steps:
      - uses: actions/setup-node@v4
  wide:
    strategy:
      matrix:
        part: [a, b]
    steps:
      - run: echo nope
  reads:
    needs: app
    if: always()
    steps:
      - run: echo nope
JREOF
# jr_job JOB [VAR=VALUE ...]: "CODE|LOG".
jr_job() {
  : > "$jr_dir/log"
  jr_j=$1; shift
  (
    cd "$jr_dir/work" || exit 1
    export JR_LOG="$jr_dir/log" JOB_CLASSES=app 'JOB_SECRETS={"WATER_KEY":"k1"}' SECRETS_JSON=leak
    for kv in "$@"; do export "$kv"; done
    node "$jr_run" run "$jr_dir/ci.yml" "$jr_j" >/dev/null 2>&1
    printf '%s|%s' "$?" "$(tr '\n' ';' < "$jr_dir/log")"
  )
}
eq "a passing job: env at each level, secrets only where named, outputs and env passed on, working folder, continue-on-error, always()" \
  "0|plant rooftop-beds app k1 ;rows 3 full;in beds;after weeding failure success;water;harvest;always;" "$(jr_job app)"
eq "a failed step fails the job; the steps after it are skipped, but failure() and always() run" \
  "1|plant rooftop-beds app k1 ;rows 3 full;in beds;after weeding failure success;water;said;always;" "$(jr_job app JR_DRY=1)"
eq "a step that uses an action other than the checkout or the upload of images is refused, so the job is never carried in part" "2" "$(jr_job fence | cut -d'|' -f1)"
eq "a job of several parts side by side is refused" "2" "$(jr_job wide | cut -d'|' -f1)"
eq "a job it has not got is refused" "2" "$(jr_job compost | cut -d'|' -f1)"
cat > "$jr_dir/out.yml" <<'JROUTEOF'
jobs:
  app:
    outputs:
      rows: ${{ steps.plant.outputs.rows }}
    steps:
      - id: plant
        shell: sh -e {0}
        run: echo "rows=3" >> "$GITHUB_OUTPUT"
JROUTEOF
jr_outs() { ( cd "$jr_dir/work" && JOB_OUTPUTS="$jr_dir/out" node "$jr_run" run "$jr_dir/out.yml" app >/dev/null 2>&1; cat "$jr_dir/out" ); }
eq "the outputs of a job are written where asked" "rows=3" "$(jr_outs)"
# A step starts from what its job has in the change's own run: this run's
# settings for the change and its sign-in reach it only where the workflow names them.
cat > "$jr_dir/own.yml" <<'JROWNEOF'
jobs:
  app:
    steps:
      - shell: sh -e {0}
        run: echo "${GH_TOKEN:-}${GH_REPO:-}${JOB_PR:-}${JOB_SHA:-}${JOB_CLASSES:-}|$TOKEN|$PULL" >> "$JR_LOG"
        env:
          TOKEN: ${{ github.token }}
          PULL: ${{ github.event.pull_request.number }}
JROWNEOF
eq "a step sees neither this run's settings for the change nor its sign-in, unless its workflow names them" "|garden-key|41" "$( (cd "$jr_dir/work" && : > "$jr_dir/log" && JR_LOG="$jr_dir/log" GH_TOKEN=garden-key GH_REPO=maya/rooftop-garden JOB_PR=41 JOB_SHA=a41 JOB_CLASSES=app node "$jr_run" run "$jr_dir/own.yml" app >/dev/null 2>&1; tr -d '\n' < "$jr_dir/log") )"
eq "a needed job that waits on another job's results is refused, never guessed" "2" "$(node "$jr_run" parts "$jr_dir/ci.yml" >/dev/null 2>&1; echo $?)"
eq "a shell this run does not use is refused" "2" "$( (cd "$jr_dir/work" && JOB_SHELL=pwsh node "$jr_run" run "$jr_dir/ci.yml" app >/dev/null 2>&1; echo $?) )"
# The folder a run makes for its steps is removed when it ends, passed or failed.
mkdir -p "$jr_dir/tmp"
(cd "$jr_dir/work" && RUNNER_TEMP="$jr_dir/tmp" node "$jr_run" run "$jr_dir/own.yml" app >/dev/null 2>&1)
eq "a run leaves no folder of its own in the temporary folder" "0" "$(ls "$jr_dir/tmp" | wc -l | tr -d ' ')"
mv "$jr_dir" "$jr_dir.done"
