section 'a slow read never leaves a look with nothing started (drive, #6010)'
# Maya's rooftop-garden app, Auto Drive on, one unit proposed. One read at a time does not answer.
sr_d=$(mktemp -d); mkdir -p "$sr_d/bin"
cat > "$sr_d/bin/gh" <<'FAKE'
#!/bin/sh
case "$*" in *"${SR_SLOW:-no such read}"*) exec sleep 30 ;; esac
case "$*" in
  "auth status") exit 0 ;;
  *labels=drive*) printf '99\tdrive,drive:auto\t1\n' ;;
  "api user --jq .login") echo maya-drive ;;
  *issues/99/comments*) cat "$SR_DIR/comments" ;;
esac
exit 0
FAKE
chmod +x "$sr_d/bin/gh"
printf '2026-12-06T23:00:00Z\tsipnship[bot]\tProposed next round.\\n\\n<!-- sipnship-proposal {"status":"proposed","units":[{"issues":[214],"areas":["beds"],"listed":true}],"held":[]} -->\n' > "$sr_d/comments"
sr_look() { ( cd "$sr_d" && rm -rf .scratch && SR_DIR="$sr_d" SR_SLOW="$1" APPROVAL_READ_SECONDS=2 WORKTREE_ACCESS_CHECK= COMMANDS_ACCESS_CHECK=off PATH="$sr_d/bin:$PATH" sh "$root/scripts/drive/approval.sh" 2>/dev/null ); }
eq "a slow read that decides nothing: the approved unit still starts" "1" "$(sr_look 'api user' | grep -c '^dispatch 214')"
sr_out=$(sr_look 'state:in-progress')
eq "the work in progress not read: nothing new starts, and the slow read is named" "0 1" "$(printf '%s\n' "$sr_out" | grep -c '^dispatch') $(printf '%s\n' "$sr_out" | grep -c '^nothing: GitHub did not answer in time when the approval read the list of work in progress')"
eq "the proposal not read: it says so, never that there is none" "1" "$(sr_look 'issues/99/comments' | grep -c '^nothing: GitHub did not answer in time when the approval read the comments on #99')"
eq "a cut read holds only the goals that start an agent" "drain-queue|held: 1|approved by Auto Drive" "$( (cd "$sr_d" && . "$root/scripts/drive/approval-time-lib.sh" && mkdir -p .scratch/drive && echo 'the branches' > "$AP_CUT_FILE" && reply_by='Auto Drive' && ap_cut_gate "$(printf 'drain-queue\ndispatch 214')") | sed 's/^held: GitHub.*/held: 1/' | tr '\n' '|' | sed 's/|$//' )"
# The look's own bound ends an approval that never comes back, and says the step it got to.
printf 'mkdir -p .scratch/drive; echo "approval: step comments read, 3s in" >> .scratch/drive/approval-steps.txt; exec sleep 30\n' > "$sr_d/slow.sh"
printf 'echo "proposal for Friday"\n' > "$sr_d/plan.sh"; : > "$sr_d/none.sh"
sr_wake=$( cd "$sr_d" && rm -rf .scratch && WAKE_APPROVAL_SECONDS=3 WAKE_FIX_SIDE="$sr_d/none.sh" WAKE_CLAIM_STALE="$sr_d/none.sh" WAKE_FIX_OWED="$sr_d/none.sh" WAKE_FIX_MAIN_OWED="$sr_d/none.sh" WAKE_AHEAD="$sr_d/none.sh" WAKE_SPEND="$sr_d/none.sh" WAKE_UPDATE="$sr_d/none.sh" WAKE_PREPARE="$sr_d/none.sh" WAKE_PLAN="$sr_d/plan.sh" WAKE_APPROVAL="$sr_d/slow.sh" WAKE_REQUESTS="$sr_d/none.sh" PATH="$sr_d/bin:$PATH" sh "$root/scripts/drive/wake-check.sh" 2>/dev/null )
eq "an approval stopped at its bound names the step it got to" "1" "$(printf '%s\n' "$sr_wake" | grep -c '^nothing: the approval did not finish in 3 seconds (the last step it finished was "comments read")')"
# A holder read that never comes back is cut at the check's own time and named, so the look ends in its own words (#7074).
mkdir -p "$sr_d/slowclaim"; printf 'sleep 30\n' > "$sr_d/slowclaim/claim.sh"
sr_cut=$( cd "$sr_d" && rm -rf .scratch && . "$root/scripts/drive/approval-time-lib.sh" && mkdir -p .scratch/drive && here="$sr_d/slowclaim" && ap_t0=$(date +%s) && APPROVAL_SECONDS=1 && APPROVAL_CLAIM_MIN=1 && ap_claim_read 214 >/dev/null; ap_cut_reads )
eq "a holder read past the check's time is cut and named" "the holders of the work to start" "$sr_cut"
rm -rf "$sr_d"
