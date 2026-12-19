section 'a batch the line has not started is rung for once, by a note in its body no person sees (queue, #4982)'
# Seen on 2026-12-19: batch #900 (#40 "Water the beds", #42 "Shade the seedlings") was opened with the line on. Its head carried only the
# waiting word, "Waiting for the line to check this change", and the line sent none of its parts, because the service had lost the
# pull request's events. The queue's passes said "still running CI" for 35 minutes. A pass must notice a head with no "CI part:" status a
# few minutes after the batch opened and ring for it once, by an edit of the batch's body (a pull request event; nothing a person sees).
b4982_q="$root/templates/scripts/ci/queue"
b4982_dir=$(mktemp -d)
b4982_wait=$(printf "pending\tWaiting for SipNShip's line")
b4982_run() {
  (
    . "$root/templates/scripts/ci/batch-lib.sh"; . "$b4982_q/turn.sh"; . "$b4982_q/rules-serial.sh"
    . "$b4982_q/line-batch.sh"; . "$b4982_q/line-read.sh"; . "$b4982_q/old-batch.sh"; . "$b4982_q/wake-batch.sh"
    flaky_dir=$b4982_dir/q; mkdir -p "$flaky_dir"; tab=$(printf '\t'); round=1; say() { echo "$*"; }
    now=$(date +%s)
    gh() {
      case "$*" in
        *"--jq .head.sha"*) echo sha900 ;;
        *"--jq .created_at"*) date -u -d "@$(( now - ${B4982_AGE:-420} ))" +%Y-%m-%dT%H:%M:%SZ ;;
        *"--jq .body"*) printf '%s\n' "Batch of #40 and #42." ; [ -z "${B4982_RUNG:-}" ] || printf '<!-- merge-queue:ring %s -->\n' "$(( now - B4982_RUNG ))" ;;
        *"commits/sha900/check-runs"*) printf 'classify\tcompleted\tskipped\nchecks\tcompleted\tskipped\nCI passed\tcompleted\tsuccess\n' ;;
        *"commits/sha900/statuses"*"startswith"*) echo "${B4982_PARTS:-0}" ;;
        *"commits/sha900/statuses"*) printf '%s\n' "${B4982_WORD:-}" ;;
      esac
      return 0
    }
    gh_write() { echo x >> "$b4982_dir/rings"; printf '%s\n' "$*" > "$b4982_dir/ring.args"; }
    eval "$1"
  ) 2>&1
}
b4982_pass() { rm -f "$b4982_dir/rings" "$b4982_dir/ring.args"; b4982_run 'batch_ring_unstarted 900' > "$b4982_dir/out"; echo "rings=$(cat "$b4982_dir/rings" 2>/dev/null | wc -l | tr -d ' ')"; }

eq "a batch with only the waiting word five minutes after it opened is rung for once" "rings=1" "$(B4982_WORD=$b4982_wait b4982_pass)"
eq "the ring is an edit of the batch's body that adds one hidden note, so no person sees a label or a comment" "yes" "$(grep -q 'pulls/900' "$b4982_dir/ring.args" && grep -q 'merge-queue:ring' "$b4982_dir/ring.args" && ! grep -q 'labels\|comments' "$b4982_dir/ring.args" && echo yes || echo no)"
eq "the pass says so in one plain line" "yes" "$(grep -c 'batch #900' "$b4982_dir/out" | sed 's/^1$/yes/')"
eq "a batch with a part running is not rung for" "rings=0" "$(B4982_PARTS=1 B4982_WORD=$b4982_wait b4982_pass)"
eq "a second pass within ten minutes does not ring again" "rings=0" "$(B4982_RUNG=180 B4982_WORD=$b4982_wait b4982_pass)"
eq "a ring more than ten minutes old is followed by another" "rings=1" "$(B4982_RUNG=660 B4982_WORD=$b4982_wait b4982_pass)"
eq "a batch only two minutes old is not rung for yet" "rings=0" "$(B4982_AGE=120 B4982_WORD=$b4982_wait b4982_pass)"
eq "a batch the line has already passed is not rung for" "rings=0" "$(B4982_WORD=$(printf "success\tEvery check passed") b4982_pass)"
# The settling of an open batch (old_batch_settle's wait, old_batch_ended's last line) makes the ring, so a pass that ends to wait does it.
eq "the settling of a batch whose run ended asks for the ring too" "rings=1" "$(B4982_WORD=$b4982_wait b4982_run 'rm -f "'"$b4982_dir"'/rings"; required_check() { echo passed; }; settled=""; members=""; in_run=""; bp_sha=sha900; bm="40 42"; old_batch_ended 900 >/dev/null; echo "rings=$(cat "'"$b4982_dir"'/rings" 2>/dev/null | wc -l | tr -d " ")"' | tail -n 1)"
rm -rf "$b4982_dir"
