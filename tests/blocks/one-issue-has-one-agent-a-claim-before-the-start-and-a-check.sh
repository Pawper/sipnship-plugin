section 'one issue has one agent: a claim before the start, and a check as the agent'"'"'s first step (drive)'
. "$root/scripts/drive/claim-lib.sh"
cl_t=$(printf '\t')
cl_now=1000000
# Pure reading: an open pull request or a branch already works the issue; a free one says nothing.
cl_pulls=$(printf '55\t212,214\n56\t\n')
eq "an open pull request that closes the issue makes it busy, naming the pull request" "an open pull request (#55) already carries it" "$(claim_busy_reason 214 "$cl_pulls" "")"
eq "a branch named for the issue makes it busy" "a branch (issue-217-compost) already works it" "$(claim_busy_reason 217 "$cl_pulls" "$(printf 'main\nissue-217-compost\n')")"
eq "an issue with neither is free, and issue-21 is not issue-217" "" "$(claim_busy_reason 21 "$cl_pulls" "$(printf 'issue-217-compost\n')")"
# A branch left by a landed change makes its issue read as taken, even once its pull request ended (#2259): a branch is
# a real claim only when no pull request exists for it, or one is still open; a branch whose only pull request has
# merged or closed is free, whatever its name.
eq "a branch whose only pull request merged is free" "" "$(claim_busy_reason 217 "$cl_pulls" "$(printf 'issue-217-compost\n')" "$(printf 'issue-217-compost\tclosed\n')")"
eq "a branch whose only pull request closed (never merged) is free too" "" "$(claim_busy_reason 217 "$cl_pulls" "$(printf 'issue-217-compost\n')" "$(printf 'issue-217-compost\tclosed\n')")"
eq "a branch with an open pull request is still busy" "a branch (issue-217-compost) already works it" "$(claim_busy_reason 217 "$cl_pulls" "$(printf 'issue-217-compost\n')" "$(printf 'issue-217-compost\topen\n')")"
eq "a branch with no pull request at all is still busy, as before" "a branch (issue-217-compost) already works it" "$(claim_busy_reason 217 "$cl_pulls" "$(printf 'issue-217-compost\n')" "")"
eq "one of two pull requests for the branch still open keeps it busy" "a branch (issue-217-compost) already works it" "$(claim_busy_reason 217 "$cl_pulls" "$(printf 'issue-217-compost\n')" "$(printf 'issue-217-compost\tclosed\nissue-217-compost\topen\n')")"
eq "a branch whose open pull request closes a different issue is free for this one (a split issue, #3052)" "" "$(claim_busy_reason 217 "$cl_pulls" "$(printf 'issue-217-compost\n')" "$(printf 'issue-217-compost\topen\t2518\n')")"
eq "an open pull request on the branch that closes this issue keeps it busy" "a branch (issue-217-compost) already works it" "$(claim_busy_reason 217 "$cl_pulls" "$(printf 'issue-217-compost\n')" "$(printf 'issue-217-compost\topen\t2518,217\n')")"
eq "an open pull request naming no issue still keeps the branch busy" "a branch (issue-217-compost) already works it" "$(claim_busy_reason 217 "$cl_pulls" "$(printf 'issue-217-compost\n')" "$(printf 'issue-217-compost\topen\t\n')")"
# Two starters, one issue: the older claim wins and the later one stands down.
cl_two=$(printf '901\t%s\tClaim: drive-1\n902\t%s\tClaim: wake-2\n' "$((cl_now - 60))" "$((cl_now - 59))")
eq "of two live claims the lower comment number holds the issue" "drive-1" "$(claim_winner "$cl_two" "$cl_now" 14400)"
eq "the later starter finds it is not the winner" "no" "$([ "$(claim_winner "$cl_two" "$cl_now" 14400)" = wake-2 ] && echo yes || echo no)"
cl_rel=$(printf '901\t%s\tClaim: drive-1\n902\t%s\tClaim: wake-2\n903\t%s\tClaim released: drive-1\n' "$((cl_now - 60))" "$((cl_now - 59))" "$((cl_now - 10))")
eq "a released claim no longer holds it, so the next one does" "wake-2" "$(claim_winner "$cl_rel" "$cl_now" 14400)"
eq "a claim older than its time limit holds nothing" "" "$(claim_winner "$cl_two" "$((cl_now + 20000))" 14400)"
eq "a reply that only mentions a claim is no claim" "" "$(claim_winner "$(printf '904\t%s\tThe Claim: of the agent was released\n' "$cl_now")" "$cl_now" 14400)"
# #2328: a claim names the run that made it (its fourth field); the issue is free of it once that run has
# ended, without waiting out the four-hour TTL, since nobody is really on it.
cl_withrun=$(printf '901\t%s\tClaim: drive-1\t555\n' "$((cl_now - 60))")
eq "every run a comment list names, so the caller asks GitHub once each" "555" "$(claim_run_ids "$cl_withrun")"
eq "no runs named is no runs to ask about" "" "$(claim_run_ids "$cl_two")"
eq "duplicates collapse to one" "555" "$(claim_run_ids "$(printf '%s\n902\t%s\tClaim released: drive-1\t555\n' "$cl_withrun" "$((cl_now - 50))")")"
eq "while its run is still going (not in ENDED), the claim still holds the issue" "drive-1" "$(claim_winner "$cl_withrun" "$cl_now" 14400 "")"
eq "once its run is read as ended, the claim is no longer live" "" "$(claim_winner "$cl_withrun" "$cl_now" 14400 555)"
eq "a claim naming no run is unaffected by any ENDED list" "drive-1" "$(claim_winner "$cl_two" "$cl_now" 14400 555)"
# An agent that released every claim after its last push has ended: its red change needs no wait (#1645).
cl_end=$(printf '901\t%s\tClaim: drive-1\n903\t%s\tClaim released: drive-1\n' "$((cl_now - 600))" "$((cl_now - 60))")
eq "every claim released after the push means the agent ended" "yes" "$(claim_ended "$cl_end" "$((cl_now - 120))")"
eq "a release before the last push is not the end" "no" "$(claim_ended "$cl_end" "$((cl_now - 30))")"
eq "a claim still held means the agent is on it" "no" "$(claim_ended "$cl_rel" "$((cl_now - 120))")"
eq "no claim at all is not an ended agent" "no" "$(claim_ended "" "$((cl_now - 120))")"
# claim.sh against a stand-in for GitHub: two starters, one issue, one agent.
cl_dir=$(mktemp -d); mkdir -p "$cl_dir/bin"
cat > "$cl_dir/bin/gh" <<'GHEOF'
#!/bin/sh
# A stand-in for gh api: comments live in $FAKE/comments (ID, epoch, first line), open pull requests
# in $FAKE/pulls, every pull request's branch and state (any state) in $FAKE/pr-branches (#2259). The
# issue's own state and labels, for the release step that sets State by script (#2441), live in
# $FAKE/issue-info as "STATE<TAB>LABELS,CSV"; a PUT to its labels is recorded whole in $FAKE/put-labels.
[ "$1" = auth ] && exit 0
shift; method=GET; body=; url=; jqexpr=
while [ $# -gt 0 ]; do case "$1" in -X) method=$2; shift ;; -f) body=${2#body=}; shift ;; -F) case "$2" in body=@*) body=$(cat "${2#body=@}") ;; esac; shift ;; --jq) jqexpr=$2; shift ;; repos/*) url=$1 ;; esac; shift; done
case "$method $url" in
  "GET repos/{owner}/{repo}/issues/"[0-9]*"/comments"*) cat "$FAKE/comments" ;;
  "GET repos/{owner}/{repo}/issues/"[0-9]*)
    case "$jqexpr" in
      *labels*) [ -f "$FAKE/issue-info" ] && cat "$FAKE/issue-info" ;;
      *) echo open ;;
    esac ;;
  "GET repos/{owner}/{repo}/pulls?head={owner}:"*) hb=${url#*head=\{owner\}:}; hb=${hb%%&*}; awk -F'\t' -v b="$hb" '$1 == b' "$FAKE/pr-branches" ;;
  "GET repos/{owner}/{repo}/pulls/"[0-9]*) [ -f "$FAKE/pr-fail" ] && exit 1; echo "issue-217-compost" ;;
  "GET repos/{owner}/{repo}/pulls"*)
    case "$jqexpr" in
      *head.sha*) [ -f "$FAKE/pulls3" ] && cat "$FAKE/pulls3" ;;
      *) cat "$FAKE/pulls" ;;
    esac ;;
  "GET repos/{owner}/{repo}/actions/runs/"*) rid=${url##*/}; awk -F'\t' -v r="$rid" '$1 == r { print $2 }' "$FAKE/runs" 2>/dev/null ;;
  "POST repos/{owner}/{repo}/issues/"[0-9]*"/comments") n=$(( $(wc -l < "$FAKE/comments") + 901 )); fl=$(printf '%s' "$body" | head -n 1); rn=$(printf '%s\n' "$body" | sed -n 's/^Run: //p' | head -n 1); printf '%s\t%s\t%s\t%s\n' "$n" "$(date +%s)" "$fl" "$rn" >> "$FAKE/comments"; echo "$n" ;;
  "PATCH repos/{owner}/{repo}/issues/comments/"*) id=${url##*/}; fl=$(printf '%s' "$body" | head -n 1); awk -F'\t' -v OFS='\t' -v id="$id" -v b="$fl" '$1 == id { $3 = b } { print }' "$FAKE/comments" > "$FAKE/c.new"; mv "$FAKE/c.new" "$FAKE/comments" ;;
  "PUT repos/{owner}/{repo}/issues/"[0-9]*"/labels") cat > "$FAKE/put-labels" ;;
