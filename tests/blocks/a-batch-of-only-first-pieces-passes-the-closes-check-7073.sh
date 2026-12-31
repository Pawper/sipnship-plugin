# A batch whose members all say "Part of" carries no closing line, and still passes the closes check (7073); a body rule
# that fails on the batch's own text is never read as main being red.
section 'a batch of only first pieces passes the closes check, and a body rule is not main red (7073)'
bp_dir="$root/templates/scripts/ci"
bp_body=$(printf '<!-- merge-queue:batch -->\nOne integration run for the pull requests below, merged in this order with merge commits.\n\n- #69 Water plan for the rooftop beds. Closes #69\n- #70 Dry bed warning. Closes #70\n')
bp_run() { # IMPL BRANCH BODY
  PR_BODY=$3 GITHUB_HEAD_REF=$2 GH_TOKEN= GITHUB_TOKEN= GITHUB_REF= COMMIT_MESSAGES_CMD= $1 >/dev/null 2>&1; echo $?
}
for bp_impl in "sh $bp_dir/closes-check-shell.sh" "node $bp_dir/closes-check.mjs"; do
  case "$bp_impl" in node*) command -v node >/dev/null 2>&1 || continue ;; esac
  eq "the queue's batch with no closing line passes ($bp_impl)" "0" "$(bp_run "$bp_impl" batch-2026-12-30-231500 "$bp_body")"
  eq "the same text on an ordinary branch still fails ($bp_impl)" "1" "$(bp_run "$bp_impl" fix-the-beds "$bp_body")"
  eq "a batch branch without the marker still fails ($bp_impl)" "1" "$(bp_run "$bp_impl" batch-2026-12-30-231500 'Water the beds')"
done
. "$root/templates/scripts/ci/queue/rules-red.sh"
eq "a failed closes check alone is the batch's own body" "yes" "$(red_body_rule 'Fail when a pull request closes no issue, or names a leftover that is not open')"
eq "a failed closes check beside a failed test step is not only the body" "no" "$(red_body_rule "$(printf 'Fail when a pull request closes no issue, or names a leftover that is not open\nRun the tests')")"
eq "no failed step is not a body rule" "no" "$(red_body_rule '')"
