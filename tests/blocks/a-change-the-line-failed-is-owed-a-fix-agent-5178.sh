section 'a change the line failed is owed a fix agent, and one the line still checks is not red (#5178)'
# The case: "Frost alerts" in Maya's rooftop-garden app handed its checks to the line. The job that hands over ended green,
# the line's commit status said failure, and the look read only the check runs, so nobody was sent.
. "$root/hooks/scripts/board-checks-lib.sh"; . "$root/scripts/drive/plan-green-lib.sh"
lf_dir=$SUITE_TMP_ROOT/line-failed; mkdir -p "$lf_dir/bin"
cat > "$lf_dir/bin/gh" <<'LFGHEOF'
#!/bin/sh
# A stand-in for gh api: pulls in $FAKE/pulls, check runs in $FAKE/checks, the "CI passed" statuses' states, newest first, in $FAKE/statuses.
[ "$1" = auth ] && exit 0
shift; url=
while [ $# -gt 0 ]; do case "$1" in repos/*) url=$1 ;; esac; shift; done
case "$url" in
  "repos/{owner}/{repo}/pulls?state=open"*) cat "$FAKE/pulls" ;;
  "repos/{owner}/{repo}/commits/"*"/check-runs"*) cat "$FAKE/checks" ;;
  "repos/{owner}/{repo}/commits/"*"/statuses"*) echo read >> "$FAKE/status-reads"; cat "$FAKE/statuses" 2>/dev/null ;;
  "repos/{owner}/{repo}/commits/"*) echo 1000 ;;
esac
LFGHEOF
chmod +x "$lf_dir/bin/gh"
printf '190\037def456\037\037\03762\n' > "$lf_dir/pulls"
printf 'completed\tskipped\tclassify\t71\ncompleted\tskipped\tchecks\t71\ncompleted\tsuccess\tCI passed\t71\n' > "$lf_dir/checks"
lf_look() { (cd "$lf_dir" && FAKE="$lf_dir" PATH="$lf_dir/bin:$PATH" sh "$root/scripts/drive/fix-owed.sh"); }
lf_say() { (FAKE="$lf_dir"; export FAKE; PATH="$lf_dir/bin:$PATH"; checks_say "$(head_check_lines def456)"); }
printf 'failure\npending\n' > "$lf_dir/statuses"
eq "green check runs and a failed line: one agent is owed" "fix-agent 190" "$(lf_look)"
eq "the plan's reading of the same commit is red too" "yes no failed" "$(lf_say)"
printf 'pending\n' > "$lf_dir/statuses"
eq "a line still waiting is not red" "|no yes waiting" "$(lf_look)|$(lf_say)"
printf 'error\n' > "$lf_dir/statuses"
eq "a line run that ended with no verdict is not red either" "|no yes waiting" "$(lf_look)|$(lf_say)"
printf 'success\n' > "$lf_dir/statuses"
printf 'completed\tskipped\tchecks\t71\ncompleted\tfailure\tCI passed\t71\n' > "$lf_dir/checks"
eq "a line that passed stands in for the hand-over job's failure" "|no no passed" "$(lf_look)|$(lf_say)"
rm -f "$lf_dir/status-reads"; printf 'failure\n' > "$lf_dir/statuses"
printf 'completed\tsuccess\tchecks\t71\ncompleted\tsuccess\tCI passed\t71\n' > "$lf_dir/checks"
eq "a commit whose own run ran its checks costs no status read" "|0" "$(lf_look)|$(cat "$lf_dir/status-reads" 2>/dev/null | wc -l | tr -d ' ')"
eq "the plan puts the line's word into the job lines its one read gave" "1" "$(grep -c 'line_checks "\$phj_lines" "\$p_sha"' "$root/scripts/drive/pr-read-lib.sh")"
