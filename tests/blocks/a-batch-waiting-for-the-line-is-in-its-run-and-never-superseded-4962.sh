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
        *"event=workflow_dispatch"*) [ -z "${B4962_FAIL:-}" ] || return 1; [ -z "${B4962_DISP:-}" ] || printf '%b\n' "$B4962_DISP" ;;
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
# 2026-12-22: nothing landed for four hours because each batch was closed at 30 minutes while the line still had its parts queued and
# running, one part waiting half an hour for a machine (#5591). Past the limit the line's parts decide, never the clock. The clock is a
# number here (the batch's age), and nothing asserts how long anything took.
b5591_busy="in_progress\tdispatched (web-2) for #900\nqueued\tdispatched (shell-6) for #900\nqueued\tdispatched (shell-7) for #900\nin_progress\tdispatched (shell-6) for #901\nqueued\tdispatched (web-1) for #9000"
b5591_none="in_progress\tdispatched (shell-6) for #901\nqueued\tdispatched (web-1) for #9000"
eq "the line's parts for a batch are counted: one running, two waiting, other changes' and longer numbers not counted" "1 2" "$(B4962_DISP=$b5591_busy b4962_run 'turn_line_busy 900' | tail -n 1)"
eq "none of its parts left reads as 0 0, the line gone silent" "0 0" "$(B4962_DISP=$b5591_none b4962_run 'turn_line_busy 900' | tail -n 1)"
eq "a batch past the limit whose parts are still queued and running is in its run, not ended" "live" "$(B4962_AGE=2400 B4962_DISP=$b5591_busy B4962_WORD=$b4962_pend b4962_live)"
eq "the same batch with no part left is ended, as before" "ended" "$(B4962_AGE=2400 B4962_DISP=$b5591_none B4962_WORD=$b4962_pend b4962_live)"
eq "past the limit with its parts still queued or running, the batch is not closed: it stays in its run, its members waiting" "settled=[] in_run=[900] closed=[]" "$(B4962_AGE=2400 B4962_DISP=$b5591_busy B4962_WORD=$b4962_pend b4962_end | tr '\n' ' ' | sed 's/ *$//')"
eq "the log says it is still being checked, with the running and waiting counts" "yes" "$(B4962_AGE=2400 B4962_DISP=$b5591_busy B4962_WORD=$b4962_pend b4962_run 'turn_batch_live 900 >/dev/null; . "$b4962_q/old-batch.sh"; required_check() { echo passed; }; close_pr() { :; }; round=1; settled=""; members=""; in_run=""; bp_sha=sha900; bm="40 42"; old_batch_ended 900' | grep -q 'round 1: batch #900 is still being checked: 1 running, 2 waiting;' && echo yes || echo no)"
eq "a part list that cannot be read closes nothing" "settled=[] in_run=[900] closed=[]" "$(B4962_FAIL=1 B4962_AGE=2400 B4962_WORD=$b4962_pend b4962_end | tr '\n' ' ' | sed 's/ *$//')"
rm -rf "$b4962_dir"
