section 'a batch goes first after its review, and nothing is told after a batch that is gone (queue, #3913, #3715)'
# The sample project is Maya's rooftop-garden app: batch 900 is in its run with members 40 "Water the beds" and 41
# "Shade the seedlings"; 51 and 52 are ordinary changes. Each function runs under set -e, as the queue calls it, with
# a GitHub that answers a 5xx for any call matching a line of fail.txt (reads) or wfail.txt (writes).
ar_q="$root/templates/scripts/ci/queue"
ar_dir=$(mktemp -d)
ar_src() {
  unset here  # earlier blocks leave it at the drive scripts folder; the queue files below read it only when a caller sets it for them (#6362)
  . "$root/templates/scripts/ci/batch-lib.sh"
  for ar_f in rules-rush rush rush-levels turn turn-after pause answer wait batch-held old-batch choose; do . "$ar_q/$ar_f.sh"; done
  flaky_dir=$ar_dir/q; mkdir -p "$flaky_dir"; base=main; tab=$(printf '\t'); QUEUE_TURN_SETTLE_SECONDS=0; gh_err=$ar_dir/gh.err; round=1
  gh() {
    printf '%s\n' "$*" >> "$ar_dir/gh.calls"
    if [ -s "$ar_dir/fail.txt" ]; then while IFS= read -r ar_p; do case "$*" in *"$ar_p"*) echo "HTTP 502" >&2; return 1 ;; esac; done < "$ar_dir/fail.txt"; fi
    case "$*" in
      *matching-refs/queue/paused-*) { cat "$ar_dir/refs.txt" 2>/dev/null || true; } | cut -f1 ;;
      *matching-refs/queue/*) cat "$ar_dir/refs.txt" 2>/dev/null || true ;;
      *"/events?"*) cat "$ar_dir/reopened" 2>/dev/null || echo 0 ;;
      *"runs?head_sha="*) cat "$ar_dir/headruns" 2>/dev/null || true ;;
      *"runs?branch=branch-"*) ar_n=$(printf '%s' "$*" | sed -n 's#.*branch=branch-\([0-9]*\).*#\1#p'); printf '7%s\tsha%s\tcompleted\tcancelled\n' "$ar_n" "$ar_n" ;;
      *"pulls?state=open&per_page=100"*) cat "$ar_dir/open.txt" 2>/dev/null || true ;;
      *"/pulls/900 "*'.head.sha)\n'*) printf 'sha900\n- #40 Water the beds\n- #41 Shade the seedlings\n' ;; # head, then body, in one read
      *"/pulls/900 --jq .head.sha"*) echo sha900 ;;
      *"/pulls/900 --jq .body"*) printf -- '- #40 Water the beds\n- #41 Shade the seedlings\n' ;;
      *"/pulls/"*"--jq .state"*) cat "$ar_dir/state" 2>/dev/null || echo open ;;
      *"/pulls/"*"head.ref"*) ar_n=$(printf '%s' "$*" | sed -n 's#.*/pulls/\([0-9]*\) .*#\1#p'); printf 'open\tbranch-%s\tsha%s\t\n' "$ar_n" "$ar_n" ;;
      *"/check-runs"*) printf 'tests (packages)\tfailure\nCI passed\tfailure\n' ;;
    esac
    return 0
  }
  gh_write() { printf '%s\n' "$*" >> "$ar_dir/write.calls"; if [ -s "$ar_dir/wfail.txt" ]; then while IFS= read -r ar_p; do case "$*" in *"$ar_p"*) return 1 ;; esac; done < "$ar_dir/wfail.txt"; fi; return 0; }
  say() { printf '%s\n' "$*" >> "$ar_dir/said"; }
  queue_note_post() { printf '%s\t%s\n' "$1" "$2" >> "$ar_dir/notes"; }
  requests_road_set() { req_road=none; }
}
ar_reset() { rm -rf "$ar_dir"; mkdir -p "$ar_dir/q"; }
ar_run() { (set -e; ar_src; QUEUE_DRAIN_DEADLINE=1; eval "$1") >>"$ar_dir/out" 2>>"$ar_dir/stderr"; ar_rc=$?; [ "$ar_rc" = 0 ] || tail -n 3 "$ar_dir/stderr" >&2; echo "$ar_rc"; }
ar_has() { [ -f "$ar_dir/$2" ] || { echo 0; return 0; }; grep -c -F -- "$1" "$ar_dir/$2" || true; }
ar_rows() { awk -F'\t' '{ print $1 ":" $5 ":" $6 }' "$ar_dir/q/rush.paused" 2>/dev/null | tr '\n' ' ' | sed 's/ $//'; }
ar_row() { printf '%s\t7%s\t%s\tsha%s\t%s\tbatch\n' "$1" "$1" "${3:-$(date +%s)}" "$1" "$2" >> "$ar_dir/q/rush.paused"; }

