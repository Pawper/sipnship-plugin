section 'a batch whose checks wait for the line is in its run, so no new batch replaces it (queue, #4962)'
# Seen on 2026-12-19: batch #900 (#40 "Water the beds", #42 "Shade the seedlings") was opened with the line on. Its own run was a
# 19-second hand-over run (classify and checks skipped, "CI passed" a waiting success) and the line's real run was still going,
# written as commit statuses. Eleven minutes later a new batch's step read only that ended run, called #900 "ended" rather than in
# its run, and closed it as superseded, so its run was thrown away. The step must read the line's word too.
b4962_q="$root/templates/scripts/ci/queue"
b4962_dir=$(mktemp -d)
b4962_run() {
  (
    . "$root/templates/scripts/ci/batch-lib.sh"; . "$b4962_q/turn.sh"; . "$b4962_q/rules-serial.sh"
    . "$b4962_q/line-batch.sh"; . "$b4962_q/line-read.sh"; . "$b4962_q/open-batches.sh"
    flaky_dir=$b4962_dir/q; mkdir -p "$flaky_dir"; tab=$(printf '\t'); say() { echo "$*"; }
    gh() {
      case "$*" in
        *"pulls?state=open"*) echo 900 ;;
        *"--jq .created_at"*) date -u -d "@$(( $(date +%s) - ${B4962_AGE:-660} ))" +%Y-%m-%dT%H:%M:%SZ ;;
        *"/pulls/900 "*"created_at"*) printf '%s\tbatch-900\n' "$(( $(date +%s) - ${B4962_AGE:-660} ))" ;;
        *"/pulls/900 "*"head.sha"*) echo sha900 ;;
        *"runs?branch=batch-900"*) printf 'completed\t%s\t501\t%s\n' "$(( $(date +%s) - ${B4962_AGE:-660} + 5 ))" "$(( $(date +%s) - ${B4962_AGE:-660} + 24 ))" ;;
        *"commits/sha900/check-runs"*) printf 'classify\tcompleted\tskipped\nchecks\tcompleted\tskipped\nCI passed\tcompleted\tsuccess\n' ;;
        *"commits/sha900/statuses"*) [ -z "${B4962_WORD:-}" ] || printf '%s\n' "$B4962_WORD" ;;
      esac
      return 0
    }
    eval "$1"
  ) 2>&1
}
b4962_live() { b4962_run 'turn_batch_live 900' | tail -n 1; }
b4962_gate() { b4962_run 'batch_open_gate open; echo "rc=$?"' | tail -n 1; }

eq "a batch whose line status still waits is in its run, though its own run ended minutes ago" "live" "$(B4962_WORD=$(printf "pending\tWaiting for SipNShip's line") b4962_live)"
eq "and so is one the line has not said anything on yet" "live" "$(B4962_WORD='' b4962_live)"
eq "the open step stops for it, closing nothing: the gate refuses to go on" "rc=1" "$(B4962_WORD=$(printf "pending\tWaiting for SipNShip's line") b4962_gate)"
eq "once the line has passed it, its run has ended and it is landed as before" "ended" "$(B4962_WORD=$(printf "success\tEvery check passed") b4962_live)"
eq "once the line failed it, its run has ended too, so it is settled as failed" "ended" "$(B4962_WORD=$(printf "failure\tFailed: shell-7") b4962_live)"
eq "a batch waiting for the line past the limit (30 minutes) holds nobody for ever" "ended" "$(B4962_AGE=2400 B4962_WORD=$(printf "pending\tWaiting for SipNShip's line") b4962_live)"
# Past the limit with the line still silent, the settling closes it (old_batch_ended), so its changes are put together again.
b4962_end() {
  rm -f "$b4962_dir/closed"
  b4962_run '. "$b4962_q/old-batch.sh"; required_check() { echo passed; }; close_pr() { echo "$1" >> "'"$b4962_dir"'/closed"; }; round=1; settled=""; members=""; in_run=""; bp_sha=sha900; bm="40 42"; old_batch_ended 900 >/dev/null; echo "settled=[$(echo $settled)] in_run=[$(echo $in_run)]"' | tail -n 1
  echo "closed=[$(cat "$b4962_dir/closed" 2>/dev/null | tr '\n' ' ' | sed 's/ *$//')]"
}
b4962_pend=$(printf "pending\tWaiting for SipNShip's line")
eq "waiting for the line past the limit: the batch is closed and settled out, never held" "settled=[900] in_run=[] closed=[900]" "$(B4962_AGE=2400 B4962_WORD=$b4962_pend b4962_end | tr '\n' ' ' | sed 's/ *$//')"
eq "inside the limit it stays in its run, its members waiting, nothing closed" "settled=[] in_run=[900] closed=[]" "$(B4962_WORD=$b4962_pend b4962_end | tr '\n' ' ' | sed 's/ *$//')"
eq "past the limit with the line's word given (passed), this rule closes nothing" "settled=[] in_run=[900] closed=[]" "$(B4962_AGE=2400 B4962_WORD=$(printf "success\tEvery check passed") b4962_end | tr '\n' ' ' | sed 's/ *$//')"
rm -rf "$b4962_dir"
