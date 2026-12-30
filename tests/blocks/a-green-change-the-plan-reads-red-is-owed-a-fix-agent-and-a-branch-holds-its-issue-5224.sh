section 'a green change the plan reads red is owed a fix agent; an issue whose branch exists is held (drive, #5224, #5181)'
# Maya's rooftop-garden app. "Frost alerts" passed every check but a commit status from outside them said failure, and
# the last batch went red with "Watering schedule" while its own checks were green: the plan sent a fix agent for each, the
# quick look read both as green and sent nobody. And "Shade map" had a branch pushed by hand, so the plan proposed it and
# the claim refused it, every look.
gr_dir=$SUITE_TMP_ROOT/green-red; mkdir -p "$gr_dir/bin"
cat > "$gr_dir/bin/gh" <<'GRGHEOF'
#!/bin/sh
# A stand-in for gh api: pulls in $FAKE/pulls, check runs in $FAKE/checks, the combined status's state in $FAKE/state,
# the pull requests of a branch in $FAKE/branch-prs.
[ "$1" = auth ] && exit 0
shift; url=
while [ $# -gt 0 ]; do case "$1" in repos/*) url=$1 ;; esac; shift; done
case "$url" in
  "repos/{owner}/{repo}/pulls?state=open"*) cat "$FAKE/pulls" ;;
  "repos/{owner}/{repo}/pulls?head="*) hb=${url#*head=*:}; hb=${hb%%&*}; grep "^$hb	" "$FAKE/branch-prs" 2>/dev/null ;;
  "repos/{owner}/{repo}/commits/"*"/check-runs"*) cat "$FAKE/checks" ;;
  "repos/{owner}/{repo}/commits/"*"/status") echo read >> "$FAKE/state-reads"; cat "$FAKE/state" 2>/dev/null ;;
  "repos/{owner}/{repo}/commits/"*) echo 1000 ;;
esac
GRGHEOF
chmod +x "$gr_dir/bin/gh"
printf '190\037def456\037\037\03762\n191\037abc123\037\037\03763\n' > "$gr_dir/pulls"
printf 'completed\tsuccess\tchecks\t71\ncompleted\tsuccess\tCI passed\t71\n' > "$gr_dir/checks"
mkdir -p "$gr_dir/.scratch/drive" "$gr_dir/.scratch/queue"
gr_look() { (cd "$gr_dir" && FAKE="$gr_dir" PATH="$gr_dir/bin:$PATH" sh "$root/scripts/drive/fix-owed.sh"); }
git -C "$gr_dir" init -q . 2>/dev/null
git -C "$gr_dir" -c user.name=t -c user.email=t@t commit -q --allow-empty -m base
git -C "$gr_dir" update-ref refs/remotes/origin/main HEAD
gr_main=$(git -C "$gr_dir" rev-parse HEAD)
gr_tab=$(printf '\t')
eq "green change nobody names: no agent, and no status read" "|0" "$(gr_look)|$(cat "$gr_dir/state-reads" 2>/dev/null | wc -l | tr -d ' ')"
printf 'fix-pr 190\tFrost alerts\tthe plan reads it red\n' > "$gr_dir/.scratch/drive/round.txt"
printf 'failure\n' > "$gr_dir/state"
eq "a status outside the checks failed on a change the round names: one agent is owed" "fix-agent 190" "$(gr_look)"
printf 'success\n' > "$gr_dir/state"
eq "the status passed since: nobody is owed" "" "$(gr_look)"
rm -f "$gr_dir/.scratch/drive/round.txt" "$gr_dir/state-reads"
printf '191\tabc123\t%s\tthe test for watering failed\n' "$gr_main" > "$gr_dir/.scratch/queue/red-batches.tsv"
eq "the last batch went red with it on this commit and main: one agent is owed, no read" "fix-agent 191|0" "$(gr_look)|$(cat "$gr_dir/state-reads" 2>/dev/null | wc -l | tr -d ' ')"
printf '191\tabc123\t%s\tthe test for watering failed\n190\tdef456\t%s\tthe test for watering failed\n' "$gr_main" "$gr_main" > "$gr_dir/.scratch/queue/red-batches.tsv"
eq "two failing the same way is main's fault, not theirs: no fix for either" "" "$(gr_look)"
printf '191\told999\t%s\tthe test for watering failed\n' "$gr_main" > "$gr_dir/.scratch/queue/red-batches.tsv"
eq "a new push takes it back out" "" "$(gr_look)"
printf '191\tabc123\telsewhere\tthe test for watering failed\n' > "$gr_dir/.scratch/queue/red-batches.tsv"
eq "so does a new main" "" "$(gr_look)"

