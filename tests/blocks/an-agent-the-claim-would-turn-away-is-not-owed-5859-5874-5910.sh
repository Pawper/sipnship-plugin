section 'an agent the claim would turn away is not owed, unsent work of an ended one is sent, and a slow search lists what it found (#5859, #5874, #5877, #5910)'
# The case: Maya's rooftop-garden app. A red change's issue was marked as taken, another's folder held commits nobody had
# sent, and the look listed both as owed a fix agent on every round; on a busy computer the search was cut off and listed none.
aw_dir=$SUITE_TMP_ROOT/turned-away; mkdir -p "$aw_dir/bin"
cat > "$aw_dir/bin/gh" <<'AWGHEOF'
#!/bin/sh
# A stand-in for gh api: pulls in $FAKE/pulls, check runs in $FAKE/checks, "Taken by" notes in $FAKE/notes. A file
# $FAKE/slow holds the seconds each read of a change's checks takes.
[ "$1" = auth ] && exit 0
shift; url=
while [ $# -gt 0 ]; do case "$1" in repos/*|search/*) url=$1 ;; esac; shift; done
echo "$url" >> "$FAKE/reads"
case "$url" in
  "repos/{owner}/{repo}/pulls?state=open"*) cat "$FAKE/pulls" ;;
  "repos/{owner}/{repo}/issues/comments?since="*) cat "$FAKE/notes" 2>/dev/null ;;
  "repos/{owner}/{repo}/commits/"*"/check-runs"*) [ ! -f "$FAKE/slow" ] || sleep "$(cat "$FAKE/slow")"; cat "$FAKE/checks" ;;
  "repos/{owner}/{repo}/commits/"*"/status"*) ;;
  "repos/{owner}/{repo}/commits/"*) echo 1000 ;;
esac
AWGHEOF
chmod +x "$aw_dir/bin/gh"
aw_us=$(printf '\037'); aw_tab=$(printf '\t')
aw_git() { git -C "$aw_dir/main" -c user.name=maya -c user.email=maya@example.com "$@"; }
git init -q --bare "$aw_dir/origin.git"
git init -q -b main "$aw_dir/main"
aw_git commit -q --allow-empty -m start
aw_git remote add origin "$aw_dir/origin.git"
aw_git push -q origin main
aw_git branch bed-photos; aw_git push -q origin bed-photos
aw_git worktree add -q "$aw_dir/photos" bed-photos 2>/dev/null
git -C "$aw_dir/photos" -c user.name=maya -c user.email=maya@example.com commit -q --allow-empty -m mend
printf 'completed\tfailure\tchecks\t71\n' > "$aw_dir/checks"
printf '41%saaa%s%s%s300%sseed-list\n42%sbbb%s%s%s301%sbed-photos\n' "$aw_us" "$aw_us" "$aw_us" "$aw_us" "$aw_us" "$aw_us" "$aw_us" "$aw_us" "$aw_us" "$aw_us" > "$aw_dir/pulls"
printf "300\t%s\tTaken by the coordinator's session.\n" "$(date +%s)" > "$aw_dir/notes"
aw_look() { (cd "$aw_dir/main" && : > "$aw_dir/reads" && CLAIM_HOLD_OFF=1 FAKE="$aw_dir" PATH="$aw_dir/bin:$PATH" sh "$root/scripts/drive/fix-owed.sh"); }
aw_out=$(aw_look)
eq "neither a change whose issue is taken nor one whose folder has unsent work is listed as owed" "0" "$(printf '%s\n' "$aw_out" | grep -c '^fix-agent ')"
eq "and the look says who has each" "1 1" "$(printf '%s\n' "$aw_out" | grep -c '^fix-waits 41: its issue is marked as taken') $(printf '%s\n' "$aw_out" | grep -c '^fix-waits 42: the folder photos on this computer has work')"
eq "the side branches are listed once, not once a red change" "1" "$(grep -c 'matching-refs/heads/fixside/' "$aw_dir/reads")"
: > "$aw_dir/notes"
mkdir -p "$aw_dir/main/.git/sipnship-claims"
echo 1 > "$aw_dir/main/.git/sipnship-claims/released-301"
eq "a release older than the unsent commit ends nothing, so it is not sent" "1" "$(aw_look | grep -c '^fix-waits 42: ')"
echo $(( $(date +%s) + 60 )) > "$aw_dir/main/.git/sipnship-claims/released-301"
aw_out=$(aw_look)
eq "once its agent has released, the unsent commit goes to the change's branch" "1 yes" "$(printf '%s\n' "$aw_out" | grep -c "^fix-sent 42: .*the change's branch") $([ "$(git -C "$aw_dir/origin.git" rev-parse bed-photos)" = "$(git -C "$aw_dir/photos" rev-parse HEAD)" ] && echo yes || echo no)"
eq "with the work sent and the note gone, both are owed again" "fix-agent 41
fix-agent 42" "$(aw_look | grep '^fix-agent ')"

