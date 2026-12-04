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
eq "the queue loads it and batch.sh calls it" "1 1" "$(grep -c 'queue/tc-cache.sh' "$root/templates/scripts/ci/merge-queue.sh") $(grep -c 'tc_base_ok' "$root/templates/scripts/ci/queue/batch.sh")"
eq "the drain job outlasts its window plus the wait for a batch's run" "2 1" "$(grep -c "timeout-minutes: 60" "$root/templates/.github/workflows/queue-drain.yml") $(grep -c "QUEUE_WAIT_MINUTES: .*30" "$root/templates/.github/workflows/queue-drain.yml")"

