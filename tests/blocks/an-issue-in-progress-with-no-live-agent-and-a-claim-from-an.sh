section 'an issue In progress with no live agent and a claim from an ended run is freed, not reported as nothing to do (#2328)'
. "$root/scripts/drive/claim-lib.sh"
cs_dir=$(mktemp -d); mkdir -p "$cs_dir/bin"
cat > "$cs_dir/bin/gh" <<'CSGHEOF'
#!/bin/sh
[ "$1" = auth ] && exit 0
shift; method=GET; url=; args=
while [ $# -gt 0 ]; do case "$1" in -X) method=$2; shift ;; -f) args="$args
$2"; shift ;; -F) case "$2" in body=@*) args="$args
body=$(cat "${2#body=@}")" ;; esac; shift ;; repos/*) url=$1 ;; esac; shift; done
case "$method $url" in
  "GET repos/{owner}/{repo}/issues?state=open"*) cat "$FAKE/inprog" ;;
  "GET repos/{owner}/{repo}/pulls?state=open"*) cat "$FAKE/closes" ;;
  "GET repos/{owner}/{repo}/issues/"[0-9]*"/comments"*"note=1") n=${url#*issues/}; n=${n%%/*}; cat "$FAKE/note-$n" 2>/dev/null || echo 0 ;;
  "GET repos/{owner}/{repo}/issues/"[0-9]*"/comments"*) n=${url#*issues/}; n=${n%%/*}; cat "$FAKE/comments-$n" 2>/dev/null ;;
  "GET repos/{owner}/{repo}/actions/runs/"*) rid=${url##*/}; awk -F'\t' -v r="$rid" '$1 == r { print $2 }' "$FAKE/runs" 2>/dev/null ;;
  "GET repos/{owner}/{repo}/issues/"[0-9]*"/labels") n=${url#*issues/}; n=${n%%/*}; cat "$FAKE/labels-$n" 2>/dev/null ;;
  "POST repos/{owner}/{repo}/issues/"[0-9]*"/comments") n=${url#*issues/}; n=${n%%/*}; printf '%s\t%s\n' "$n" "$(printf '%s' "$args" | sed -n 's/^body=//p' | head -n 1)" >> "$FAKE/posted"; printf '%s\t%s\n' "$n" "$(printf '%s' "$args" | tr '\n' ' ')" >> "$FAKE/bodies" ;;
  "DELETE repos/{owner}/{repo}/issues/"[0-9]*"/labels/"*) echo "delete $url" >> "$FAKE/posted" ;;
  "POST repos/{owner}/{repo}/issues/"[0-9]*"/labels") n=${url#*issues/}; n=${n%%/*}; printf '%s\tlabel\t%s\n' "$n" "$(printf '%s' "$args" | sed -n 's/^labels\[\]=//p')" >> "$FAKE/posted" ;;
  "GET repos/{owner}/{repo}/issues/comments?"*) echo "$url" >> "$FAKE/asked"; cat "$FAKE/claimed" 2>/dev/null ;;
  "GET repos/{owner}/{repo}/issues/"[0-9]*) n=${url##*/}; cat "$FAKE/issue-$n" 2>/dev/null ;;
esac
CSGHEOF
chmod +x "$cs_dir/bin/gh"
cs_run() { ( cd "$cs_dir" && FAKE="$cs_dir" PATH="$cs_dir/bin:$PATH" sh "$root/scripts/drive/claim-stale.sh" "$@" 2>&1 ); }
cs_now=$(date +%s)
printf '317\n' > "$cs_dir/inprog"; : > "$cs_dir/closes"; : > "$cs_dir/runs"; : > "$cs_dir/posted"
printf '901\t%s\tClaim: drive-5\t555\n' "$((cs_now - 60))" > "$cs_dir/comments-317"
echo "state:in-progress" > "$cs_dir/labels-317"
eq "its run still going: not reported, and nothing is written" "claim-stale: no claim is held by a run that has ended." "$(cs_run)"
eq "nothing posted while the run has not ended" "" "$(cat "$cs_dir/posted")"
printf '555\tcompleted\n' > "$cs_dir/runs"
eq "its run has ended: the dry run says it would be freed" "claim-stale: issue #317 is In progress under a claim (drive-5) whose run has ended, with no open pull request; it would be freed, back to Ready." "$(cs_run)"
eq "a dry run writes nothing" "" "$(cat "$cs_dir/posted")"
eq "--apply frees it: the claim released, the label set to Ready, and one line said why" "claim-stale: freed issue #317 (claim drive-5, its run ended, no open pull request); set back to Ready." "$(cs_run --apply)"
eq "a release comment, the old label removed, Ready set, and the reason left for the next round" "4" "$(wc -l < "$cs_dir/posted" | tr -d ' ')"
eq "the claim is released by name" "1" "$(grep -c '^317	Claim released: drive-5$' "$cs_dir/posted")"
eq "In progress is taken off and Ready put on" "1 1" "$(grep -c 'delete.*state' "$cs_dir/posted") $(grep -c '^317	label	state:ready$' "$cs_dir/posted")"
printf '317\n318\n' > "$cs_dir/inprog"; : > "$cs_dir/posted"
printf '902\t%s\tClaim: wake-1\t556\n' "$((cs_now - 60))" > "$cs_dir/comments-318"
echo "state:in-progress" > "$cs_dir/labels-318"
printf '555\tcompleted\n556\tin_progress\n' > "$cs_dir/runs"
eq "an issue whose claim's run is still going is left alone" "0" "$(cs_run --apply >/dev/null; grep -c '^318' "$cs_dir/posted")"
printf '317\n' > "$cs_dir/inprog"; : > "$cs_dir/posted"
printf '40\t55,317\n' > "$cs_dir/closes"
eq "an issue an open pull request already closes keeps its State, though its ended run's claim is released" "claim-stale: issue #317 holds a claim (drive-5) whose run has ended; it would be released (its open pull request #40 carries it, so its State stays as it is)." "$(cs_run)"
: > "$cs_dir/closes"
printf '903\t%s\tClaim: maya\n' "$((cs_now - 60))" > "$cs_dir/comments-317"
eq "a claim naming no run (a person's or the desktop app's own) is never called stale here" "claim-stale: no claim is held by a run that has ended." "$(cs_run)"
# A claim naming no run, left idle (#2847): released by itself after CLAIM_IDLE_MINUTES, only when nothing else shows anyone on the issue.
eq "claim_idle: a no-run claim older than the idle time is named, a younger one and a run's are not" "maya	$((cs_now - 7200)) |  | " "$(claim_idle "$(printf '903\t%s\tClaim: maya\t' "$((cs_now - 7200))")" "$cs_now" 14400 5400) | $(claim_idle "$(printf '903\t%s\tClaim: maya\t' "$((cs_now - 60))")" "$cs_now" 14400 5400) | $(claim_idle "$(printf '903\t%s\tClaim: drive-1\t55' "$((cs_now - 7200))")" "$cs_now" 14400 5400)"
printf '' > "$cs_dir/inprog"; printf '317\n' > "$cs_dir/claimed"; printf 'open\tstate:ready\n' > "$cs_dir/issue-317"; : > "$cs_dir/posted"; : > "$cs_dir/bodies"
printf '903\t%s\tClaim: maya\n' "$((cs_now - 7200))" > "$cs_dir/comments-317"; echo 0 > "$cs_dir/note-317"
eq "an idle claim naming no run, with no agent, branch, pull request or note, is released and said on the issue" "claim-stale: released the claim on #317 (claim maya, its run ended); it was already in Ready, so the next round can start it." "$(cs_run --apply 2>&1 | head -n 1)"
eq "the release says why, in plain words" "1" "$(grep -c 'This claim named no run, and for more than 90 minutes' "$cs_dir/bodies")"
: > "$cs_dir/posted"; : > "$cs_dir/bodies"; echo "$((cs_now - 3600))" > "$cs_dir/note-317"
eq "a note left on the issue since the claim keeps it" "claim-stale: no claim is held by a run that has ended." "$(cs_run --apply)"
echo 0 > "$cs_dir/note-317"; printf '40\t317\n' > "$cs_dir/closes"
eq "an open pull request carrying the issue keeps it" "claim-stale: no claim is held by a run that has ended." "$(cs_run --apply)"
: > "$cs_dir/closes"
printf '903\t%s\tClaim: maya\n' "$((cs_now - 3600))" > "$cs_dir/comments-317"
eq "a claim younger than the idle time is left alone" "claim-stale: no claim is held by a run that has ended." "$(cs_run --apply)"
rm -f "$cs_dir/claimed" "$cs_dir/issue-317"; printf '317\n' > "$cs_dir/inprog"
eq "the idle time is set by CLAIM_IDLE_MINUTES, ninety by default" "1 1" "$(grep -c 'CLAIM_IDLE_MINUTES:-90' "$root/scripts/drive/claim-stale.sh" | sed 's/^[2-9].*/1/') $(grep -c '^claim_idle()' "$root/scripts/drive/claim-lib.sh")"
# The same job, right after the step that dispatched the agent (drive-wake.yml, "Free any agent this tick
# left running"): its own run has not completed yet, so nothing asks GitHub about it; CLAIM_STALE_OWN_RUN
# names it directly.
printf '317\n' > "$cs_dir/inprog"; : > "$cs_dir/posted"; : > "$cs_dir/runs"
printf '904\t%s\tClaim: drive-9\t777\n' "$cs_now" > "$cs_dir/comments-317"
eq "its own run, named directly, needs no gh api call to confirm; the tick that built nothing says so (#2561)" "$(printf '%s\n%s\n%s' 'claim-stale: freed issue #317 (claim drive-9, its run ended, no open pull request); set back to Ready.' 'claim-stale: This tick claimed #317 and built nothing; the claims are freed and the issues are back to Ready.' '::warning title=A tick that built nothing::This tick claimed #317 and built nothing; the claims are freed and the issues are back to Ready.')" "$(cd "$cs_dir" && FAKE="$cs_dir" CLAIM_STALE_OWN_RUN=777 PATH="$cs_dir/bin:$PATH" sh "$root/scripts/drive/claim-stale.sh" --apply)"
# #2561, from the day's own state kept as a fixture: one tick claimed three issues at 12:46 AM, ended as a success with
# no branch, no change and no agent, and left all three In progress. Its last step frees all three and the summary names them.
printf '401\n402\n403\n' > "$cs_dir/inprog"; : > "$cs_dir/posted"; : > "$cs_dir/runs"; : > "$cs_dir/closes"
for cs_i in 401 402 403; do printf '91%s\t%s\tClaim: drive-%s\t888\n' "${cs_i#4}" "$cs_now" "$cs_i" > "$cs_dir/comments-$cs_i"; echo "state:in-progress" > "$cs_dir/labels-$cs_i"; done
cs_sum="$cs_dir/summary"; : > "$cs_sum"
cs_three=$(cd "$cs_dir" && FAKE="$cs_dir" CLAIM_STALE_OWN_RUN=888 GITHUB_STEP_SUMMARY="$cs_sum" PATH="$cs_dir/bin:$PATH" sh "$root/scripts/drive/claim-stale.sh" --apply)
eq "a tick that claimed three and built nothing frees all three before it ends" "3" "$(printf '%s\n' "$cs_three" | grep -c '^claim-stale: freed issue #40[123] ')"
eq "each is back to Ready and says plainly that nothing was built" "3 3" "$(grep -c '^40[123]	label	state:ready$' "$cs_dir/posted") $(grep -c 'ended before any work was pushed, so nothing was built' "$cs_dir/posted")"
eq "the run's summary names what it claimed and that it built nothing, and the log carries the same line" "1 1" "$(grep -c 'This tick claimed #401 #402 #403 and built nothing' "$cs_sum") $(printf '%s\n' "$cs_three" | grep -c '^claim-stale: This tick claimed #401 #402 #403 and built nothing')"
eq "a run that is not this one still needs the real read" "claim-stale: no claim is held by a run that has ended." "$(cs_dir2=$cs_dir; printf '317\n' > "$cs_dir2/inprog"; : > "$cs_dir2/posted"; printf '905\t%s\tClaim: drive-9\t778\n' "$cs_now" > "$cs_dir2/comments-317"; cd "$cs_dir2" && FAKE="$cs_dir2" CLAIM_STALE_OWN_RUN=777 PATH="$cs_dir2/bin:$PATH" sh "$root/scripts/drive/claim-stale.sh" --apply)"
# #2716, from the day's own state kept as a fixture: a drive run claimed an issue in Ready, bundled it with two others,
# landed that bundle's change (which closed the two) and ended, never releasing the claim on the one it left open. Its
# State was Ready, not In progress, so no look ever read it, and the round waited an hour on an issue "nobody is on".
: > "$cs_dir/inprog"; : > "$cs_dir/posted"; : > "$cs_dir/bodies"; : > "$cs_dir/closes"; : > "$cs_dir/asked"
printf '620\n' > "$cs_dir/claimed"
printf 'open\tstate:ready\n' > "$cs_dir/issue-620"; echo "state:ready" > "$cs_dir/labels-620"
printf '920\t%s\tClaim: drive-620\t45592277483\n' "$((cs_now - 3600))" > "$cs_dir/comments-620"
printf '45592277483\tcompleted\n' > "$cs_dir/runs"
eq "an issue in Ready under a claim whose run has ended is found by a later look, not only one In progress" "claim-stale: released the claim on #620 (claim drive-620, its run ended); it was already in Ready, so the next round can start it." "$(cs_run --apply)"
eq "a look reads every claim made within the claim's four hours, whatever the State" "1" "$(grep -c 'issues/comments?since=' "$cs_dir/asked")"
eq "the claim is released by name and its State is not touched" "1 0" "$(grep -c '^620	Claim released: drive-620$' "$cs_dir/posted") $(grep -c 'label\|delete' "$cs_dir/posted")"
eq "the release says plainly what happened" "1" "$(grep -c 'The run that made this claim has ended, with nothing pushed for this issue' "$cs_dir/bodies")"
: > "$cs_dir/posted"; : > "$cs_dir/bodies"; printf '45592277483\tin_progress\n' > "$cs_dir/runs"
eq "a claim in Ready whose run is still going is left alone" "0" "$(cs_run --apply >/dev/null; wc -l < "$cs_dir/posted" | tr -d ' ')"
# The same run's own last step: it releases every claim it made, whatever happened to each issue.
: > "$cs_dir/posted"; : > "$cs_dir/bodies"; : > "$cs_dir/runs"; cs_sum2="$cs_dir/summary2"; : > "$cs_sum2"
printf '620\n621\n622\n' > "$cs_dir/claimed"
for cs_i in 620 621 622; do printf '9%s\t%s\tClaim: drive-%s\t999\n' "$cs_i" "$((cs_now - 3600))" "$cs_i" > "$cs_dir/comments-$cs_i"; done
printf 'closed\t\n' > "$cs_dir/issue-621"; printf 'closed\t\n' > "$cs_dir/issue-622"
cs_end=$(cd "$cs_dir" && FAKE="$cs_dir" CLAIM_STALE_OWN_RUN=999 GITHUB_STEP_SUMMARY="$cs_sum2" PATH="$cs_dir/bin:$PATH" sh "$root/scripts/drive/claim-stale.sh" --apply)
eq "a run that ends releases every claim it made, on the issues its change closed too" "3" "$(grep -c '^62[012]	Claim released: drive-62[012]$' "$cs_dir/posted")"
eq "each says what was done: the closed ones that nothing is left, the open one that nothing was pushed for it" "2 1" "$(grep -c 'the issue is closed, so nothing is left on it' "$cs_dir/bodies") $(grep -c 'This drive run claimed the issue and ended with nothing pushed for it' "$cs_dir/bodies")"
eq "no State is touched, and a run whose change landed is not called one that built nothing" "0 0" "$(grep -c 'label\|delete' "$cs_dir/posted") $(printf '%s\n' "$cs_end" | grep -c 'built nothing')"
eq "the run's summary names the issue it left open" "1" "$(grep -c 'left #620 open with nothing pushed for it' "$cs_sum2")"
# Any other State (here waiting on the builder) is left as it is; only the claim goes.
: > "$cs_dir/posted"; : > "$cs_dir/bodies"; printf '623\n' > "$cs_dir/claimed"; printf '999\tcompleted\n' > "$cs_dir/runs"
printf 'open\tstate:waiting-on-owner\n' > "$cs_dir/issue-623"; echo "state:waiting-on-owner" > "$cs_dir/labels-623"
printf '9623\t%s\tClaim: drive-623\t999\n' "$((cs_now - 3600))" > "$cs_dir/comments-623"
eq "an issue waiting on the builder keeps its State; the ended run's claim is released" "claim-stale: released the claim on #623 (claim drive-623, its run ended); its State stays as it is." "$(cs_run --apply)"
eq "and nothing but the release is written" "1 0" "$(grep -c '^623	Claim released: drive-623$' "$cs_dir/posted") $(grep -c 'label\|delete' "$cs_dir/posted")"
: > "$cs_dir/claimed"

# #2336, left over from #2328: real work a freed issue's agent already made is rescued to a side branch
# before it is lost, named in the claim's release comment.
. "$root/scripts/drive/agent-side-lib.sh"
eq "the side branch is named for the issue, matching the fixside/pr-N convention" "agentside/issue-317" "$(agentside_branch 317)"
as_wts=$(printf 'worktree /work/sipnship\nHEAD abc\nbranch refs/heads/main\n\nworktree /work/wt/issue-317-watering\nHEAD def\nbranch refs/heads/issue-317-watering\n\nworktree /work/wt/other\nHEAD ghi\ndetached\n')
eq "the worktree whose branch is named for the issue is found, a bundle's shared branch too" "/work/wt/issue-317-watering" "$(agentside_worktree_path 317 "$as_wts")"
eq "issue-31 is not issue-317, and a detached worktree matches nothing" "" "$(agentside_worktree_path 31 "$as_wts")$(agentside_worktree_path 999 "$as_wts")"
eq "commits and files are each singular or plural on their own" "Side branch: agentside/issue-317 | 1 commit rescued, 1 file touched|Side branch: agentside/issue-317 | 3 commits rescued, 1 file touched|Side branch: agentside/issue-317 | 1 commit rescued, 5 files touched" "$(agentside_rescue_note 317 agentside/issue-317 1 1 | sed -n 1p)|$(agentside_rescue_note 317 agentside/issue-317 3 1 | sed -n 1p)|$(agentside_rescue_note 317 agentside/issue-317 1 5 | sed -n 1p)"
eq "the note names the side branch so the next agent starts from it" "1" "$(agentside_rescue_note 317 agentside/issue-317 2 | sed -n 2p | grep -c 'starts from it instead of from scratch')"
# A real worktree, with a commit never pushed to its remote: claim-stale.sh pushes it to the side branch
# before the issue is freed, over real git (no fake), and names it in the release comment.
as_dir=$(mktemp -d)
git init -q --bare "$as_dir/origin.git"
git init -q -b main "$as_dir/main"
(
  cd "$as_dir/main" && git config user.email t@t && git config user.name t && git config core.autocrlf false
  git commit -q --allow-empty -m "the garden app begins" && git remote add origin "$as_dir/origin.git" && git push -q origin main
  git worktree add -q -b issue-317-watering "$as_dir/wt" main
  cd "$as_dir/wt" && git config user.email t@t && git config user.name t && echo water > watering.txt && git add watering.txt && git commit -q -m "water the beds daily"
) >/dev/null 2>&1
as_sha=$(git -C "$as_dir/wt" rev-parse HEAD)
mkdir -p "$as_dir/bin"
cat > "$as_dir/bin/gh" <<'ASGHEOF'
#!/bin/sh
[ "$1" = auth ] && exit 0
shift; method=GET; url=; args=
while [ $# -gt 0 ]; do case "$1" in -X) method=$2; shift ;; -f) args="$args
$2"; shift ;; -F) case "$2" in body=@*) args="$args
body=$(cat "${2#body=@}")" ;; esac; shift ;; repos/*) url=$1 ;; esac; shift; done
case "$method $url" in
  "GET repos/{owner}/{repo}/issues?state=open"*) cat "$FAKE/inprog" ;;
  "GET repos/{owner}/{repo}/pulls?state=open"*) cat "$FAKE/closes" ;;
  "GET repos/{owner}/{repo}/issues/"[0-9]*"/comments"*) n=${url#*issues/}; n=${n%%/*}; cat "$FAKE/comments-$n" 2>/dev/null ;;
  "GET repos/{owner}/{repo}/actions/runs/"*) rid=${url##*/}; awk -F'\t' -v r="$rid" '$1 == r { print $2 }' "$FAKE/runs" 2>/dev/null ;;
  "GET repos/{owner}/{repo}/issues/"[0-9]*"/labels") n=${url#*issues/}; n=${n%%/*}; cat "$FAKE/labels-$n" 2>/dev/null ;;
  # The full, multi-line comment body (never just its first line), so a test can look for a marker on any
  # of its lines, separated from the next posted comment by a line of its own.
  "POST repos/{owner}/{repo}/issues/"[0-9]*"/comments") printf '%s\n---\n' "$(printf '%s' "$args" | sed -n '/^body=/,$p' | sed '1s/^body=//')" >> "$FAKE/posted" ;;
  "DELETE repos/{owner}/{repo}/issues/"[0-9]*"/labels/"*) echo "delete $url" >> "$FAKE/posted" ;;
  "POST repos/{owner}/{repo}/issues/"[0-9]*"/labels") echo "label $(printf '%s' "$args" | sed -n 's/^labels\[\]=//p')" >> "$FAKE/posted" ;;
