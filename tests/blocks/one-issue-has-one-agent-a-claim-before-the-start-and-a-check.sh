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
: > "$cl_dir/pulls"; : > "$cl_dir/comments"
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
eq "the skill claims before every dispatch and the agent checks first" "1 1" "$(grep -c 'claim.sh\" N claim' "$root/skills/project-drive/SKILL.md") $(grep -c 'claim.sh\" N check TOKEN' "$root/skills/project-drive/SKILL.md")"
block_end