esac
GHEOF
chmod +x "$cl_dir/bin/gh"; : > "$cl_dir/comments"; : > "$cl_dir/pulls"; : > "$cl_dir/pr-branches"; : > "$cl_dir/runs"
cl_run() { (cd "$cl_dir" && FAKE="$cl_dir" PATH="$cl_dir/bin:$PATH" sh "$root/scripts/drive/claim.sh" "$@" 2>&1); }
eq "the first starter claims a free issue" "claimed drive-1" "$(cl_run 217 claim drive-1)"
eq "the second starter, one tick later, is turned away" "taken: another starter claimed it (drive-1)" "$(cl_run 217 claim wake-2)"
eq "the agent's own check, with its token, is free to go on" "free" "$(cl_run 217 check drive-1)"
eq "a check by anyone else sees the claim" "taken: another starter claimed it (drive-1)" "$(cl_run 217 check)"
printf '56\t217\n' > "$cl_dir/pulls"
eq "an open pull request that closes the issue turns every starter and the agent away" "taken: an open pull request (#56) already carries it" "$(cl_run 217 check drive-1)"
: > "$cl_dir/pulls"
eq "releasing ends the claim, so a later round may claim again" "claimed drive-9" "$(cl_run 217 release drive-1 >/dev/null; cl_run 217 claim drive-9)"
# #2420: the agent's own branch, made after the starter's claim, is not another starter's work.
mkdir -p "$cl_dir/gitbin"; printf '#!/bin/sh\n[ "$1" = ls-remote ] && echo "abc\trefs/heads/issue-217-compost"\nexit 0\n' > "$cl_dir/gitbin/git"; chmod +x "$cl_dir/gitbin/git"
cl_runb() { (cd "$cl_dir" && FAKE="$cl_dir" PATH="$cl_dir/gitbin:$cl_dir/bin:$PATH" sh "$root/scripts/drive/claim.sh" "$@" 2>&1); }
: > "$cl_dir/comments"; cl_run 217 claim drive-1 >/dev/null
eq "a branch of the agent's own claim is free to go on" "free" "$(cl_runb 217 check drive-1)"
eq "the same branch still turns away a check with another token" "taken: a branch (issue-217-compost) already works it" "$(cl_runb 217 check wake-2)"
eq "and a check with no token" "taken: a branch (issue-217-compost) already works it" "$(cl_runb 217 check)"
printf '56\t217\n' > "$cl_dir/pulls"
eq "an open pull request still stops the claim's own agent" "taken: an open pull request (#56) already carries it" "$(cl_runb 217 check drive-1)"
# #3841: a fix agent claims the issue of the change it was sent to fix: that pull request and its branch are no reason to stop.
: > "$cl_dir/comments"; printf '56\t217\n' > "$cl_dir/pulls"; printf 'issue-217-compost\topen\t217\n' > "$cl_dir/pr-branches"
eq "a plain claim on an issue whose change is open is still refused" "taken: an open pull request (#56) already carries it" "$(cl_runb 217 claim fix-1)"
: > "$cl_dir/pr-fail"
eq "when the change cannot be read, its branch still counts and the claim is refused" "taken: a branch (issue-217-compost) already works it" "$(cl_runb 217 claim fix-1 fix 56)"
mv "$cl_dir/pr-fail" "$cl_dir/pr-fail.off"
eq "a fix agent claims the issue of the change it was sent to" "claimed fix-1" "$(cl_runb 217 claim fix-1 fix 56)"
eq "the fix agent's own check with its token is free" "free" "$(cl_runb 217 check fix-1 fix 56)"
eq "a second fix agent on the same issue is refused" "taken: another starter claimed it (fix-1)" "$(cl_runb 217 claim fix-2 fix 56)"
eq "an agent sent only to merge main in takes the same claim and is refused too" "1" "$(cl_runb 217 claim merge-3 fix 56 >/dev/null; echo $?)"
eq "naming another change does not excuse the open one" "taken: an open pull request (#56) already carries it" "$(cl_runb 217 check fix-1 fix 57)"
eq "the fix form takes no token too" "taken: another starter claimed it (fix-1)" "$(cl_runb 217 check fix 56)"
# A release written in the fix form is the same release: "fix" is never read as the reason it left (the review of #3860).
: > "$cl_dir/pulls"; : > "$cl_dir/pulls3"; printf 'open\tstate:in-progress\n' > "$cl_dir/issue-info"
eq "a release with a fix tail releases and leaves no reason note" "released fix-1|0" "$(cl_runb 217 release fix-1 fix 56)|$(grep -c 'Nothing was built here' "$cl_dir/comments")"
# The evening a second agent reset a branch another agent had unpushed work on (#3841): with the change's branch
# out in another worktree with work not pushed and changed within the claim's time limit, the fix claim is refused; from
# that worktree itself, or once pushed, it is free. One nobody has changed for longer is a note, never a refusal: a branch
# that moved under an old worktree lists every changed file, and refusing it would leave the change red for good.
cl_g=$(mktemp -d)
git init -q --bare "$cl_g/origin.git"; git clone -q "$cl_g/origin.git" "$cl_g/main" 2>/dev/null
git -C "$cl_g/main" -c user.email=maya@example.com -c user.name=Maya commit -q --allow-empty -m "Plant the beds"
git -C "$cl_g/main" push -q origin HEAD:refs/heads/issue-217-compost 2>/dev/null; git -C "$cl_g/main" fetch -q origin 2>/dev/null
git -C "$cl_g/main" worktree add -q "$cl_g/wt" issue-217-compost 2>/dev/null
: > "$cl_dir/comments"; printf '56\t217\n' > "$cl_dir/pulls"
cl_rung() { (cd "$1" && shift && FAKE="$cl_dir" PATH="$cl_dir/bin:$PATH" sh "$root/scripts/drive/claim.sh" "$@" 2>"$cl_g/err"); }
cl_taken() { case "$1" in "taken: a worktree ("*") has its branch (issue-217-compost) out with work not yet pushed, changed in the last 4 hours") echo yes ;; *) echo "$1" ;; esac; }
cl_old() { touch -t 202001010000 "$(git -C "$cl_g/wt" rev-parse --absolute-git-dir)/logs/HEAD" "$cl_g/wt/bed.txt" 2>/dev/null; }
eq "the branch out in a worktree with nothing unpushed is no reason to stop" "free" "$(cl_rung "$cl_g/main" 217 check fix 56)"
printf 'compost\n' > "$cl_g/wt/bed.txt"
eq "uncommitted work just written on the branch in another worktree stops the fix agent" "yes" "$(cl_taken "$(cl_rung "$cl_g/main" 217 check fix 56)")"
git -C "$cl_g/wt" add -A 2>/dev/null; git -C "$cl_g/wt" -c user.email=maya@example.com -c user.name=Maya commit -q -m "Turn the compost"
eq "a commit there minutes old and not yet pushed stops a claim too, so nobody resets the branch under it" "yes" "$(cl_taken "$(cl_rung "$cl_g/main" 217 claim merge-4 fix 56)")"
eq "the agent in that worktree is not stopped by its own work" "free" "$(cl_rung "$cl_g/wt" 217 check fix 56)"
cl_old; cl_hash=$(git -C "$cl_g/wt" rev-parse --short HEAD)
eq "the same commit, left there longer than the claim's time limit, is no reason to stop" "free" "$(cl_rung "$cl_g/main" 217 check fix 56)"
cl_keep="Leave it alone: never stage or commit anything in it, and work from the branch's newest commit in a worktree of your own"
eq "and a note names the old worktree as one to leave alone, and the branch's commit not yet pushed, which the branch keeps" "1" "$(sed 's/^note: an old worktree ([^)]*)/note: an old worktree (WT)/' "$cl_g/err" | grep -cxF "note: an old worktree (WT) has the branch issue-217-compost out, with nothing of its own in it; it is no agent. $cl_keep. The branch has commits not yet pushed: $cl_hash; they are on the branch itself, so its newest commit keeps them")"
printf 'mulch\n' > "$cl_g/wt/mulch.txt"; touch -t 202001010000 "$cl_g/wt/mulch.txt"
eq "uncommitted files nobody has changed lately are named as such, never as work to start from" "free|1" "$(cl_rung "$cl_g/main" 217 check fix 56)|$(grep -c "^note: an old worktree (.*) has the branch issue-217-compost out, with uncommitted files nobody has changed for over 4 hours; it is no agent. Leave it alone" "$cl_g/err")"
mv "$cl_g/wt/mulch.txt" "$cl_g/mulch.txt"
git -C "$cl_g/wt" push -q origin issue-217-compost 2>/dev/null
eq "once the work is pushed, the branch is free to the next agent, with no note" "free|0" "$(cl_rung "$cl_g/main" 217 check fix 56)|$(grep -c . "$cl_g/err")"
# The branch moves on under the old worktree (another agent pushed): its index still holds the old commit, so its status
# lists the difference. That is no one's work: the note says its checkout is behind and to leave it alone (the third read of #3860).
git -C "$cl_g/main" fetch -q origin 2>/dev/null; git -C "$cl_g/main" checkout -q -b side origin/issue-217-compost 2>/dev/null
printf 'rows\n' > "$cl_g/main/rows.txt"; git -C "$cl_g/main" add rows.txt; git -C "$cl_g/main" -c user.email=maya@example.com -c user.name=Maya commit -q -m "Mark the rows"
git -C "$cl_g/main" update-ref refs/heads/issue-217-compost side; git -C "$cl_g/main" push -q origin side:issue-217-compost 2>/dev/null; cl_old
eq "a branch that moved under an old worktree leaves its status listing changes" "yes" "$([ -n "$(git --no-optional-locks -C "$cl_g/wt" status --porcelain)" ] && echo yes || echo no)"
eq "that old worktree is no reason to stop; the note says its checkout is behind, never that it holds changes" "free|1|0" "$(cl_rung "$cl_g/main" 217 check fix 56)|$(grep -c "^note: an old worktree (.*) has the branch issue-217-compost out, its checkout behind the branch's newest commit (what it lists as changed is only that); it is no agent. Leave it alone: never stage or commit" "$cl_g/err")|$(grep -c 'changes not pushed\|start from them' "$cl_g/err")"
# A worktree that lost its .git link inside the main checkout reads as the main checkout; it is skipped, never read as live.
git -C "$cl_g/main" worktree add -q --force "$cl_g/main/wt2" issue-217-compost 2>/dev/null; mv "$cl_g/main/wt2/.git" "$cl_g/wt2-git.moved"
printf 'fresh\n' > "$cl_g/main/fresh.txt"
eq "a worktree folder inside the main checkout with no .git link of its own is not read as that checkout" "free" "$(cl_rung "$cl_g/wt" 217 check fix 56 2>/dev/null)"
# A worktree whose folder is broken or half removed cannot be read, and holds nothing.
mv "$cl_g/wt/.git" "$cl_g/wt/.git.moved"
eq "a worktree that cannot be read is no reason to stop" "free" "$(cl_rung "$cl_g/main" 217 check fix 56)"
# A fix agent turned away by a live worktree pushes nothing; once the ask is older than the claim's limit, with nobody on the change, the look asks again (#3841).
. "$root/scripts/drive/wake-lib.sh"
eq "an ask under the claim's limit still counts as asked" "1000" "$(fix_ask_current 1000 5000 14400)"
eq "an ask past the claim's limit no longer does, so a fix agent is owed again" "" "$(fix_ask_current 1000 20000 14400)"
eq "no ask is no ask" "" "$(fix_ask_current "" 20000)"
eq "the look reads the ask that way" "1" "$(grep -c 'asked=\$(fix_ask_current "\$asked" "\$(date +%s)" "\${CLAIM_TTL:-14400}")' "$root/scripts/drive/fix-owed.sh")"
eq "and so a change red for longer than the limit, with that old ask, is owed a fix agent again" "fix-agent 56" "$(wake_fix_owed 30000 "$(printf '56\tyes\tno\t1000\t%s\t0\n' "$(fix_ask_current 2000 30000 14400)")")"
eq "the claim reads a worktree without taking its index lock" "1" "$(grep -c 'gitb --no-optional-locks -C "\$cw_p" status --porcelain' "$root/scripts/drive/claim-worktrees-lib.sh")"
: > "$cl_dir/pulls"; : > "$cl_dir/comments"; : > "$cl_dir/pr-branches"; : > "$cl_dir/pulls3"
eq "a bad issue number is refused" "2" "$(cl_run abc claim >/dev/null; echo $?)"
# #2328: a claim names the run that made it (when started on a runner, GITHUB_RUN_ID set), and a reader frees
# it once that run has ended, rather than waiting out its four-hour TTL for an agent already gone.
: > "$cl_dir/comments"
cl_runas() { (cd "$cl_dir" && FAKE="$cl_dir" GITHUB_RUN_ID="$cl_rid" PATH="$cl_dir/bin:$PATH" sh "$root/scripts/drive/claim.sh" "$@" 2>&1); }
cl_rid=555
eq "the claim names its run" "claimed drive-5" "$(cl_runas 317 claim drive-5)"
eq "the run id lands in the claim's own field" "1" "$(awk -F'\t' '$3 ~ /^Claim: drive-5/ && $4 == 555' "$cl_dir/comments" | wc -l | tr -d ' ')"
eq "while its run is still going, the claim still holds the issue" "taken: another starter claimed it (drive-5)" "$(cl_run 317 check)"
printf '555\tcompleted\n' >> "$cl_dir/runs"
eq "once its run has completed, the claim is read as released" "free" "$(cl_run 317 check)"
eq "and a second starter may claim it, no four-hour wait" "claimed wake-6" "$(cl_run 317 claim wake-6)"
: > "$cl_dir/runs"; : > "$cl_dir/comments"
cl_rid=
cl_runas 318 claim drive-7 >/dev/null
eq "outside GitHub Actions, no run is named, and the four-hour TTL alone governs" "" "$(awk -F'\t' '$3 ~ /^Claim: drive-7/ { print $4 }' "$cl_dir/comments")"
: > "$cl_dir/comments"
# #2441: a freed claim sets the issue's State by script, in the same step, never left for the agent to
# remember. claim_release_slug itself, pure: closed stays closed; open with a change that closes it stays
# In progress; open with nothing that closes it goes back to Ready.
eq "open with no pull request goes back to Ready" "ready" "$(claim_release_slug open "")"
eq "open with a pull request that closes it keeps its state" "" "$(claim_release_slug open 70)"
eq "a closed issue keeps its state, pull request or not" "" "$(claim_release_slug closed "")$(claim_release_slug closed 70)"
# Through claim.sh itself, against the stand-in: no open pull request closes #400, so the release sets its
# State label to Ready, keeping every other label it carried.
: > "$cl_dir/pulls"; : > "$cl_dir/pulls3"; rm -f "$cl_dir/put-labels"
printf 'open\tbug,state:in-progress\n' > "$cl_dir/issue-info"
cl_run 400 release tok-1 >/dev/null
eq "open with nothing that closes it: the release itself sets the label to Ready" '{"labels":["bug","state:ready"]}' "$(cat "$cl_dir/put-labels" 2>/dev/null)"
# An open pull request that closes #400: the release leaves the State label as it is (still In progress).
rm -f "$cl_dir/put-labels"
printf '70\tsha70\t400\n' > "$cl_dir/pulls3"
cl_run 400 release tok-1 >/dev/null
eq "open with a change that closes it: no label write, it stays In progress" no "$([ -f "$cl_dir/put-labels" ] && echo yes || echo no)"
# A closed issue: the release leaves it as it is too.
rm -f "$cl_dir/put-labels"; : > "$cl_dir/pulls3"
printf 'closed\tbug,state:in-progress\n' > "$cl_dir/issue-info"
cl_run 400 release tok-1 >/dev/null
eq "a closed issue: no label write either" no "$([ -f "$cl_dir/put-labels" ] && echo yes || echo no)"
rm -f "$cl_dir/issue-info" "$cl_dir/put-labels" "$cl_dir/pulls3"
. "$root/scripts/drive/stale-lib.sh"
# The plan reads a Ready issue with an open pull request that closes it as running: it is held, never dispatched again.
cl_facts=$(printf 'issue	214	Frost night reminder	state: ready		
')
eq "a Ready issue an open pull request closes is held, not dispatched" "hold${cl_t}214${cl_t}Frost night reminder${cl_t}Its pull request (#55) is already open and carries it; no agent is started on it" "$(carried_holds "$cl_facts" "$(printf '55	no	214
')")"
eq "the skill claims before every dispatch and the agent checks first" "1 1" "$(grep -c 'claim.sh\" N claim' "$root/skills/project-drive/SKILL.md") $(grep -c 'claim.sh\" N begin TOKEN' "$root/skills/project-drive/SKILL.md")"
# #5016: a release only moves In progress back to Ready, never an issue the builder is being asked about, parked or blocked;
# an agent that ends with an ask nobody answered leaves the issue waiting on the builder in the same step; and the plan does
# not offer an issue whose newest ask has no answer.
eq "a release leaves an issue waiting on the owner as it is" "" "$(claim_release_slug open "" "bug,state:waiting-on-owner")"
eq "a release leaves a parked issue as it is" "" "$(claim_release_slug open "" "state:parked")"
eq "a release leaves a blocked issue as it is, spaced form too" "" "$(claim_release_slug open "" "state: blocked")"
eq "a release still moves In progress back to Ready" "ready" "$(claim_release_slug open "" "bug,state:in-progress")"
eq "and an issue with no State label at all" "ready" "$(claim_release_slug open "" "bug")"
: > "$cl_dir/pulls"; : > "$cl_dir/pulls3"; : > "$cl_dir/comments"; rm -f "$cl_dir/put-labels"
printf 'open\tbug,state:waiting-on-owner\n' > "$cl_dir/issue-info"
cl_run 500 release tok-5 >/dev/null
eq "the ending agent's release does not overwrite the waiting state the coordinator set" no "$([ -f "$cl_dir/put-labels" ] && echo yes || echo no)"
rm -f "$cl_dir/put-labels"; printf 'open\tbug,state:in-progress\n' > "$cl_dir/issue-info"
printf '905\t%s\tShould it be allowed? 1. Yes: it can. Recommended. Because it helps.\n' "$cl_now" > "$cl_dir/comments"
cl_run 500 release tok-5 >/dev/null
eq "an agent that ends with an unanswered ask sets the issue waiting on the owner itself" '{"labels":["bug","state:waiting-on-owner"]}' "$(cat "$cl_dir/put-labels" 2>/dev/null)"
: > "$cl_dir/comments"; rm -f "$cl_dir/issue-info" "$cl_dir/put-labels"
. "$root/scripts/drive/left-lib.sh"
cn_ask='Choose. 1. Yes: it can. Recommended. It helps.'
cn_ans='Builder answer: #12 choice 1'
eq "an ask with no answer after it is open" yes "$(ask_open_in "$(printf 'Left: nothing\n%s\n' "$cn_ask")")"
eq "an ask the builder answered is not open" no "$(ask_open_in "$(printf '%s\n%s\n' "$cn_ask" "$cn_ans")")"
eq "a new ask after an answer is open again" yes "$(ask_open_in "$(printf '%s\n%s\n%s\n' "$cn_ask" "$cn_ans" "$cn_ask")")"
eq "an issue with no ask is not waiting" no "$(ask_open_in "$(printf 'Claim: a\nClaim released: a\n')")"
# #5649: the drive's own "Set back to ready" note settles an old question, whatever its capitals, alone or folded into a status comment.
eq "a lower-case set-back note settles an older ask" no "$(ask_open_in "$(printf '%s\nSet back to ready for the next round.\n' "$cn_ask")")"
eq "a set-back note folded into a status comment settles it too" no "$(ask_open_in "$(printf '%s\nClaim released.\\nSet back to ready for the next round.\n' "$cn_ask")")"
eq "a note folded before the ask does not settle it" yes "$(ask_open_in "$(printf 'Set back to ready.\\n%s\n' "$cn_ask")")"
printf 'open\tbug,state:in-progress\n' > "$cl_dir/issue-info"; rm -f "$cl_dir/put-labels"
printf '905\t%s\t%s\n906\t%s\tSet back to ready for the next round.\n' "$cl_now" "$cn_ask" "$cl_now" > "$cl_dir/comments"
cl_run 500 release tok-5 >/dev/null
eq "an old ask with a set-back note and a release leaves the issue Ready" no "$(grep -c waiting-on-owner "$cl_dir/put-labels" 2>/dev/null | grep -v '^0$' >/dev/null && echo yes || echo no)"
: > "$cl_dir/comments"; rm -f "$cl_dir/issue-info" "$cl_dir/put-labels"
. "$root/tests/plan-ready-case.sh"
cn_hold() { plan_case "$(prc_row 7 'Water the herbs' 'Herbs.' src/herbs.ts)" '' "$(printf '%s' "$1" | awk '{ printf "%s%s", (NR > 1 ? "\n" : ""), $0 }')"; }
eq "the plan holds a ready issue whose newest ask is unanswered, and says so" "hold${cl_t}7${cl_t}Water the herbs${cl_t}Waits on your answer: its last question has no answer yet" "$(cn_hold "$cn_ask")"
eq "the plan offers it again once answered" "7${cl_t}Water the herbs${cl_t}src/herbs.ts" "$(cn_hold "$(printf '%s\n%s\n' "$cn_ask" "$cn_ans")")"
# #4817: a branch named for the issue whose every commit is on main and that has no pull request is a leftover, nobody's work.
cn_g=$(mktemp -d)
git init -q --bare "$cn_g/origin.git"; git clone -q "$cn_g/origin.git" "$cn_g/main" 2>/dev/null
git -C "$cn_g/main" -c user.email=maya@example.com -c user.name=Maya commit -q --allow-empty -m "Plant the beds"
git -C "$cn_g/main" push -q origin HEAD:refs/heads/main 2>/dev/null; git -C "$cn_g/main" fetch -q origin 2>/dev/null
git -C "$cn_g/main" branch --no-track issue-300-leftover origin/main >/dev/null 2>&1
cn_run() { (cd "$cn_g/main" && FAKE="$cl_dir" PATH="$cl_dir/bin:$PATH" sh "$root/scripts/drive/claim.sh" "$@" 2>"$cn_g/err"); }
: > "$cl_dir/comments"; : > "$cl_dir/pulls"; : > "$cl_dir/pr-branches"
eq "a leftover branch with no commit of its own does not refuse a check" "free" "$(cn_run 300 check)"
eq "and the note names it" "1" "$(grep -c '^note: the branch issue-300-leftover has no commit of its own' "$cn_g/err")"
eq "nor a plain claim" "claimed lo-1" "$(cn_run 300 claim lo-1)"
: > "$cl_dir/comments"; printf '56\t301\n' > "$cl_dir/pulls"
eq "nor the fix form of the claim" "claimed lo-2" "$(cn_run 300 claim lo-2 fix 56)"
: > "$cl_dir/comments"; : > "$cl_dir/pulls"
git -C "$cn_g/main" checkout -q issue-300-leftover; printf 'mulch\n' > "$cn_g/main/mulch.txt"; git -C "$cn_g/main" add mulch.txt
git -C "$cn_g/main" -c user.email=maya@example.com -c user.name=Maya commit -q -m "Spread the mulch"; git -C "$cn_g/main" checkout -q main 2>/dev/null || git -C "$cn_g/main" checkout -q -
eq "a branch with a commit main lacks still refuses" "taken: a branch (issue-300-leftover) already works it" "$(cn_run 300 check)"
git -C "$cn_g/main" branch -q -f issue-300-leftover origin/main
printf 'issue-300-leftover\topen\t300\n' > "$cl_dir/pr-branches"
eq "a leftover branch with a pull request still refuses" "taken: a branch (issue-300-leftover) already works it" "$(cn_run 300 check)"
: > "$cl_dir/pr-branches"
block_end