esac
ASGHEOF
chmod +x "$as_dir/bin/gh"
: > "$as_dir/posted"
printf '317\n' > "$as_dir/inprog"; : > "$as_dir/closes"; printf '555\tcompleted\n' > "$as_dir/runs"
printf '906\t%s\tClaim: drive-5\t555\n' "$((cs_now - 60))" > "$as_dir/comments-317"
echo "state:in-progress" > "$as_dir/labels-317"
as_run() { ( cd "$as_dir/main" && FAKE="$as_dir" PATH="$as_dir/bin:$PATH" sh "$root/scripts/drive/claim-stale.sh" --apply 2>&1 ); }
eq "the tick's own log names the rescued branch, how many commits and how many files" "claim-stale: freed issue #317 (claim drive-5, its run ended); rescued 1 commit(s), 1 file(s), to agentside/issue-317; set back to Ready." "$(as_run)"
eq "the side branch on the remote carries exactly the worktree's own unpushed commit" "$as_sha" "$(git -C "$as_dir/origin.git" rev-parse refs/heads/agentside/issue-317 2>/dev/null)"
eq "main itself never gained that commit" "" "$(git -C "$as_dir/origin.git" branch --contains "$as_sha" main 2>/dev/null)"
eq "the release comment names the side branch, so the next agent starts from it" "1" "$(grep -c 'Side branch: agentside/issue-317' "$as_dir/posted")"
( cd "$as_dir/wt" && git push -q origin issue-317-watering:refs/heads/issue-317-watering ) >/dev/null 2>&1
: > "$as_dir/posted"; printf '317\n' > "$as_dir/inprog"
printf '907\t%s\tClaim: drive-6\t556\n' "$((cs_now - 60))" > "$as_dir/comments-317"
printf '556\tcompleted\n' > "$as_dir/runs"
as_run >/dev/null
eq "a worktree with nothing unpushed is left alone: no side branch, no mention of one" "0" "$(grep -c 'Side branch' "$as_dir/posted")"

