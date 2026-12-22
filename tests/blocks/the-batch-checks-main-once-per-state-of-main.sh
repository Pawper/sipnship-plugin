section 'the batch checks main once per state of main'
. "$root/templates/scripts/ci/queue/tc-cache.sh"
tc=$(mktemp -d); mkdir -p "$tc/q"; git init -q "$tc/wt"; git -C "$tc/wt" -c user.name=t -c user.email=t@t commit -q --allow-empty -m one
tc_run() { ( flaky_dir="$tc/q"; typecheck_ok() { echo run >> "$tc/runs"; return "${TC_RC:-0}"; }; tc_base_ok "$tc/wt" "a.ts" >/dev/null; echo $? ); }
: > "$tc/runs"
eq "the first batch type-checks main" "0 1" "$(tc_run) $(wc -l < "$tc/runs" | tr -d ' ')"
eq "a second batch on the same main does not type-check it again" "0 1" "$(tc_run) $(wc -l < "$tc/runs" | tr -d ' ')"
: > "$tc/q/modules.stale"; echo "x: older" > "$tc/q/modules.stale"
eq "stale installed packages are checked again" "0 2" "$(tc_run) $(wc -l < "$tc/runs" | tr -d ' ')"
: > "$tc/q/modules.stale"; git -C "$tc/wt" -c user.name=t -c user.email=t@t commit -q --allow-empty -m two; echo two > "$tc/wt/f"; git -C "$tc/wt" add f; git -C "$tc/wt" -c user.name=t -c user.email=t@t commit -q -m three
eq "a main that moved is checked again" "0 3" "$(tc_run) $(wc -l < "$tc/runs" | tr -d ' ')"
rm -f "$tc/q/base-checked"
eq "a red base is reported and not remembered" "1 4 no" "$(TC_RC=1 tc_run | tr -d '\n') $(wc -l < "$tc/runs" | tr -d ' ') $([ -f "$tc/q/base-checked" ] && echo yes || echo no)"
# A landed batch: main's head is its merge commit, whose own checks read skipped; the batch's head passed, with the same tree.
. "$root/templates/scripts/ci/queue/old-batch.sh"
tc_git() { git -C "$tc/wt" -c user.name=t -c user.email=t@t "$@"; }
tc_base=$(tc_git rev-parse HEAD)
echo three > "$tc/wt/f"; tc_git commit -qam "Water the beds"; tc_head=$(tc_git rev-parse HEAD)
tc_merge() { tc_git reset -q --hard "$(tc_git commit-tree "$2^{tree}" -p "$tc_base" -p "$tc_head" -m "Merge pull request #41 from maya/$1")"; }
tc_land() {
  rm -f "$tc/q/base-checked"; : > "$tc/runs"
  ( flaky_dir="$tc/q"; gitb() { git -C "$tc/wt" "$@"; }; pr_rollup() { [ "$1" = "$tc_head" ] && echo "${TC_ROLL:-green}" || echo pending; }
    typecheck_ok() { echo run >> "$tc/runs"; return 0; }; tc_base_ok "$tc/wt" "a.ts" ) | sed -n 's/^ *//p'
  wc -l < "$tc/runs" | tr -d ' '
}
tc_merge batch-2026-10-03-090000 "$tc_head"
eq "a landed batch is not type-checked again, and the line says which" "main's type-check skipped: proven by batch #41|0" "$(tc_land | tr '\n' '|' | sed 's/|$//')"
eq "and main's tree is remembered" "$(tc_git rev-parse 'HEAD^{tree}')" "$(cat "$tc/q/base-checked")"
eq "a batch whose head did not pass is type-checked" "1" "$(TC_ROLL=red tc_land)"
echo "x: older" > "$tc/q/modules.stale"
eq "a landed batch on stale installed packages is type-checked" "1" "$(tc_land)"
: > "$tc/q/modules.stale"
tc_merge batch-2026-10-03-090000 "$tc_base"
eq "a batch merge whose tree is not the batch head's is type-checked" "1" "$(tc_land)"
tc_merge water-the-beds "$tc_head"
eq "a merge of a change that is not a batch is type-checked" "1" "$(tc_land)"
eq "the queue loads it and batch.sh calls it" "1 1" "$(grep -c 'queue/tc-cache.sh' "$root/templates/scripts/ci/merge-queue.sh") $(grep -c 'tc_base_ok' "$root/templates/scripts/ci/queue/batch.sh")"
eq "the drain job outlasts its window plus the wait for a batch's run" "2 1" "$(grep -c "timeout-minutes: 60" "$root/templates/.github/workflows/queue-drain.yml") $(grep -c "QUEUE_WAIT_MINUTES: .*30" "$root/templates/.github/workflows/queue-drain.yml")"