# An issue whose branch exists with work on it and no open pull request is held with a plain reason, not proposed.
. "$root/scripts/drive/claim-lib.sh"
command -v gitb >/dev/null 2>&1 || gitb() { git "$@"; }
git -C "$gr_dir" -c user.name=t -c user.email=t@t commit -q --allow-empty -m "trial commit"
git -C "$gr_dir" branch issue-218 HEAD
git -C "$gr_dir" branch issue-219 "$gr_main"
git -C "$gr_dir" branch issue-220 HEAD
gr_facts=$(printf 'issue\t217\tWatering schedule\tstate:ready\t\t\nissue\t218\tShade map\tstate:ready\t\t\nissue\t219\tSeed list\tstate:ready\t\t\nissue\t220\tPlant tags\tstate:ready\t\t\n')
gr_refs=$(git -C "$gr_dir" for-each-ref --format='%(refname:short)' refs/heads)
gr_holds() { (cd "$gr_dir" && FAKE="$gr_dir" PATH="$gr_dir/bin:$PATH" branch_ready_holds "$gr_facts" "$gr_refs" | cut -f1-3); }
: > "$gr_dir/branch-prs"
eq "a branch with work and no pull request holds its issue; one with no work of its own does not" "hold${gr_tab}218${gr_tab}Shade map
hold${gr_tab}220${gr_tab}Plant tags" "$(gr_holds)"
printf 'issue-220\tclosed\t220\n' > "$gr_dir/branch-prs"
eq "a branch whose pull requests all ended is free (Shade map has none, so it stays held)" "hold${gr_tab}218${gr_tab}Shade map" "$(gr_holds)"
printf 'issue-220\topen\t220\n' > "$gr_dir/branch-prs"
eq "an open pull request on it is the pull request own hold" "hold${gr_tab}218${gr_tab}Shade map" "$(gr_holds)"

# A look short of time cannot ask about the pull requests, so a branch with work holds its issue and the line says why (#6814).
gr_late() { (cd "$gr_dir" && FAKE="$gr_dir" PATH="$gr_dir/bin:$PATH" BRANCH_HOLD_UNREAD=yes branch_ready_holds "$gr_facts" "$gr_refs"); }
eq "a look short of time holds an issue whose branch has work, even with a pull request it could not read" "hold${gr_tab}218${gr_tab}Shade map
hold${gr_tab}220${gr_tab}Plant tags" "$(gr_late | cut -f1-3)"
eq "and says it was short of time" "2" "$(gr_late | grep -c 'short of time to check')"

# A branch left unread for three looks running is read at the next, however short of time it is (#6870).
gr_count="$gr_dir/branch-unread.tsv"; rm -f "$gr_count"
gr_late_n() { (cd "$gr_dir" && FAKE="$gr_dir" PATH="$gr_dir/bin:$PATH" BRANCH_UNREAD_FILE="$gr_count" BRANCH_HOLD_UNREAD=yes branch_ready_holds "$gr_facts" "$gr_refs"); }
printf 'issue-220\tclosed\t220\n' > "$gr_dir/branch-prs"
eq "the first short look holds both issues as unread" "2" "$(gr_late_n | grep -c 'short of time')"
gr_late_n >/dev/null; gr_late_n >/dev/null
eq "the look after three reads the branch: an ended pull request frees one, the other says its branch has work" "hold${gr_tab}218${gr_tab}Shade map" "$(gr_late_n | cut -f1-3)"
eq "and the look after that is short of time again" "2" "$(gr_late_n | grep -c 'short of time')"

# The plan hands the holds only the issues a branch is named for, so a board of many Ready issues costs no more (#5541).
. "$root/scripts/drive/idle-lib.sh"
gr_names=$(printf 'refs/heads/issue-218\norigin/issue-219-seed-list\nfix-220\nmain\nissue-2170\nfix-217-notes\n')
eq "only the issues a branch is named for are kept: issue-N, issue-N-more and fix-N, local or from origin" "218 219 220" "$(branched_facts "$gr_facts" "$gr_names" | cut -f2 | tr '\n' ' ' | sed 's/ $//')"
eq "with no such branch, none is" "" "$(branched_facts "$gr_facts" "main")"
eq "the holds are the same over the kept issues as over the whole board" "$(gr_holds)" "$(gr_facts=$(branched_facts "$gr_facts" "$gr_refs"); gr_holds)"
eq "the plan reads the holds of those issues" "1" "$(grep -c 'branch_ready_holds "\$(branched_facts "\$facts" "\$branch_names")" "\$branch_names"' "$root/scripts/drive/plan-reasons-lib.sh")"