# #2465: a worktree whose agent never made a single commit, only edited and created files, still has its
# run end; before this fix the worktree had no commit difference from origin at all, so rescue_agent_side
# found nothing and none of it reached GitHub. The scratch folder and a secret-looking file are both left
# alone: never committed, never lost either (they stay exactly where the agent left them).
ac_dir=$(mktemp -d)
git init -q --bare "$ac_dir/origin.git"
git init -q -b main "$ac_dir/main"
(
  cd "$ac_dir/main" && git config user.email t@t && git config user.name t && git config core.autocrlf false
  printf '.scratch/\n' > .gitignore && git add .gitignore && git commit -q -m "the garden app begins" && git remote add origin "$ac_dir/origin.git" && git push -q origin main
  git worktree add -q -b issue-500-pump "$ac_dir/wt" main
) >/dev/null 2>&1
mkdir -p "$ac_dir/wt/.scratch"
echo "scratch note, never committed" > "$ac_dir/wt/.scratch/notes.txt"
echo "PUMP_TOKEN=do-not-commit" > "$ac_dir/wt/.env"
echo "water the tomatoes at dawn" > "$ac_dir/wt/pump.txt"
mkdir -p "$ac_dir/bin"
cat > "$ac_dir/bin/gh" <<'ACGHEOF'
#!/bin/sh
[ "$1" = auth ] && exit 0
shift; method=GET; url=; args=
while [ $# -gt 0 ]; do case "$1" in -X) method=$2; shift ;; -f) args="$args
$2"; shift ;; -F) case "$2" in body=@*) args="$args
body=$(cat "${2#body=@}")" ;; esac; shift ;; repos/*) url=$1 ;; esac; shift; done
case "$method $url" in
  "GET repos/{owner}/{repo}/issues?state=open"*) cat "$FAKE/inprog" ;;
  "GET repos/{owner}/{repo}/pulls?state=open"*) cat "$FAKE/closes" ;;
  "GET repos/{owner}/{repo}/issues/"[0-9]*"/comments"*) n=${url#*issues/}; n=${n%%/*}; cat "$FAKE/comments-$n" 2>/dev/null ;;
  "GET repos/{owner}/{repo}/actions/runs/"*) rid=${url##*/}; awk -F'\t' -v r="$rid" '$1 == r { print $2 }' "$FAKE/runs" 2>/dev/null ;;
  "GET repos/{owner}/{repo}/issues/"[0-9]*"/labels") n=${url#*issues/}; n=${n%%/*}; cat "$FAKE/labels-$n" 2>/dev/null ;;
  "POST repos/{owner}/{repo}/issues/"[0-9]*"/comments") printf '%s\n---\n' "$(printf '%s' "$args" | sed -n '/^body=/,$p' | sed '1s/^body=//')" >> "$FAKE/posted" ;;
  "DELETE repos/{owner}/{repo}/issues/"[0-9]*"/labels/"*) echo "delete $url" >> "$FAKE/posted" ;;
  "POST repos/{owner}/{repo}/issues/"[0-9]*"/labels") echo "label $(printf '%s' "$args" | sed -n 's/^labels\[\]=//p')" >> "$FAKE/posted" ;;
