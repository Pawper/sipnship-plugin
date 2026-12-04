section 'shared code and ended branches'
porcelain=$(cat "$fx/worktrees.porcelain")
pairs=$(worktree_branches "$porcelain")
shared='# comment
scripts/build/*
src/lib/*'
eq "shared code mixed with other work" "scripts/build/pack.mjs" "$(shared_mix_reason 'scripts/build/pack.mjs
packs/durer/index.json' "$shared")"
eq "only shared code is fine" "" "$(shared_mix_reason 'scripts/build/pack.mjs
src/lib/a.ts' "$shared")"
eq "no shared code is fine" "" "$(shared_mix_reason 'packs/durer/index.json' "$shared")"
eq "an empty list never fails" "" "$(shared_mix_reason 'scripts/build/pack.mjs
packs/x' '# nothing listed')"
eq "remote branches whose pull request ended" "retries
parser" "$(ended_remote_branches 'main
retries
parser
wip' 'retries
parser
main')"
eq "the audit counts ended branches" "2 branch(es) are still on the remote after their pull request merged or closed. Their worktrees, if any, are leftovers; run sh scripts/worktrees.sh audit locally.
- retries
- parser" "$(audit_comment '' '' '' 'retries
parser')"
eq "path and branch per worktree, main left out" "C:/Users/me/Documents/GitHub/app-retries	retries
C:/Users/me/Documents/GitHub/app-parser	parser
C:/Users/me/Documents/GitHub/app/.claude/worktrees/rename	rename
C:/Users/me/Documents/GitHub/app/.claude/worktrees/loose	" "$pairs"
eq "merged branches are prunable, detached never" "C:/Users/me/Documents/GitHub/app-retries
C:/Users/me/Documents/GitHub/app/.claude/worktrees/rename" "$(prunable_worktrees "$pairs" 'retries
rename
loose')"
eq "one branch only" "C:/Users/me/Documents/GitHub/app/.claude/worktrees/rename" "$(prunable_worktrees "$pairs" 'retries
rename' rename)"
eq "an unmerged branch is not prunable" "" "$(prunable_worktrees "$pairs" 'other')"
lk_porcelain=$(printf 'worktree /repo\nHEAD aaa\nbranch refs/heads/main\n\nworktree /w/beds\nHEAD bbb\nbranch refs/heads/beds\nlocked claude agent agent-1 (pid 7)\n\nworktree /w/shed\nHEAD ccc\nbranch refs/heads/shed\n\nworktree /w/mine\nHEAD ddd\nbranch refs/heads/mine\n')
eq "a locked worktree is named" "/w/beds" "$(locked_worktrees "$lk_porcelain")"
lk_pairs=$(worktree_branches "$lk_porcelain")
eq "locked and own worktrees leave the list; slashes compare alike" "/w/shed	shed" "$(without_paths "$lk_pairs" "$(printf '/w/beds\n\\w\\mine\n')")"
eq "nothing to leave out keeps every line" "3" "$(without_paths "$lk_pairs" '' | wc -l | tr -d ' ')"
if has_own_commit "$(printf 'merge origin/main: Fast-forward\nBranch: renamed refs/heads/a to refs/heads/b\nbranch: Created from HEAD')"; then r=yes; else r=no; fi
eq "a branch only created, renamed and brought up to date has no work of its own" "no" "$r"
if has_own_commit "$(printf 'commit: Water the beds\nbranch: Created from HEAD')"; then r=yes; else r=no; fi
eq "a branch with a commit made on it has" "yes" "$r"
eq "worktrees.sh leaves locked and own worktrees out and reads a branch's own commits" "1 1 1" "$(grep -c 'locked_worktrees "\$porcelain"' "$root/templates/scripts/worktrees.sh") $(grep -c 'has_own_commit' "$root/templates/scripts/worktrees.sh") $(grep -c 'show-toplevel' "$root/templates/scripts/worktrees.sh")"
eq "a branch git will not delete is said, not a stop for the whole prune; git's reason is kept" "1 1" "$(grep -c 'could not remove local branch \$1; run prune later' "$root/templates/scripts/worktrees.sh") $(grep -c 'remove_why=' "$root/templates/scripts/worktrees.sh")"
eq "an installed node_modules is cleared by cmd before git removes the worktree, since git stopped on it" "1" "$(grep -c 'rmdir /s /q' "$root/templates/scripts/worktrees.sh")"
# Ending a change ends its branch everywhere, not only locally: the remote branch is tried whether or
# not a local ref exists, so a queue or CI runner with no local checkout of it still clears it (#2259).
eq "drop_branch deletes the remote branch before it touches the local one, for a merge and a close alike" "1 1" "$(grep -c 'git push origin --delete' "$root/templates/scripts/worktrees.sh") $(awk '/^drop_branch\(\) \{/,/^\}/' "$root/templates/scripts/worktrees.sh" | grep -c 'ls-remote --exit-code --heads origin')"
eq "the queue's copy and the template agree, so a change to one is a change to the other" "same" "$(cmp -s "$root/templates/scripts/worktrees.sh" "$root/../scripts/worktrees.sh" 2>/dev/null && echo same || { [ -f "$root/../scripts/worktrees.sh" ] || echo same; })"
eq "places counted" "2 2" "$(worktree_places "$pairs" | cut -f1 | tr '\n' ' ' | sed 's/ $//')"

