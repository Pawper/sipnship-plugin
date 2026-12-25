section 'a batch is gathered quickly and says what each step took'
# The sample project is Maya's rooftop-garden app: change #40 "Water the beds" is paused and green, #42 is not.
gt_q="$root/templates/scripts/ci/queue"
gt=$(mktemp -d); mkdir -p "$gt/q"
gt_run() { ( flaky_dir="$gt/q"; say() { echo "$*"; }; . "$gt_q/gather-time.sh"; eval "$1" ); }

# The gathering's own time: said once, kept in a file the Cost figures read, never a gate.
eq "the gathering says how long it took and keeps the number" "yes yes" "$(gt_run 'g_start=$(( $(date +%s) - 7 )); gather_done' | grep -c 'timing: the batch was gathered in [0-9]*s' | sed 's/1/yes/') $(case "$(cat "$gt/q/batch-gather.seconds")" in [7-9]|[1-9][0-9]) echo yes ;; *) echo no ;; esac)"
eq "a round's lap names the step and a plain number of seconds" "1" "$(gt_run 'gather_lap_reset; gather_lap "reading each open change"' | grep -c '^  timing: reading each open change took [0-9][0-9]*s$')"

# A paused or held change that once read green is not read again under the same head; every other read goes through.
gt_roll() {
  : > "$gt/reads"; rm -f "$gt/q/held-green.txt"
  ( flaky_dir="$gt/q"; . "$gt_q/gather-time.sh"
    pr_field() { echo "$GT_LABELS"; }
    pr_rollup() { echo "$1" >> "$gt/reads"; echo "${GT_ROLL:-green}"; }
    GT_LABELS=$1; GT_ROLL=${2:-green}; shift 2 2>/dev/null || true
    pr_rollup_kept 40 abc; pr_rollup_kept 40 abc ) | tr '\n' ' '
  printf '%s' "$(wc -l < "$gt/reads" | tr -d ' ')"
}
eq "a paused green change is read once for the same head" "green green 1" "$(gt_roll 'queue:paused' green)"
eq "a held green change is read once for the same head" "green green 1" "$(gt_roll 'state:ready,queue:hold' green)"
eq "a change that is neither is read every time" "green green 2" "$(gt_roll 'state:ready' green)"
eq "a paused change that is red is read every time" "red red 2" "$(gt_roll 'queue:paused' red)"
eq "a paused change that is still pending is read every time" "pending pending 2" "$(gt_roll 'queue:paused' pending)"

# Main's type-check is not run again for a main commit whose own checks passed; stale packages and a red read still check it.
gt_wt="$gt/wt"; git init -q "$gt_wt"; git -C "$gt_wt" -c user.name=t -c user.email=t@t commit -q --allow-empty -m one
gt_tc() {
  rm -f "$gt/q/base-checked"; : > "$gt/runs"
  ( flaky_dir="$gt/q"; . "$gt_q/tc-cache.sh"
    typecheck_ok() { echo run >> "$gt/runs"; return 0; }
    : > "$flaky_dir/modules.stale"
    [ "$1" != stale ] || echo "x: older" > "$flaky_dir/modules.stale"
    case "$1" in
      red) pr_rollup() { echo red; } ;;
      green|stale) pr_rollup() { echo green; } ;;
    esac
    tc_base_ok "$gt_wt" "a.ts" >/dev/null; echo "$?" ) | tr '\n' ' '
  printf '%s' "$(wc -l < "$gt/runs" | tr -d ' ')"
}
eq "main whose own checks passed is not type-checked again" "0 0" "$(gt_tc green)"
eq "main whose checks are red is type-checked" "0 1" "$(gt_tc red)"
eq "stale installed packages are type-checked whatever its checks said" "0 1" "$(gt_tc stale)"
eq "with no reading of checks at all it is type-checked as before" "0 1" "$(gt_tc none)"

# The release rule reads a version only for a change that touches the version file: a change that does not asks nobody.
eq "the release rule returns at once for a head whose version file is unchanged" "1" "$(grep -c 'diff --quiet "origin/\$base...\$rb_head" -- "\$rb_file"' "$gt_q/deploy.sh")"

# Wiring, and the project's copy matches the one every project gets.
eq "the queue loads the timing module, and the batch and the drain call it" "1 1 1 1 1 1" "$(grep -c 'queue/gather-time.sh' "$root/templates/scripts/ci/merge-queue.sh") $(grep -c 'gather_begin' "$gt_q/batch.sh") $(grep -c 'gather_done' "$gt_q/batch.sh") $(grep -c 'drain_read_open "\$listed"' "$root/templates/scripts/ci/merge-queue.sh") $(grep -c 'gather_lap_reset' "$root/templates/scripts/ci/merge-queue.sh") $(grep -c 'scripts/ci/queue/gather-time.sh' "$root/templates/OWNED.txt")"
eq "each step of the gathering has its own timing line" "yes" "$(for s in 'reading its labels' 'fetching its head' 'merging it' 'its test files' 'pushing the batch' 'opening it and asking for its run'; do grep -q "b_lap \"[^\"]*$s" "$gt_q/batch.sh" || echo no; done | grep -c no | sed 's/^0$/yes/')"
if [ -f "$root/../scripts/ci/queue/gather-time.sh" ]; then
  gt_diff=""
  for f in queue/gather-time.sh queue/batch.sh queue/tc-cache.sh queue/deploy.sh merge-queue.sh; do cmp -s "$root/templates/scripts/ci/$f" "$root/../scripts/ci/$f" || gt_diff="$gt_diff $f"; done
  eq "this project's copies are the plugin's" "" "$gt_diff"
fi
# The members' heads come in one fetch, and one already here is not asked for again (#6119).
pf_d=$(mktemp -d)
git init -q -b main "$pf_d/up" && git -C "$pf_d/up" -c user.email=a@b -c user.name=n commit -q --allow-empty -m one
git -C "$pf_d/up" update-ref refs/pull/1/head HEAD && git -C "$pf_d/up" update-ref refs/pull/2/head HEAD && git clone -q "$pf_d/up" "$pf_d/here"
pf_sha=$(git -C "$pf_d/up" rev-parse HEAD)
pf_run() ( . "$root/templates/scripts/ci/queue/gather.sh"; . "$root/templates/scripts/ci/queue/choose.sh"; gitb() { git "$@"; }; wt=$pf_d/here; pr_field() { [ "$2" != 2 ] || echo "$pf_sha"; }
  batch_prefetch "1 2"; git -C "$wt" remote set-url origin "$pf_d/gone"; printf '%s ' "$(fetch_pr_head 1 "$wt")" "$(fetch_pr_head 2 "$wt")" )
eq "one fetch brings every member's head, and neither is fetched again" "$pf_sha $pf_sha " "$(pf_run)"
mv "$pf_d" "$pf_d.done" 2>/dev/null || true