# A restart GitHub keeps refusing is given up plainly.
ar_reset; ar_row 51 900; echo rerun-failed-jobs > "$ar_dir/wfail.txt"
eq "two refused restarts keep the wait" "0 0 51:900:batch" "$(ar_run 'turn_release_for 900') $(ar_run 'turn_release_for 900') $(ar_rows)"
eq "the third gives it up: no row, said once on the change" "0|1 1" "$(ar_run 'turn_release_for 900')|$(ar_rows)$(ar_has 'so the queue stops asking' said) $(ar_has '51	GitHub would not start' notes)"
eq "so the ordinary retry has it again, and its row says why" "51 its checks could not be started again after a batch, so it is retried like any other change" \
  "$( (set -e; ar_src; echo "$(rush_unpaused "$(printf '51\tfalse\tMERGEABLE\tred\tmain')" | cut -f1) $(turn_gave_up_say 51 'still running CI')") )"
eq "another change keeps its own words" "still running CI" "$( (set -e; ar_src; turn_gave_up_say 52 'still running CI') )"
ar_reset; ar_row 51 900 $(( $(date +%s) - 4800 )); echo rerun-failed-jobs > "$ar_dir/wfail.txt"
eq "a batch long gone is given up at the first refusal" "0|" "$(ar_run 'turn_release_for 900')|$(ar_rows)"
ar_reset; printf '51\t751\t1\tsha51\t48\n' > "$ar_dir/q/rush.paused"; echo rerun-failed-jobs > "$ar_dir/wfail.txt"
eq "a rush's own pause is never given up" "0 51" "$(ar_run 'rush_resume; rush_resume; rush_resume; rush_resume') $(cut -f1 "$ar_dir/q/rush.paused")"

# A red batch that is halved hands its waiting changes to the halves.
ar_reset; ar_row 51 900; ar_row 52 900; printf 'refs/queue/paused-51-751-1-for-900-batch\tsha51\n' > "$ar_dir/refs.txt"
eq "closed red with two members: nothing is started again" "0 0 51:900:batch 52:900:batch" "$(ar_run 'turn_red_heir 900 "40 41"; turn_closed 900 "failed"') $(ar_has rerun write.calls) $(ar_rows)"
printf 'stage\ttesting\npr\t901\n' > "$ar_dir/q/batch.state"
eq "the first half takes them over, here and on GitHub" "0 51:901:batch 52:901:batch 1 2 0" \
  "$(ar_run 'turn_now') $(ar_rows) $(ar_has 'DELETE repos/{owner}/{repo}/git/refs/queue/paused-51-751' write.calls) $(ar_has 'for-901-batch' write.calls) $(ar_has rerun write.calls)"
for ar_why in '"40"' '"40 41"; QUEUE_NO_HALVING=1; turn_handing=; turn_red_heir 900 "40 41"' '""; main_red_issue() { echo 7; }; turn_red_heir 900 "40 41"'; do
  ar_reset; ar_row 51 900
  eq "not halved (one change, halving off, main red): they start at once" "0 1" "$(ar_run "turn_red_heir 900 $ar_why; turn_closed 900 failed") $(ar_has 'runs/751/rerun-failed-jobs' write.calls)"
done
eq "both ways a red batch is closed ask first" "1 1" "$(grep -c 'turn_red_heir "\$batch_pr".*close_pr "\$batch_pr"' "$ar_q/batch.sh") $(grep -c 'turn_red_heir "\$1" "\$2"; close_pr' "$ar_q/wake-batch.sh")"

# An older batch landed just before a new one opens starts nothing.
ar_reset; ar_row 51 899
eq "its waiting changes are kept for the new batch" "0 0 899" "$(ar_run 'turn_handing=899; turn_release_for 899') $(ar_has rerun write.calls) $(cat "$ar_dir/q/turn.handover")"
eq "batch.sh names the older batch before it lands it" "1" "$(grep -c 'turn_handing=\$old; .*old_batch_land "\$old"' "$ar_q/batch.sh")"

# Unsticking goes on beside a change waiting for a batch, and passes it by.
ar_unstick='pr_field() { echo x; }; mergeable_word() { echo MERGEABLE; }; gitb() { return 1; }; drop_members() { printf "%s\n" "$1" | awk -F"\t" -v d=" $(echo $2) " "index(d, \" \" \$1 \" \") == 0"; }; pr_rollup() { echo "$1" >> "$ar_dir/read"; echo green; }; unstick_one'
ar_reset; ar_row 51 900; printf '51\tfalse\tsha51\tmain\n52\tfalse\tsha52\tmain\n' > "$ar_dir/open.txt"
eq "a row waiting for a batch is passed by and the rest are looked at" "0 sha52" "$(ar_run "$ar_unstick") $(tr '\n' ' ' < "$ar_dir/read" | sed 's/ $//')"
ar_reset; printf '51\t751\t1\tsha51\t48\n' > "$ar_dir/q/rush.paused"
eq "a change paused for a rush still switches it off" "0 0" "$(ar_run "$ar_unstick") $(ar_has 'pulls?state=open' gh.calls)"

