section 'no machine works for something that has ended (#3659)'
ER_LIB=1; ENDED_RUNS_LIB=1; . "$root/templates/scripts/ci/cancel-ended-runs.sh"; unset ENDED_RUNS_LIB
er_open=$(printf 'beds-fix aaa111\nwater-timer bbb222\n')
eq "a run for an open pull request at its own commit is wanted" "" "$(ended_run_reason beds-fix aaa111 900 2 "$er_open")"
eq "a run for a branch with no open pull request has ended" "its branch has no open pull request" "$(ended_run_reason batch-closed ccc333 900 2 "$er_open")"
eq "a run for an older commit of an open pull request has ended" "a newer commit replaced the one it was for" "$(ended_run_reason beds-fix old000 900 2 "$er_open")"
eq "a batch branch whose pull request is closed has ended, running or not" "its branch has no open pull request" "$(ended_run_reason batch-2026-12-03-1 ddd444 4000 2 "$er_open")"
eq "a run younger than three minutes is never judged, so a pull request just opened keeps its run" "" "$(ended_run_reason new-branch eee555 60 2 "$er_open")"
eq "main's own runs are never touched" "" "$(ended_run_reason main fff666 9000 2 "$er_open")"
eq "a cut-short list of open pull requests judges nothing" "" "$(ended_run_reason batch-closed ccc333 900 100 "$er_open")"
eq "the tick cancels ended runs whether or not a drain holds the lock" "1" "$(sed -n '1,/A drain is running/p' "$root/templates/scripts/ci/queue/keep.sh" | grep -c 'cancel-ended-runs.sh')"
eq "the script reads running runs as well as queued ones" "1" "$(grep -c 'for st in queued in_progress' "$root/templates/scripts/ci/cancel-ended-runs.sh")"
# Closing a batch cancels its run in the same step; a member's run is cancelled the same way.
er_dir=$(mktemp -d); mkdir -p "$er_dir/bin"
cat > "$er_dir/bin/gh" <<'GH'
#!/bin/sh
echo "gh $*" >> "$ER_LOG"
case "$*" in
  *"pulls/9 --jq .head.ref"*) echo batch-2026-12-03-1 ;;
  "run list --branch batch-2026-12-03-1"*) printf '111\n112\n' ;;
  *"actions/runs/11"*"--jq .status"*) echo completed ;;
esac
GH
chmod +x "$er_dir/bin/gh"
er_close() { ER_LOG="$er_dir/log"; export ER_LOG; : > "$ER_LOG"; PATH="$er_dir/bin:$PATH"; gh_write() { gh "$@"; }; queue_note_post() { :; }; sleep() { :; }
  eval "$(sed -n '/^close_pr() {/,/^}/p;/^cancel_branch_runs() {/,/^}/p' "$root/templates/scripts/ci/queue/old-batch.sh")"; "$@"; }
er_out=$(er_close close_pr 9 "Superseded by a new batch")
eq "closing a batch cancels each unfinished run of its branch and says so" "closed batch PR #9: Superseded by a new batch
cancelled run 111 on batch-2026-12-03-1: its pull request #9 was closed
cancelled run 112 on batch-2026-12-03-1: its pull request #9 was closed" "$er_out"
eq "the pull request is closed before its run is cancelled" "1" "$(awk '/-X PATCH/ { p = NR } /run cancel 111/ { c = NR } END { print (p && c && p < c) ? 1 : 0 }' "$er_dir/log")"
eq "a run that has finished is not force-cancelled" "0" "$(grep -c force-cancel "$er_dir/log")"
eq "the batch builder cancels a member's run through the same step" "1" "$(grep -c 'cancel_branch_runs "\$(pr_field "\$pr" 1)"' "$root/templates/scripts/ci/queue/batch.sh")"
mv "$er_dir" "$er_dir.done" 2>/dev/null || true
block_end
