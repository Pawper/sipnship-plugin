section 'worktrees'
porcelain=$(cat "$fx/worktrees.porcelain")
. "$root/templates/scripts/worktrees-lib.sh"
pairs=$(worktree_branches "$porcelain")
eq "the worktree of a branch" "C:/Users/me/Documents/GitHub/app-parser" "$(worktree_for_branch "$pairs" parser)"
eq "no worktree for a branch" "" "$(worktree_for_branch "$pairs" nothing)"
eq "detached worktrees named" "C:/Users/me/Documents/GitHub/app/.claude/worktrees/loose" "$(detached_worktrees "$pairs")"
ends=$(printf 'merged\tretries\nclosed\tparser\nmerged\tgone\n')
eq "merged heads from ended pull requests" "retries
gone" "$(pr_ends "$ends" merged)"
eq "closed heads from ended pull requests" "parser" "$(pr_ends "$ends" closed)"
um_pairs=$(printf '/w/beds\tbeds\n/w/old-watering\told-watering\n/w/shed\tshed\n/w/main-copy\tmain\n/w/beds-again\tbeds\n')
eq "a worktree older than the newest ended pull requests is looked up by its branch; open, ended, default and repeated ones are not" "old-watering" "$(unmatched_branches "$um_pairs" "$(printf 'merged\tshed\n')" "$(printf 'beds\n')" main)"
eq "no ended pull requests read at all: every branch but the default is looked up, once" "beds
old-watering
shed" "$(unmatched_branches "$um_pairs" '' '' main)"
lf_dir=$(mktemp -d)
mkdir -p "$lf_dir/beds" "$lf_dir/old-bed" "$lf_dir/linked"
: > "$lf_dir/linked/.git"
eq "a folder beside the worktrees that no worktree owns is a leftover; a registered one and one with a link are not" "$lf_dir/old-bed" "$(leftover_folders "$(printf '%s/beds\tbeds\n' "$lf_dir")")"
eq "worktrees.sh names leftover folders on list and audit" "2" "$(grep -c 'leftover_folders "\$all_pairs"' "$root/templates/scripts/worktrees.sh")"
eq "worktrees.sh looks the unmatched ones up on audit and prune, over REST" "1 0" "$(grep -c 'unmatched_branches "\$pairs"' "$root/templates/scripts/worktrees.sh") $(grep -c '^ *[a-z_]*=\$(gh pr \|  gh pr ' "$root/templates/scripts/worktrees.sh")"
eq "merged local branches with no worktree" "old-fix" "$(mergeable_local_branches 'main
retries
old-fix
wip' 'main
retries
old-fix' "$pairs" main)"
eq "the queue's folder test matches the hook's" "scripts/upload.sh" "$(dirty_non_scratch ' M scripts/upload.sh
?? .scratch/x')"

