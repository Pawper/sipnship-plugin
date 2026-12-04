# Sourced by run.sh's "check-runs and mergeable_state through REST" block, after the rush levels' tests: while a batch
# is in its run, other changes' own checks that have not started wait their turn (queue/turn.sh). Every helper is
# called the way the queue calls it, x=$(f ...) or as a step, inside a subshell with set -e on, and the subshell's
# exit status is checked. GitHub is a stub that writes down each call and answers a 5xx (a non-zero end) for any call
# matching a line of fail.txt (reads) or wfail.txt (writes), so every read and write is also tried failing.
# The sample project is Maya's rooftop-garden app: batch #900 is in its run with members #40 and #41; #51 to #60 are
# ordinary changes whose own checks wait for a machine.
tw_q=${TW_Q:-"$root/templates/scripts/ci/queue"}
tw_src() { . "$tw_q/rules-rush.sh"; . "$tw_q/rush.sh"; . "$tw_q/rush-levels.sh"; . "$tw_q/turn.sh"; }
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
      *"runs?branch=branch-"*) tw_n=$(printf '%s' "$*" | sed -n 's#.*branch=branch-\([0-9]*\).*#\1#p'); printf '7%s\tsha%s\tcompleted\tcancelled\n' "$tw_n" "$tw_n" ;;
      *"/actions/runs/"*" --jq .status"*) echo in_progress ;;
      *"/pulls/"*"head.ref"*) tw_n=$(printf '%s' "$*" | sed -n 's#.*/pulls/\([0-9]*\) .*#\1#p'); printf '%s\tbranch-%s\tsha%s\n' "$(cat "$tw_dir/state-$tw_n" 2>/dev/null || echo open)" "$tw_n" "$tw_n" ;;
    esac
    return 0
  }
  gh_write() { printf '%s\n' "$*" >> "$tw_dir/write.calls"; if tw_failing "$*" "$tw_dir/wfail.txt"; then return 1; fi; return 0; }
  say() { printf '%s\n' "$*" >> "$tw_dir/said"; }
}
tw_reset() { rm -rf "$tw_dir/q" "$tw_dir"/*.calls "$tw_dir/said" "$tw_dir/refs.txt" "$tw_dir/queued.tsv" "$tw_dir/keep.txt" "$tw_dir/fail.txt" "$tw_dir/wfail.txt" "$tw_dir"/jobs-* "$tw_dir"/state-*; mkdir -p "$tw_dir/q"; }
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
eq "the Queue tab names the batch it waits for" "Paused, waiting its turn while batch #900 runs its check; it starts again by itself once the batch lands or is closed" "$(tw_src; tw_stub; turn_paused_say 51)"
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
eq "a batch still running is named as in its run" "1" "$(grep -c 'members="\$members \$bm \$bp"; in_run="\$in_run \$bp"' "$tw_mq")"
eq "the queue's own batch: kept at its run's start and each tick, released when landed or closed" "1 1 1 1" "$(grep -c 'testing) ! command -v turn_now' "$tw_q/gather.sh") $(grep -c 'landed) ! command -v turn_release_for' "$tw_q/gather.sh") $(grep -c 'turn_release_for "\$1"' "$tw_q/old-batch.sh") $(grep -cF 'requests_tick batch; fi; [ ! -s "$flaky_dir/batch.members" ] || ! command -v turn_now' "$tw_q/runs.sh")"