esac
ACGHEOF
chmod +x "$ac_dir/bin/gh"
: > "$ac_dir/posted"
printf '500\n' > "$ac_dir/inprog"; : > "$ac_dir/closes"; printf '557\tcompleted\n' > "$ac_dir/runs"
printf '908\t%s\tClaim: drive-7\t557\n' "$((cs_now - 60))" > "$ac_dir/comments-500"
echo "state:in-progress" > "$ac_dir/labels-500"
ac_run() { ( cd "$ac_dir/main" && FAKE="$ac_dir" PATH="$ac_dir/bin:$PATH" sh "$root/scripts/drive/claim-stale.sh" --apply 2>&1 ); }
eq "uncommitted work with no commit ever made is still rescued, as one commit, pushed, named in the release comment" "claim-stale: freed issue #500 (claim drive-7, its run ended); rescued 1 commit(s), 1 file(s), to agentside/issue-500; set back to Ready." "$(ac_run)"
eq "the rescued commit is on the side branch, never on main" "" "$(git -C "$ac_dir/origin.git" branch --contains refs/heads/agentside/issue-500 main 2>/dev/null)"
eq "the rescued commit's own message marks it as not the agent's: a reader tells the two apart by its first line alone" "1" "$(git -C "$ac_dir/origin.git" log -1 --format=%B refs/heads/agentside/issue-500 | grep -c '^Work in progress: rescued when the run ended')"
eq "only the one real file is in the rescued commit: the scratch note never reaches it" "pump.txt" "$(git -C "$ac_dir/origin.git" show --name-only --format= refs/heads/agentside/issue-500)"
eq "the secret-looking file is left exactly where the agent left it: never committed, never lost" "PUMP_TOKEN=do-not-commit" "$(cat "$ac_dir/wt/.env" 2>/dev/null)"
eq "the release comment names the side branch, the commit and the file" "1" "$(grep -c 'Side branch: agentside/issue-500 | 1 commit rescued, 1 file touched' "$ac_dir/posted")"
block_end
