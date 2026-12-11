# Sourced by run.sh's "check-runs and mergeable_state through REST" block, after the rush levels' tests: while a batch
# is in its run, other changes' own checks that have not started wait their turn (queue/turn.sh). Every helper is
# called the way the queue calls it, x=$(f ...) or as a step, inside a subshell with set -e on, and the subshell's
# exit status is checked. GitHub is a stub that writes down each call and answers a 5xx (a non-zero end) for any call
# matching a line of fail.txt (reads) or wfail.txt (writes), so every read and write is also tried failing.
# The sample project is Maya's rooftop-garden app: batch #900 is in its run with members #40 and #41; #51 to #60 are
# ordinary changes whose own checks wait for a machine.
tw_q=${TW_Q:-"$root/templates/scripts/ci/queue"}
tw_src() { . "$tw_q/rules-rush.sh"; . "$tw_q/rush.sh"; . "$tw_q/rush-levels.sh"; . "$tw_q/turn.sh"; . "$tw_q/pause.sh"; }
tw_dir=$(mktemp -d)
tw_failing() { [ -s "$2" ] || return 1; while IFS= read -r tw_p; do [ -n "$tw_p" ] || continue; case "$1" in *"$tw_p"*) return 0 ;; esac; done < "$2"; return 1; }
tw_stub() {
  flaky_dir=$tw_dir/q; mkdir -p "$flaky_dir"; base=main; tab=$(printf '\t'); QUEUE_TURN_SETTLE_SECONDS=0
  gh() {
    printf '%s\n' "$*" >> "$tw_dir/gh.calls"
    if tw_failing "$*" "$tw_dir/fail.txt"; then echo "HTTP 500: Internal Server Error" >&2; return 1; fi
    case "$*" in
      *matching-refs/queue/paused-*) { cat "$tw_dir/refs.txt" 2>/dev/null || true; } | cut -f1 | grep 'paused-' || true ;;
      *matching-refs/queue/*) cat "$tw_dir/refs.txt" 2>/dev/null || true ;;
      *"runs?status=queued"*) cat "$tw_dir/queued.tsv" 2>/dev/null || true ;;
      *"pulls?state=open"*) cat "$tw_dir/keep.txt" 2>/dev/null || true ;;
      *"/attempts/"*"/jobs"*) tw_r=$(printf '%s' "$*" | sed -n 's#.*/runs/\([0-9]*\)/attempts.*#\1#p'); cat "$tw_dir/jobs-$tw_r" 2>/dev/null || printf 'queued\t\t\nqueued\t\t\n' ;;
      *"/actions/runs/"*"/jobs?per_page=100"*) cat "$tw_dir/runjobs" 2>/dev/null || true ;;
      *"runs?branch=branch-"*) tw_n=$(printf '%s' "$*" | sed -n 's#.*branch=branch-\([0-9]*\).*#\1#p'); printf '7%s\tsha%s\tcompleted\tcancelled\n' "$tw_n" "$tw_n" ;;
      *"/actions/runs/"*" --jq .status"*) echo in_progress ;;
      *"runs?branch=batch-"*) cat "$tw_dir/batchruns" 2>/dev/null || echo in_progress ;;
      *"/pulls/"*"created_at"*) tw_n=$(printf '%s' "$*" | sed -n 's#.*/pulls/\([0-9]*\) .*#\1#p'); printf '%s\tbatch-%s\n' "$(cat "$tw_dir/created-$tw_n" 2>/dev/null || echo $(( $(date +%s) - 600 )))" "$tw_n" ;;
      *"/pulls/"*"head.ref"*) tw_n=$(printf '%s' "$*" | sed -n 's#.*/pulls/\([0-9]*\) .*#\1#p'); printf '%s\tbranch-%s\tsha%s\t%s\n' "$(cat "$tw_dir/state-$tw_n" 2>/dev/null || echo open)" "$tw_n" "$tw_n" "$(cat "$tw_dir/labels-$tw_n" 2>/dev/null || true)" ;;
    esac
    return 0
  }
  gh_write() { printf '%s\n' "$*" >> "$tw_dir/write.calls"; if tw_failing "$*" "$tw_dir/wfail.txt"; then return 1; fi; return 0; }
  say() { printf '%s\n' "$*" >> "$tw_dir/said"; }
}
tw_reset() { rm -rf "$tw_dir/q" "$tw_dir"/*.calls "$tw_dir/said" "$tw_dir/refs.txt" "$tw_dir/queued.tsv" "$tw_dir/keep.txt" "$tw_dir/fail.txt" "$tw_dir/wfail.txt" "$tw_dir"/jobs-* "$tw_dir"/state-* "$tw_dir"/labels-* "$tw_dir"/created-* "$tw_dir/batchruns" "$tw_dir/runjobs"; mkdir -p "$tw_dir/q"; }
tw_count() { if [ -f "$tw_dir/$1" ]; then awk 'END { print NR + 0 }' "$tw_dir/$1"; else echo 0; fi; }
tw_rows() { tw_count q/rush.paused; }
tw_has() { [ -f "$tw_dir/$2" ] || { echo 0; return 0; }; grep -c -F -- "$1" "$tw_dir/$2" || true; }
# tw_run CODE: CODE inside a subshell with set -e, the queue's way; prints the subshell's exit status.
tw_run() { (set -e; tw_src; tw_stub; QUEUE_DRAIN_DEADLINE=${TW_DRAIN:-1}; eval "$1") >/dev/null 2>"$tw_dir/stderr"; echo "$?"; }
# A run a line: id, attempt, status, event, branch, pull request, head.
tw_line() { printf '%s\t%s\tqueued\tpull_request\tbranch-%s\t%s\tsha%s\n' "$1" "${3:-1}" "$2" "$2" "$2"; }
tw_ten() { for tw_n in 51 52 53 54 55 56 57 58 59 60; do tw_line "7$tw_n" "$tw_n"; done; }

# The pure rules.
eq "every new rule ends 0 on empty input, under set -e" "survived" "$( (set -e; tw_src; a=$(turn_pick "" "" "" ""); b=$(turn_started ""); c=$(turn_release_rows "" "" ""); echo "survived$a$b$c") 2>&1)"
tw_runs=$(printf '%s\n%s\n%s\n%s\n%s\n%s\n%s\n%s\n' "$(tw_line 751 51)" "$(tw_line 740 40)" "$(tw_line 790 900)" \
  "$(printf '760\t1\tqueued\tpush\tmain\t\tshaM')" "$(printf '761\t1\tqueued\tpull_request\trelease-0-9-1\t61\tsha61')" "$(printf '762\t1\tqueued\tpull_request\tbranch-x\t\tshaX')" \
  "$(printf '763\t1\tin_progress\tpull_request\tbranch-63\t63\tsha63')" "$(tw_line 752 52 2)")
eq "only a queued pull request's run is picked: never main, a release, a run with no pull request, one running, the batch or its members" "751 752" \
  "$( (set -e; tw_src; x=$(turn_pick "$tw_runs" main "900 40 41" ""); echo $(printf '%s\n' "$x" | cut -f1)) )"
eq "a run already stopped at that attempt is not stopped again; the same run started again (a new attempt) is" "752" \
  "$( (set -e; tw_src; x=$(turn_pick "$tw_runs" main "900 40" "$(printf '751\t1\n752\t1')"); echo $(printf '%s\n' "$x" | cut -f1)) )"
eq "a run with a job on a machine, running or ended, has started; queued or skipped jobs have not" "yes yes yes " \
  "$( (set -e; tw_src; echo "$(turn_started "$(printf 'queued\t\tgarden-1')") $(turn_started "$(printf 'in_progress\t\t')") $(turn_started "$(printf 'completed\tsuccess\t')") $(turn_started "$(printf 'queued\t\t\ncompleted\tskipped\t')")") )"
eq "a batch's waits end once it leaves its run, but never for a member of one still in its run" "51" \
  "$( (set -e; tw_src; x=$(turn_release_rows "$(printf '51\t751\t1\tsha51\t900\tbatch\n40\t740\t1\tsha40\t900\tbatch\n53\t753\t1\tsha53\t48\n54\t754\t1\tsha54\t901\tbatch')" "901" "40 901"); echo $x) )"
eq "a batch's pause reads back from its ref with its kind; a rush's as before" "51	751	1700	sha51	900	batch|51	701	1700	sha51	48" \
  "$( (set -e; tw_src; echo "$(rush_paused_rows "$(printf 'refs/queue/paused-51-751-1700-for-900-batch\tsha51')")|$(rush_paused_rows "$(printf 'refs/queue/paused-51-701-1700-for-48\tsha51')")") )"

# (i) No batch open: nothing to stop, no list of runs, no write.
tw_reset
eq "no batch in its run: the settling ends 0 under set -e, twice" "0" "$(TW_DRAIN=11 tw_run 'turn_settle "" ""; x=$(turn_settle "" "")')"
eq "no batch in its run: no list of runs and no write; one read of the queue's refs a drain" "0 0 1" "$(tw_has 'runs?status=queued' gh.calls) $(tw_count write.calls) $(tw_count gh.calls)"

# (ii) A batch in its run; ten changes' runs queued, one of them held, one with a job on a machine; a member's run.
tw_reset; { tw_ten; tw_line 740 40; } > "$tw_dir/queued.tsv"; printf '900\n58\n' > "$tw_dir/keep.txt"; printf 'in_progress\t\tgarden-2\n' > "$tw_dir/jobs-759"
eq "a batch in its run: the settling ends 0 under set -e" "0" "$(TW_DRAIN=12 tw_run 'turn_settle "900" "40 41 900"')"
eq "eight runs that had not started are stopped: cancelled, then force-cancelled" "8 8" "$(grep -c '/cancel$' "$tw_dir/write.calls") $(grep -c '/force-cancel$' "$tw_dir/write.calls")"
eq "never the held change, the one already on a machine, nor the batch's member" "0 0 0" "$(tw_has 'runs/758/' write.calls) $(tw_has 'runs/759/' write.calls) $(tw_has 'runs/740/' write.calls)"
eq "each stop is remembered on GitHub for the batch, pointing at the change's head" "1 8" "$(grep -c 'git/refs -f ref=refs/queue/paused-51-751-[0-9]*-for-900-batch -f sha=sha51' "$tw_dir/write.calls") $(grep -c 'for-900-batch' "$tw_dir/write.calls")"
eq "and said in the queue's log, one line a stop" "8 kept waiting for batch #900: #51 (run 751); it starts again by itself once the batch lands or is closed." "$(grep -c '^kept waiting for batch #900' "$tw_dir/said") $(grep '#51 ' "$tw_dir/said")"
eq "the rows are the rush's own, kind batch, and the drain's retry leaves them out" "8 batch 61" "$(tw_rows) $(awk -F'\t' 'NR == 1 { print $6 }' "$tw_dir/q/rush.paused") $( (tw_src; tw_stub; rush_unpaused "$(printf '51\tfalse\tMERGEABLE\tred\tmain\n61\tfalse\tMERGEABLE\tred\tmain')" | cut -f1) )"
eq "the Queue tab says it waits for a batch, with the most it can wait (twice the limit as set) and no number in the sentence" "Waiting its turn while a batch runs its check. It starts again by itself when the batch lands or is closed, and after 90 minutes at the most.|0" "$(tw_src; tw_stub; QUEUE_TURN_BATCH_MINUTES=45; x=$(turn_paused_say 51); printf '%s|%s' "$x" "$(printf '%s' "$x" | grep -c '#')")"
eq "or the ceiling as set" "Waiting its turn while a batch runs its check. It starts again by itself when the batch lands or is closed, and after 75 minutes at the most." "$(tw_src; tw_stub; QUEUE_TURN_BATCH_CEILING_MINUTES=75; turn_paused_say 51)"
eq "a pause for a rush keeps the rush's words" "Paused for a rush change" "$(tw_src; tw_stub; printf '61\t761\t1\tsha61\t48\n' >> "$flaky_dir/rush.paused"; turn_paused_say 61)"
# The next tick: the same runs at the same attempt are not stopped again; one started again by a person is.
: > "$tw_dir/write.calls"; tw_line 751 51 2 > "$tw_dir/queued.tsv"; tw_line 752 52 >> "$tw_dir/queued.tsv"
eq "the next tick ends 0" "0" "$(TW_DRAIN=12 tw_run 'turn_settle "900" "40 41 900"')"
eq "a run started again (attempt 2) is stopped again; the same attempt never twice" "1 0" "$(tw_has 'runs/751/cancel' write.calls) $(tw_has 'runs/752/cancel' write.calls)"
# The rush's own end never starts a batch's waits.
tw_reset; printf '51\t751\t1\tsha51\t900\tbatch\n53\t753\t1\tsha53\t48\n' > "$tw_dir/q/rush.paused"
eq "the rush's restart, with nothing rushed, ends 0" "0" "$(TW_DRAIN=13 tw_run 'rush_resume')"
eq "it starts the rush's pause and leaves the batch's" "1 0 51" "$(tw_has 'runs/753/rerun-failed-jobs' write.calls) $(tw_has 'runs/751/' write.calls) $(cut -f1 "$tw_dir/q/rush.paused")"

# The batch lands or is closed: every change kept waiting for it starts again, once, and its ref goes.
tw_reset; printf '51\t751\t1700\tsha51\t900\tbatch\n52\t752\t1700\tsha52\t900\tbatch\n'> "$tw_dir/q/rush.paused"
printf 'refs/queue/paused-51-751-1700-for-900-batch\tsha51\nrefs/queue/paused-52-752-1700-for-900-batch\tsha52\n' > "$tw_dir/refs.txt"
eq "the batch has left its run: the settling ends 0" "0" "$(TW_DRAIN=14 tw_run 'turn_settle "" ""')"
eq "each waiting change starts again once, and its ref goes" "1 1 1 1" "$(tw_has 'runs/751/rerun-failed-jobs' write.calls) $(tw_has 'runs/752/rerun-failed-jobs' write.calls) $(tw_has 'DELETE repos/{owner}/{repo}/git/refs/queue/paused-51-751' write.calls) $(tw_has 'DELETE repos/{owner}/{repo}/git/refs/queue/paused-52-752' write.calls)"
eq "said with the batch and the run" "started again after batch #900: #51 (run 751), now the batch has landed or been closed." "$(grep '#51 ' "$tw_dir/said")"
eq "nothing waits any more" "0" "$(tw_rows)"
eq "a second settling starts nothing again" "0 0" "$(: > "$tw_dir/write.calls"; TW_DRAIN=14 tw_run 'turn_settle "" ""') $(tw_count write.calls)"
# The queue's own batch, by number: landed (batch_moment) or closed (close_pr).
tw_reset; printf '51\t751\t1700\tsha51\t900\tbatch\n53\t753\t1700\tsha53\t901\tbatch\n'> "$tw_dir/q/rush.paused"
eq "the queue's own batch landed or closed: only those waiting for it start again" "0 1 0" "$(TW_DRAIN=15 tw_run 'turn_release_for 900') $(tw_has 'runs/751/rerun-failed-jobs' write.calls) $(tw_has 'runs/753/' write.calls)"
# A restart GitHub refuses keeps the wait for the next tick.
tw_reset; printf '51\t751\t1700\tsha51\t900\tbatch\n'> "$tw_dir/q/rush.paused"; echo 'rerun-failed-jobs' > "$tw_dir/wfail.txt"
eq "a refused restart ends 0 and keeps the wait" "0 51" "$(TW_DRAIN=16 tw_run 'turn_settle "" ""') $(cut -f1 "$tw_dir/q/rush.paused")"

# (iii) GitHub answers 500: to the list of runs, the open pull requests, a run's jobs. Nothing is stopped.
for tw_f in 'runs?status=queued' 'pulls?state=open' '/attempts/'; do
  tw_reset; tw_ten > "$tw_dir/queued.tsv"; echo "$tw_f" > "$tw_dir/fail.txt"
  eq "GitHub answers 500 to $tw_f: the settling ends 0 and stops nothing" "0 0" "$(TW_DRAIN=17 tw_run 'turn_settle "900" "40 900"') $(tw_count write.calls)"
done
# Each write failing: a refused cancel is not remembered; a refused force-cancel or ref still ends 0.
tw_reset; tw_line 751 51 > "$tw_dir/queued.tsv"; echo '/cancel' > "$tw_dir/wfail.txt"
eq "a refused cancel: ends 0, nothing remembered" "0 0" "$(TW_DRAIN=18 tw_run 'turn_settle "900" "900"') $(tw_rows)"
for tw_f in 'force-cancel' 'git/refs'; do
  tw_reset; tw_line 751 51 > "$tw_dir/queued.tsv"; echo "$tw_f" > "$tw_dir/wfail.txt"
  eq "a refused $tw_f: ends 0, the stop is still remembered here" "0 1" "$(TW_DRAIN=19 tw_run 'turn_settle "900" "900"') $(tw_rows)"
done
tw_reset; printf '51\t751\t1700\tsha51\t900\tbatch\n'> "$tw_dir/q/rush.paused"; printf 'matching-refs\n/pulls/\n' > "$tw_dir/fail.txt"
eq "the refs and the change cannot be read when it would start again: ends 0, the wait is kept" "0 51" "$(TW_DRAIN=20 tw_run 'turn_settle "" ""') $(cut -f1 "$tw_dir/q/rush.paused")"

# (iv) The run dies right after stopping them: the next run, on a fresh machine, reads the refs back and starts them
# again once the batch has left its run, never while it is still in it.
tw_reset; printf 'refs/queue/paused-51-751-1700-for-900-batch\tsha51\n' > "$tw_dir/refs.txt"
eq "a fresh run while the batch is still in its run ends 0 and starts nothing" "0 0 51 batch" "$(TW_DRAIN=21 tw_run 'turn_settle "900" "40 900"') $(tw_has 'rerun' write.calls) $(cut -f1,6 "$tw_dir/q/rush.paused" | tr '\t' ' ')"
eq "the rush's own restart at that run's first tick leaves it too" "0 0" "$(TW_DRAIN=21 tw_run 'rush_tick "" ""') $(tw_has 'rerun' write.calls)"
eq "once the batch has landed, the next run starts it again" "0 1" "$(TW_DRAIN=22 tw_run 'turn_settle "" ""') $(tw_has 'runs/751/rerun-failed-jobs' write.calls)"

# The switch: off, nothing is stopped; what waits still starts again.
tw_reset; tw_ten > "$tw_dir/queued.tsv"
eq "QUEUE_BATCH_FIRST=off: ends 0, no list of runs, nothing stopped" "0 0 0" "$(QUEUE_BATCH_FIRST=off TW_DRAIN=23 tw_run 'turn_settle "900" "900"; turn_now') $(tw_has 'runs?status=queued' gh.calls) $(tw_count write.calls)"
printf '51\t751\t1700\tsha51\t900\tbatch\n'> "$tw_dir/q/rush.paused"
eq "and with it off, a change still waiting starts again once the batch has gone" "0 1" "$(QUEUE_BATCH_FIRST=off TW_DRAIN=23 tw_run 'turn_settle "" ""') $(tw_has 'runs/751/rerun-failed-jobs' write.calls)"
# The queue's own batch: from its record, its members kept.
tw_reset; { tw_line 751 51; tw_line 740 40; } > "$tw_dir/queued.tsv"; printf 'stage\ttesting\nmember\t40\tSeed trays\tmerged\npr\t900\n' > "$tw_dir/q/batch.state"
eq "the queue's own batch in its run: the rest wait, its member does not" "0 1 0" "$(TW_DRAIN=24 tw_run 'turn_now') $(tw_has 'runs/751/cancel' write.calls) $(tw_has 'runs/740/' write.calls)"

# The three places it is wired.
tw_mq=$root/templates/scripts/ci/merge-queue.sh
eq "the settling keeps the line before it ends for a batch in its run" "1" "$(grep -c '^    turn_settle "\$in_run" "\$members"; batch_in_run_ends "\$members" "\$round" && break' "$tw_mq")"
eq "a batch still running is named as in its run (the settling's own, queue/old-batch.sh, run in tests/batch-left-open.sh)" "1 2" "$(grep -c 'old_batch_settle "\$bp"' "$tw_mq") $(grep -c 'members="\$members \$bm \$1"; in_run="\$in_run \$1"' "$tw_q/old-batch.sh")"
eq "the queue's own batch: kept at its run's start and each tick, released when landed or closed" "1 1 1 1 1" "$(grep -c 'testing) ! command -v turn_now' "$tw_q/gather.sh") $(grep -c 'landed) ! command -v turn_release_for' "$tw_q/gather.sh") $(grep -c 'turn_closed "\$1" "\$2"' "$tw_q/old-batch.sh") $(grep -c 'turn_release_for "\$1" >&2' "$tw_q/old-batch.sh") $(grep -cF 'requests_tick batch; fi; [ "$2" != "${branch:-}" ] || [ ! -s "$flaky_dir/batch.members" ] || ! command -v turn_now >/dev/null 2>&1 || turn_now tick' "$tw_q/runs.sh")"
# The wait loop's tick holds the rest only for the batch's own run: its line, run as wait_for_run runs it, for the
# batch's branch and then for a dropped change landed serially by the same batch child.
tw_tick() { tw_tl=$(grep -F 'turn_now tick' "$tw_q/runs.sh" | sed 's/^ *if \[ -s "$flaky_dir\/batch.members" \]; then requests_tick batch; fi; //; s/ #.*$//'); eval "tw_w() { $tw_tl; }"; tw_w "$@"; }
tw_reset; tw_line 751 51 > "$tw_dir/queued.tsv"; printf 'stage\ttesting\npr\t900\n' > "$tw_dir/q/batch.state"; echo 40 > "$tw_dir/q/batch.members"
eq "the wait's tick on the batch's own run holds the rest" "0 1" "$(TW_DRAIN=41 tw_run 'branch=batch-900; tw_tick 900 batch-900') $(tw_has 'runs/751/cancel' write.calls)"
tw_reset; tw_line 751 51 > "$tw_dir/queued.tsv"; printf 'stage\ttesting\npr\t900\n' > "$tw_dir/q/batch.state"; echo 40 > "$tw_dir/q/batch.members"
eq "the same child waiting on a dropped change's own run holds nobody" "0 0 0" "$(TW_DRAIN=42 tw_run 'branch=batch-900; tw_tick 52 branch-52') $(tw_count write.calls) $(tw_has 'runs?status=queued' gh.calls)"
# A batch that has landed or been closed holds nobody, though its record stays.
for tw_st in 'stage	landed' 'turn	closed'; do
  tw_reset; tw_line 751 51 > "$tw_dir/queued.tsv"; printf 'stage\ttesting\npr\t900\n%s\n' "$tw_st" > "$tw_dir/q/batch.state"
  eq "the queue's own batch's record says ${tw_st#*	}: turn_now ends 0 and stops nothing" "0 0 0" "$(TW_DRAIN=43 tw_run 'turn_now; turn_now tick') $(tw_count write.calls) $(tw_has 'runs?status=queued' gh.calls)"
done
tw_reset; tw_line 751 51 > "$tw_dir/queued.tsv"; printf 'stage\ttesting\npr\t900\n' > "$tw_dir/q/batch.state"
eq "closing the queue's own batch marks its record, so its later ticks hold nobody" "0 0" "$(TW_DRAIN=44 tw_run 'turn_closed 900 "Closed by the queue: its required check failed."; turn_now') $(tw_has 'runs/751/cancel' write.calls)"
eq "closing an older batch leaves the current one's record alone" "0 1" "$(rm -f "$tw_dir/write.calls"; TW_DRAIN=45 tw_run 'printf "stage\ttesting\npr\t901\n" > "$flaky_dir/batch.state"; turn_closed 899 "Closed by the queue: its required check failed."; turn_now') $(tw_has 'runs/751/cancel' write.calls)"
# The off switch reaches the drain: the drain step passes the repository variable, in both copies.
tw_wf=$root/templates/.github/workflows/queue-drain.yml; tw_wf_here=$root/../.github/workflows/queue-drain.yml
eq "the drain's step passes QUEUE_BATCH_FIRST from the repository variable, in the shipped copy and this project's own" "1 1" "$(grep -c '^          QUEUE_BATCH_FIRST: \${{ vars.QUEUE_BATCH_FIRST }}$' "$tw_wf") $(if [ -f "$tw_wf_here" ]; then grep -c '^          QUEUE_BATCH_FIRST: \${{ vars.QUEUE_BATCH_FIRST }}$' "$tw_wf_here"; else echo 1; fi)"
eq "and in the step that runs the drain" "1" "$(awk '/- name: Drain the queue/ { f = 1 } f && /QUEUE_BATCH_FIRST:/ { print "1"; exit } f && /^      - name:/ && !/Drain the queue/ { exit }' "$tw_wf")"
eq "the settling reads the open batches through the step that marks a failed read" "1 1" "$(grep -c 'in_run=""; turn_open_batches' "$tw_mq") $(grep -c '^    for bp in \$turn_batches; do' "$tw_mq")"

# Review fixes. 1. A batch whose check never comes or never ends holds nobody for ever.
eq "a batch is in its run within its start, or while a run of it is queued or going; never past its limit" "live live no-run over read over" \
  "$( (set -e; tw_src; echo $(turn_live_step 60 - 1800 180) $(turn_live_step 600 "$(printf 'completed\nin_progress')" 1800 180) $(turn_live_step 600 completed 1800 180) $(turn_live_step 1800 queued 1800 180) $(turn_live_step 600 - 1800 180) $(turn_live_step "" queued)) )"
tw_reset; tw_ten > "$tw_dir/queued.tsv"; echo $(( $(date +%s) - 2400 )) > "$tw_dir/created-900"
printf '51\t751\t1700\tsha51\t900\tbatch\n' > "$tw_dir/q/rush.paused"
eq "a batch open 40 minutes with its check still pending: ends 0, nothing stopped, the change waiting for it starts again" "0 0 1" "$(TW_DRAIN=31 tw_run 'turn_settle "900" "40 900"') $(grep -c '/cancel$' "$tw_dir/write.calls") $(tw_has 'runs/751/rerun-failed-jobs' write.calls)"
eq "said once, and the next drain stops nothing for it and says nothing again" "1 0 1" "$(grep -c '^batch #900 has not finished its check within 30 minutes' "$tw_dir/said") $(TW_DRAIN=32 tw_run 'turn_settle "900" "40 900"' >/dev/null; grep -c '/cancel$' "$tw_dir/write.calls") $(grep -c '^batch #900 has not' "$tw_dir/said")"
tw_reset; tw_ten > "$tw_dir/queued.tsv"; echo completed > "$tw_dir/batchruns"; printf '51\t751\t1700\tsha51\t900\tbatch\n' > "$tw_dir/q/rush.paused"
eq "a batch past its start with no run queued or going: nothing stopped, the waiting change starts again" "0 0 1" "$(TW_DRAIN=33 tw_run 'turn_settle "900" "900"') $(grep -c '/cancel$' "$tw_dir/write.calls") $(tw_has 'runs/751/rerun-failed-jobs' write.calls)"
tw_reset; tw_line 751 51 > "$tw_dir/queued.tsv"; echo $(( $(date +%s) - 60 )) > "$tw_dir/created-900"
eq "a batch just opened holds at once, without reading its runs" "0 1 0" "$(TW_DRAIN=34 tw_run 'turn_settle "900" "900"') $(tw_has 'runs/751/cancel' write.calls) $(tw_has 'runs?branch=batch-' gh.calls)"
tw_reset; tw_ten > "$tw_dir/queued.tsv"; printf '51\t751\t1700\tsha51\t901\tbatch\n' > "$tw_dir/q/rush.paused"; echo 'created_at' > "$tw_dir/fail.txt"
eq "a batch's age or runs cannot be read: ends 0, nothing stopped, nothing started again" "0 0" "$(TW_DRAIN=35 tw_run 'turn_settle "900" "900"') $(tw_count write.calls)"
echo 'runs?branch=batch-' > "$tw_dir/fail.txt"
eq "and its runs cannot be read: the same" "0 0" "$(TW_DRAIN=35 tw_run 'turn_settle "900" "900"') $(tw_count write.calls)"
tw_reset; tw_ten > "$tw_dir/queued.tsv"; printf 'stage\ttesting\npr\t900\nstarted\t%s\t2\n' "$(( $(date +%s) - 2400 ))" > "$tw_dir/q/batch.state"; printf '51\t751\t1700\tsha51\t900\tbatch\n' > "$tw_dir/q/rush.paused"; echo $(( $(date +%s) - 2400 )) > "$tw_dir/created-900"
eq "the queue's own batch past its limit: nothing stopped, its waiting changes start again" "0 0 1" "$(TW_DRAIN=36 tw_run 'turn_now') $(grep -c '/cancel$' "$tw_dir/write.calls") $(tw_has 'runs/751/rerun-failed-jobs' write.calls)"
# The queue's own wait reads the one rule (#3997): past its limit with a part on a machine now, the batch still holds
# the rest, so the next run's settling never stops them again; with every part waiting for a machine, it lets them go.
tw_reset; tw_line 751 51 > "$tw_dir/queued.tsv"; printf 'stage\ttesting\npr\t900\nstarted\t%s\t2\n' "$(( $(date +%s) - 2400 ))" > "$tw_dir/q/batch.state"; printf '52\t752\t1700\tsha52\t900\tbatch\n' > "$tw_dir/q/rush.paused"; echo $(( $(date +%s) - 2400 )) > "$tw_dir/created-900"
printf 'in_progress\t%s\t501\n' "$(( $(date +%s) - 2400 ))" > "$tw_dir/batchruns"; printf 'completed\tsuccess\tgarden-1\t%s\nin_progress\t\tgarden-2\t\n' "$(( $(date +%s) - 1500 ))" > "$tw_dir/runjobs"
eq "the queue's own batch past its limit with a part on a machine: the change waiting stays waiting, a new one is kept waiting" "0 0 1" "$(TW_DRAIN=46 tw_run 'turn_now') $(tw_has 'runs/752/rerun-failed-jobs' write.calls) $(tw_has 'runs/751/cancel' write.calls)"
tw_reset; printf 'stage\ttesting\npr\t900\nstarted\t%s\t2\n' "$(( $(date +%s) - 2400 ))" > "$tw_dir/q/batch.state"; printf '52\t752\t1700\tsha52\t900\tbatch\n' > "$tw_dir/q/rush.paused"; echo $(( $(date +%s) - 2400 )) > "$tw_dir/created-900"
printf 'in_progress\t%s\t501\n' "$(( $(date +%s) - 2400 ))" > "$tw_dir/batchruns"; printf 'completed\tsuccess\tgarden-1\t%s\nqueued\t\t\t\n' "$(( $(date +%s) - 1500 ))" > "$tw_dir/runjobs"
eq "and with its first part done long ago and the rest waiting for a machine, it lets the change go" "0 1" "$(TW_DRAIN=47 tw_run 'turn_now') $(tw_has 'runs/752/rerun-failed-jobs' write.calls)"
# 2. A failed read of the open batches changes nothing.
tw_reset; tw_ten > "$tw_dir/queued.tsv"; echo 'pulls?state=open' > "$tw_dir/fail.txt"; printf '51\t751\t1700\tsha51\t900\tbatch\n' > "$tw_dir/q/rush.paused"
eq "the settling's read of the open batches fails: ends 0, no stop, no restart, one line" "0 0 1 51" "$(TW_DRAIN=37 tw_run 'members=""; settled=""; in_run=""; turn_open_batches; for bp in $turn_batches; do in_run="$in_run $bp"; done; turn_settle "$in_run" "$members"') $(tw_count write.calls) $(grep -c '^the open batches could not be read' "$tw_dir/said") $(cut -f1 "$tw_dir/q/rush.paused")"
eq "a read that works lists the batches and marks nothing" "0" "$( (set -e; tw_src; tw_stub; rm -f "$tw_dir/fail.txt"; echo 900 > "$tw_dir/keep.txt"; in_run=""; turn_open_batches; [ "$turn_batches" = 900 ] && [ -z "$in_run" ]); echo $?)"
# 3. A superseded batch hands its waiting changes to the new one; any other close starts them again.
tw_reset; printf '51\t751\t1700\tsha51\t899\tbatch\n52\t752\t1700\tsha52\t899\tbatch\n' > "$tw_dir/q/rush.paused"; printf 'stage\ttesting\npr\t900\n' > "$tw_dir/q/batch.state"
eq "superseded: ends 0 and nothing starts again" "0 0" "$(TW_DRAIN=38 tw_run 'turn_closed 899 "Superseded by a new batch from the queue; its members are carried there if still green."') $(tw_count write.calls)"
eq "the new batch takes them over at its start" "0 900 900 0" "$(TW_DRAIN=38 tw_run 'turn_now') $(cut -f5 "$tw_dir/q/rush.paused" | tr '\n' ' ')$(tw_has 'rerun' write.calls)"
eq "and they start again when it lands" "0 1 1" "$(TW_DRAIN=38 tw_run 'turn_release_for 900') $(tw_has 'runs/751/rerun-failed-jobs' write.calls) $(tw_has 'runs/752/rerun-failed-jobs' write.calls)"
tw_reset; printf '51\t751\t1700\tsha51\t899\tbatch\n' > "$tw_dir/q/rush.paused"
eq "closed for any other reason: they start again at once" "0 1" "$(TW_DRAIN=39 tw_run 'turn_closed 899 "Closed by the queue: its required check failed."') $(tw_has 'runs/751/rerun-failed-jobs' write.calls)"
# The two-minute look of the queue's own batch's wait.
tw_reset; tw_line 751 51 > "$tw_dir/queued.tsv"; printf 'stage\ttesting\npr\t900\n' > "$tw_dir/q/batch.state"
eq "the batch wait's look is at most every two minutes" "0 1" "$(TW_DRAIN=40 tw_run 'turn_now tick; turn_now tick') $(tw_has 'runs?status=queued' gh.calls)"

# A paused or held change's checks wait their turn like anyone's (#3912). The batch is the only thing kept; #51 is paused,
# #52 is held, #53 is ordinary, all with checks queued and none started.
tw_reset; { tw_line 751 51; tw_line 752 52; tw_line 753 53; } > "$tw_dir/queued.tsv"; echo 900 > "$tw_dir/keep.txt"
eq "a batch in its run: paused, held and ordinary changes' queued checks are all stopped, each remembered for the batch" "0 3 3" "$(TW_DRAIN=50 tw_run 'turn_settle "900" "40 900"') $(grep -c '/cancel$' "$tw_dir/write.calls") $(tw_rows)"
eq "the list of open pull requests the settling reads keeps no change for being held or paused" "0 0" "$(tw_has 'queue:paused' gh.calls) $(tw_has 'queue:hold' gh.calls)"
# The batch leaves its run: the held and the ordinary change start again, the paused one does not.
echo queue:paused > "$tw_dir/labels-51"
eq "the batch has landed: the settling ends 0" "0" "$(TW_DRAIN=51 tw_run 'turn_settle "" ""')"
eq "the held and the ordinary change start again once; the paused change's checks stay stopped" "0 1 1" "$(tw_has 'runs/751/rerun' write.calls) $(tw_has 'runs/752/rerun-failed-jobs' write.calls) $(tw_has 'runs/753/rerun-failed-jobs' write.calls)"
eq "and no row is left owing a restart" "0" "$(tw_rows)"
# Resumed: its stopped checks start, once.
: > "$tw_dir/write.calls"; : > "$tw_dir/labels-51"
eq "the paused change is resumed (no batch in its run): its checks start" "0 1" "$(TW_DRAIN=52 tw_run 'pause_restart 51') $(tw_has 'runs/751/rerun-failed-jobs' write.calls)"
# A change paused after its checks were stopped stays stopped when the batch lands.
tw_reset; printf '51\t751\t1700\tsha51\t900\tbatch\n' > "$tw_dir/q/rush.paused"; echo queue:paused > "$tw_dir/labels-51"
eq "paused after its stop: the batch lands, nothing starts, its row is gone" "0 0 0" "$(TW_DRAIN=53 tw_run 'turn_release_for 900') $(tw_has 'rerun' write.calls) $(tw_rows)"
# The live case: paused by label, its run ended by hand, no row anywhere; resumed, it starts once, for its newest commit.
tw_reset
eq "a change paused by label with its run ended by hand starts when resumed" "0 1" "$(TW_DRAIN=54 tw_run 'pause_restart 51') $(tw_has 'runs/751/rerun-failed-jobs' write.calls)"
# Resumed while a batch is in its run: it waits for the batch, then starts once.
tw_reset; printf 'stage\ttesting\npr\t900\n' > "$tw_dir/q/batch.state"
eq "resumed while a batch is in its run: nothing starts, the wait is remembered for the batch" "0 0 51:900:batch" "$(TW_DRAIN=55 tw_run 'pause_restart 51') $(tw_has 'rerun' write.calls) $(awk -F'\t' '{ print $1 ":" $5 ":" $6 }' "$tw_dir/q/rush.paused")"
eq "and the batch has landed: it starts once" "0 1" "$(printf 'stage\tlanded\n' >> "$tw_dir/q/batch.state"; TW_DRAIN=56 tw_run 'turn_release_for 900') $(tw_has 'runs/751/rerun-failed-jobs' write.calls)"
tw_reset; printf 'stage\ttesting\npr\t900\n' > "$tw_dir/q/batch.state"; TW_DRAIN=57 tw_run 'pause_restart 51; pause_restart 51' >/dev/null
eq "resumed twice while the batch runs: one row" "1" "$(tw_rows)"