# A second queue run reads what the first just stopped before it retries.
ar_reset; : > "$ar_dir/refs.txt"
eq "read at the start, nothing waits; read again before the retry, the other run's stop is there" "0 51:900:batch" \
  "$(ar_run 'rush_paused_load; printf "refs/queue/paused-51-751-1700-for-900-batch\tsha51\n" > "$ar_dir/refs.txt"; rush_paused_load; [ ! -s "$flaky_dir/rush.paused" ]; turn_rows_again') $(ar_rows)"
echo matching-refs > "$ar_dir/fail.txt"
eq "a failed read ends 0" "0" "$(ar_run 'turn_rows_again')"
ar_mq=$root/templates/scripts/ci/merge-queue.sh
eq "the drain reads them before its retry step" "yes" "$(awk '/turn_rows_again/ { a = NR } /for r in \$\(drain_retry/ { b = NR } END { if (a && a < b) print "yes" }' "$ar_mq")"

# A batch built by hand, and drafts, are said plainly.
eq "QUEUE.md says when a batch built by hand holds the rest, and that drafts wait too" "1 1" \
  "$(grep -c 'built by hand holds the rest only at each queue run' "$root/templates/scripts/ci/QUEUE.md") $(grep -c 'A draft pull request.s checks wait' "$root/templates/scripts/ci/QUEUE.md")"

# "After the batch" is said only while a batch exists (#3715).
ar_told='requests_answer r1 land-now 51 next-after-batch'
ar_reset
eq "told after the batch, the batch is gone: told it goes when the queue is free" "0 1" "$(ar_run "$ar_told; requests_unbatched; requests_unbatched") $(ar_has 'request: land-now #51: after-drain' said)"
ar_reset; echo 900 > "$ar_dir/open.txt"
eq "a batch still carrying it keeps the words" "0 0" "$(ar_run "requests_answer r1 land-now 40 next-after-batch; requests_unbatched") $(ar_has 'after-drain' said)"
ar_reset; echo 'pulls?state=open' > "$ar_dir/fail.txt"
eq "batches that cannot be read change nothing" "0 0 1" "$(ar_run "$ar_told; requests_unbatched") $(ar_has 'after-drain' said) $(ar_has r1 q/requests.batched)"
ar_reset; echo closed > "$ar_dir/state"
eq "a change already closed is answered by the next tick, not here" "0 0" "$(ar_run "$ar_told; requests_unbatched") $(ar_has 'after-drain' said)"
eq "with no batch open a pressed change that is green lands at once" "serial-now" "$( (set -e; ar_src; land_next_step green "" no no) )"
eq "each drain tick and the drain's end take the words back" "1 1" "$(grep -c '"\$1" != drain \] || requests_unbatched' "$ar_q/requests.sh") $(grep -c '(requests_unbatched)' "$ar_mq")"

# The line too long for one batch is published with how many batches it takes (#3715).
ar_open=$(for ar_n in 51 52 53 54 55 56 57 58 59 60; do printf '%s\tPlanter %s\tgreen\tgreen and waiting to merge\n' "$ar_n" "$ar_n"; done)
eq "ten green with eight a batch: two batches" '{"version":1,"longLine":{"changes":10,"batches":2}}' "$( (set -e; ar_src; long_line_json_add '{"version":1}' "$ar_open" "" 8) )"
eq "those in the running batch are not in the line" '{"version":1}' "$( (set -e; ar_src; long_line_json_add '{"version":1}' "$ar_open" "51 52" 8) )"
eq "nothing open adds nothing" '{"version":1}' "$( (set -e; ar_src; long_line_json_add '{"version":1}' "" "" "") )"

# A batch a person opened again with its check running is left alone (#3715).
ar_settle='members=""; in_run=""; settled=""; required_on() { echo failed; }; turn_batch_live() { echo live; }; red_failed_checks() { echo "job tests (packages)"; }; check_lines() { :; }; old_batch_settle 900; printf "%s|" "$in_run" > "$ar_dir/inrun"'
ar_reset; echo 1 > "$ar_dir/reopened"; echo in_progress > "$ar_dir/headruns"
eq "reopened, its check going: not closed, its changes wait" "0 0  900|" "$(ar_run "$ar_settle") $(ar_has 'state=closed' write.calls) $(cat "$ar_dir/inrun")"
echo completed > "$ar_dir/headruns"
eq "once that check has ended it is closed, naming the part" "0 1 1" "$(ar_run "$ar_settle") $(ar_has 'state=closed' write.calls) $(ar_has 'The part that failed: tests (packages).' notes)"
ar_reset; echo in_progress > "$ar_dir/headruns"
eq "a batch nobody reopened is closed as before" "0 1" "$(ar_run "$ar_settle") $(ar_has 'state=closed' write.calls)"
ar_reset; echo '/events' > "$ar_dir/fail.txt"
eq "a history that cannot be read is no reopening" "no" "$( (set -e; ar_src; batch_left_reopened 900 sha900 && echo yes || echo no) )"

