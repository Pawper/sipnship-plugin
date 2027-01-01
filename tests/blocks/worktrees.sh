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
lf_top=$(mktemp -d); lf_dir="$lf_top/worktrees/rooftop"
mkdir -p "$lf_dir/beds" "$lf_dir/old-bed" "$lf_dir/linked" "$lf_dir/empty" "$lf_top/worktrees/seedlings/sprout" "$lf_top/notes" "$lf_top/app"
: > "$lf_dir/linked/.git"; : > "$lf_dir/old-bed/left"; : > "$lf_top/worktrees/seedlings/sprout/.git"; : > "$lf_top/notes/list"
# Every folder but the session's own was a worktree of this project once.
mkdir -p "$lf_dir/session-notes"; : > "$lf_dir/session-notes/plan"
lf_seen=$(printf '%s\n' "$lf_dir/beds" "$lf_dir/old-bed" "$lf_dir/linked" "$lf_dir/empty" "$lf_top/worktrees/seedlings" "$lf_top/notes")
eq "a folder this project had as a worktree and git no longer lists is a leftover; a registered one, a checkout, an empty one and one it never had are not" "$lf_dir/old-bed" "$(leftover_folders "$lf_seen" "$(printf '%s/beds\tbeds\n' "$lf_dir")" "$lf_top/app")"
eq "a recorded folder beside the main checkout, not in a worktrees folder, is not a leftover" "" "$(leftover_folders "$lf_top/notes" '' "$lf_top/app")"
eq "a recorded folder that holds checkouts is not a leftover" "" "$(leftover_folders "$lf_top/worktrees/seedlings" '' "$lf_top/app")"
lf_record="$lf_top/seen"; printf '%s\n' "$lf_dir/gone" "$lf_dir/old-bed" > "$lf_record"
record_worktrees "$lf_record" "$(printf '%s/beds\tbeds\n' "$lf_dir")"
eq "the record takes on the worktrees there are and forgets the folders that are gone" "$lf_dir/beds
$lf_dir/old-bed" "$(cat "$lf_record")"
eq "a branch with an open pull request has not ended" "gone" "$(without_names "$(printf 'retries\ngone\n')" retries)"
eq "an aside place is a sibling of the worktrees folder, numbered when taken" "$lf_dir-ended/old-bed $lf_dir-ended/old-bed-2" "$(aside_place "$lf_dir/old-bed") $(mkdir -p "$lf_dir-ended/old-bed" && aside_place "$lf_dir/old-bed")"
rm -rf "$lf_dir-ended"
: > "$lf_dir/old-bed/node-file"
moved_to=$(move_aside "$lf_dir/old-bed")
eq "a folder git let go of is moved aside whole, and is no leftover afterwards" "$lf_dir-ended/old-bed yes no" "$moved_to $([ -f "$moved_to/node-file" ] && echo yes) $([ -e "$lf_dir/old-bed" ] && echo yes || echo no)"
eq "a move that fails says so" "failed" "$(move_aside "$lf_dir/not-here" >/dev/null && echo moved || echo failed)"
eq "remove_one moves a dropped folder aside, and prune moves earlier leftovers" "1 1" "$(grep -c 'move_aside "\$1"' "$root/templates/scripts/worktrees.sh") $(grep -c 'left_here | while' "$root/templates/scripts/worktrees.sh")"
rm -rf "$lf_top"
eq "worktrees.sh names leftover folders on list, audit and prune" "3" "$(grep -c 'left_here |' "$root/templates/scripts/worktrees.sh")"
eq "worktrees.sh looks the unmatched ones up on audit and prune, over REST" "1 0" "$(grep -c 'unmatched_branches "\$pairs"' "$root/templates/scripts/worktrees.sh") $(grep -c '^ *[a-z_]*=\$(gh pr \|  gh pr ' "$root/templates/scripts/worktrees.sh")"
eq "merged local branches with no worktree" "old-fix" "$(mergeable_local_branches 'main
retries
old-fix
wip' 'main
retries
old-fix' "$pairs" main)"
eq "the queue's folder test matches the hook's" "scripts/upload.sh" "$(dirty_non_scratch ' M scripts/upload.sh
?? .scratch/x')"