# Where the change's branch moved on, the commit goes to the side branch and holds nothing after that.
git -C "$aw_dir/photos" -c user.name=maya -c user.email=maya@example.com commit -q --allow-empty -m second
aw_git commit -q --allow-empty -m elsewhere
aw_git push -q -f "$aw_dir/origin.git" HEAD:refs/heads/bed-photos 2>/dev/null
echo $(( $(date +%s) + 60 )) > "$aw_dir/main/.git/sipnship-claims/released-301"
eq "a refused push goes to the change's side branch" "1 yes" "$(aw_look | grep -c '^fix-sent 42: .*its side branch') $(git -C "$aw_dir/origin.git" rev-parse -q --verify refs/heads/fixside/pr-42 >/dev/null && echo yes || echo no)"
. "$root/scripts/drive/claim-worktrees-lib.sh"
command -v gitb >/dev/null 2>&1 || gitb() { git "$@"; }
eq "and what is on a side branch is sent, so the folder refuses no claim" "" "$(cd "$aw_dir/main" && claim_worktrees bed-photos 240)"

# A folder an agent left before the computer last started has no agent at work in it (#6241); one touched since still has.
echo 'unsent' > "$aw_dir/photos/note.txt"
eq "a folder just touched, with the computer started long ago, has an agent at work" "live" "$(cd "$aw_dir/main" && CLAIM_BOOT_AT=$(( $(date +%s) - 86400 )) claim_worktrees bed-photos 240 | cut -f1)"
eq "the same folder, with the computer started after it was touched, is left by an agent that is gone, and its work is named" "old|left" "$(cd "$aw_dir/main" && CLAIM_BOOT_AT=$(( $(date +%s) + 120 )) claim_worktrees bed-photos 240 | cut -f1,3 | tr '\t' '|')"
git -C "$aw_dir/photos" -c user.name=maya -c user.email=maya@example.com checkout -q -- . 2>/dev/null; mv "$aw_dir/photos/note.txt" "$aw_dir/note.aside"

# A search that is slow lists what it found, says it stopped, and the next one starts where it stopped.
echo 2 > "$aw_dir/slow"
aw_out=$(FIX_OWED_SECONDS=1 aw_look)
eq "a slow search still lists the red change it reached, and says it stopped there" "fix-agent 41|1" "$(printf '%s\n' "$aw_out" | grep '^fix-agent ')|$(printf '%s\n' "$aw_out" | grep -c '^cut: ')"
eq "the next look starts with the one left over" "fix-agent 42" "$(FIX_OWED_SECONDS=1 aw_look | grep '^fix-agent ')"
rm -f "$aw_dir/slow"
eq "the wake check gives the search room past its usual time and past what earlier steps used" "1" "$(grep -c 'WAKE_PRE_SECONDS=100000 look_step "looking for red changes" 90 ' "$root/scripts/drive/wake-check.sh")"

# A change that closes nothing and says "Part of #302: what is left" of a taken issue is not owed either (#6885).
printf '43%sccc%s%s%s%sharvest-log%s302\n' "$aw_us" "$aw_us" "$aw_us" "$aw_us" "$aw_us" "$aw_us" > "$aw_dir/pulls"
printf "302\t%s\tTaken by the coordinator's session.\n" "$(date +%s)" > "$aw_dir/notes"
aw_out=$(aw_look)
eq "a red change that is part of a taken issue is waiting, with who has it, and not owed" "0 1" "$(printf '%s\n' "$aw_out" | grep -c '^fix-agent ') $(printf '%s\n' "$aw_out" | grep -c "^fix-waits 43: its issue is marked as taken (Taken by the coordinator's session.)")"
: > "$aw_dir/notes"
eq "and is owed once the note is gone" "fix-agent 43" "$(aw_look | grep '^fix-agent ')"
eq "the look reads the Part of lines from each open change" "1" "$(grep -c 'part of #(\[0-9\]+):' "$root/scripts/drive/fix-owed.sh")"

# A fix agent turned away at its claim does not count as asked.
eq "claim.sh keeps the time it turned one away and a release, for the look" "1 1" "$(grep -c 'claim_mark turned-away "\$fixpr"' "$root/scripts/drive/claim-worktrees-lib.sh") $(grep -c 'claim_mark released "\$issue"' "$root/scripts/drive/claim.sh")"
. "$root/scripts/drive/comments-page-lib.sh"
eq "a comment count already read costs no read of its own" "per_page=100&page=1" "$(COMMENT_COUNTS="41${aw_tab}3"; gh() { echo 999; }; comments_page 41)"
block_end