# A landing pass reads a member's record once: settling and tidying take what was already read (#6229).
ar_once='. "$ar_q/state.sh"; gh() { printf "%s\n" "$*" >> "$ar_dir/gh.calls"; case "$*" in *"/pulls/900 "*) printf "sha900\n- #40 Water the beds\n- #41 Shade the seedlings\n" ;; *"--jq [.head.ref"*) printf "beds\tsha40\tBeds\tfalse\tclean\tmain\t%s\t\n" "$(cat "$ar_dir/state" 2>/dev/null || echo open)" ;; *"--jq .merged"*) echo true ;; esac; return 0; }; required_on() { echo failed; }; '
ar_one='members=""; in_run=""; settled=""; batch_left_reopened() { return 1; }; closed_batch_runs() { :; }; old_batch_settle 900'
ar_reset
eq "a member whose record says open is not asked again whether it merged" "0 2 0" "$(ar_run "$ar_once$ar_one") $(ar_has '[.head.ref' gh.calls) $(ar_has '.merged' gh.calls)"
ar_reset; echo closed > "$ar_dir/state"
eq "one no longer open is asked, and a batch whose member landed alone is closed" "0 2 1" "$(ar_run "$ar_once$ar_one") $(ar_has '.merged' gh.calls) $(ar_has 'landed on their own' notes)"
ar_land='. "$ar_q/state.sh"; batch_members_open() { :; }; fetch_base() { :; }; batch_proves() { :; }; landed_members() { :; }; tidy_worktree() { echo "$1" >> "$ar_dir/tidied"; }; gh_write() { echo abc; }; old_batch_land 900 "40 41" >/dev/null'
ar_reset; printf 'beds\tsha40\n' > "$ar_dir/q/pr-40.tsv"; printf 'shade\tsha41\n' > "$ar_dir/q/pr-41.tsv"; touch -t 202001010000 "$ar_dir/q/pr-40.tsv" "$ar_dir/q/pr-41.tsv"
eq "a landed member's folder is tidied by the branch name already read, with no read for it" "0 beds shade 0" "$(ar_run "$ar_land") $(tr '\n' ' ' < "$ar_dir/tidied" | sed 's/ $//') $(ar_has '[.head.ref' gh.calls)"

# Its closing comment also names the change the failed test follows (#5349).
ar_named='. "$root/templates/scripts/ci/run-lib.sh"; . "$ar_q/runs.sh"; . "$ar_q/halve.sh"; gh() { printf "%s\n" "$*" >> "$ar_dir/gh.calls"; if [ -s "$ar_dir/fail.txt" ]; then case "$*" in *"$(cat "$ar_dir/fail.txt")"*) return 1 ;; esac; fi; case "$*" in "run list"*) printf "7900\tcompleted\tfailure\n" ;; "run view"*) echo " FAIL  test/beds.test.ts > waters every bed" ;; *"/pulls/40/files"*) echo test/beds.test.ts ;; *"/pulls/41/files"*) echo test/shade.test.ts ;; *"/pulls/900 "*".head.sha)\\n"*) printf "sha900\n- #40 Water the beds\n- #41 Shade the seedlings\n" ;; *"/pulls/900 --jq .head.ref"*) echo batch-900 ;; *"/pulls/900 --jq .head.sha"*) echo sha900 ;; *"/pulls/900 --jq .body"*) printf -- "- #40 Water the beds\n- #41 Shade the seedlings\n" ;; esac; return 0; }; '
ar_reset
eq "a red batch's closing comment names the change its failed test follows" "0 1 1" "$(ar_run "$ar_named$ar_settle") $(ar_has 'state=closed' write.calls) $(ar_has 'The part that failed: tests (packages). The failing test follows the files of #40.' notes)"
ar_reset; echo 'run view' > "$ar_dir/fail.txt"
eq "a log that cannot be read still closes it, naming the part alone" "0 1 1 0" "$(ar_run "$ar_named$ar_settle") $(ar_has 'state=closed' write.calls) $(ar_has 'The part that failed: tests (packages).' notes) $(ar_has 'failing test follows' notes)"
rm -rf "$ar_dir"
