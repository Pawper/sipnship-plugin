section 'a release builds only what is new since the published head (#3911)'
# A full `git subtree split` walks the whole history again on every release.
# The release script reads the published head, finds where the last release
# left off, and writes one commit per new landing on top of it. It lives
# beside the release workflow, outside the plugin, so a copy of the plugin
# alone has nothing here to test.
rs_script="$root/../scripts/release-split.sh"
if [ -f "$rs_script" ]; then
rs_dir=$(mktemp -d)
rs_src=$rs_dir/garden; rs_pub=$rs_dir/published.git
# rs_git ARGS: git in the garden repository, as Maya.
rs_git() { git -C "$rs_src" -c user.name=Maya -c user.email=maya@example.com "$@"; }
# rs_change PATH TEXT MESSAGE: write a file and commit it.
rs_change() { mkdir -p "$(dirname "$rs_src/$1")"; printf '%s\n' "$2" > "$rs_src/$1"; rs_git add -A; rs_git commit -q -m "$3"; }
rs_split() { ( cd "$rs_src" && sh "$rs_script" --remote "$1" --release HEAD --branch publish ${2:-} 2>&1 ); }
(
  set -e
  mkdir -p "$rs_src"
  git init -q -b main "$rs_src"
  rs_change plugin/beds.txt "tomatoes" "Plant the first beds"
  rs_change app/roof.txt "railings" "Put up the railings"
  rs_change plugin/water.txt "every morning" "Water every morning"
  rs_git tag plugin-v0.1.0
  # The published repository, made by the full split, as every release before this one was.
  git init -q --bare -b main "$rs_pub"
  rs_git push -q "$rs_pub" "$(rs_git subtree split -q --prefix=plugin HEAD):refs/heads/main"
) >/dev/null 2>&1
eq "the published repository is the full split of the first release" "$(git -C "$rs_src" rev-parse plugin-v0.1.0:plugin)" "$(git -C "$rs_pub" rev-parse main^{tree} 2>&1)"

# Landed one at a time: a change outside the plugin, then one inside it.
( set -e
  rs_change app/roof.txt "railings and a gate" "Add a gate to the roof"
  rs_change plugin/beds.txt "tomatoes and basil" "Plant basil beside the tomatoes"
) >/dev/null 2>&1
rs_out=$(rs_split "$rs_pub")
eq "it continues from the last release's tag" "yes" "$(printf '%s\n' "$rs_out" | grep -q 'left off at .* (plugin-v0.1.0); continuing' && echo yes)"
eq "one commit per landing that changed the plugin, none for the rest" "Plant basil beside the tomatoes
Water every morning" "$(git -C "$rs_src" log --format=%s -n 2 publish)"
rs_full=$(git -C "$rs_src" subtree split -q --prefix=plugin HEAD 2>/dev/null)
eq "landed one at a time, it writes the very commit the full split writes" "$rs_full" "$(git -C "$rs_src" rev-parse publish)"

# A batch: two changes merged in turn on the batch's own line, then the batch
# merged into main; and one landing whose branch began before the batch.
( set -e
  rs_git checkout -q -b late main
  rs_change plugin/compost.txt "bins by the stairs" "Compost bins by the stairs"
  rs_git checkout -q -b batch main
  rs_git checkout -q -b squash-feature main
  rs_change plugin/shade.txt "cloth over the lettuce" "Shade cloth over the lettuce"
  rs_git checkout -q -b roof-feature main
  rs_change app/roof.txt "railings, a gate and lights" "Lights on the roof"
  rs_git checkout -q batch
  rs_git merge -q --no-ff -m "Merge change 1 into batch: Shade cloth over the lettuce" squash-feature
  rs_change plugin/hashes.txt "refreshed" "Refresh the known hashes"
  rs_git merge -q --no-ff -m "Merge change 2 into batch: Lights on the roof" roof-feature
  rs_git checkout -q main
  rs_git merge -q --no-ff -m "Merge the batch of two changes" batch
  rs_git merge -q --no-ff -m "Merge the late change: Compost bins by the stairs" late
) >/dev/null 2>&1
rs_out=$(rs_split "$rs_pub")
rs_published=$(git -C "$rs_pub" rev-parse main)
eq "the new head's tree is plugin/ at the release" "$(git -C "$rs_src" rev-parse HEAD:plugin)" "$(git -C "$rs_src" rev-parse publish^{tree})"
rs_fast_tree=$(git -C "$rs_src" rev-parse publish^{tree})
eq "the published head is its ancestor, so the push is a fast-forward" "yes" "$(git -C "$rs_src" merge-base --is-ancestor "$rs_published" publish && echo yes)"
eq "every published commit keeps its place" "$rs_published" "$(git -C "$rs_src" rev-list --reverse publish | sed -n 2p)"
eq "a batch gives one commit per change merged on its line; a merge whose branch began earlier counts once, with its own message" "Merge the late change: Compost bins by the stairs
Refresh the known hashes
Merge change 1 into batch: Shade cloth over the lettuce
Plant basil beside the tomatoes
Water every morning
Plant the first beds" "$(git -C "$rs_src" log --format=%s publish)"
eq "each copied commit keeps its author" "Maya <maya@example.com>" "$(git -C "$rs_src" log -1 --format='%an <%ae>' publish)"
eq "it says it checked both before anything is pushed" "yes" "$(printf '%s\n' "$rs_out" | grep -q 'fast-forward of the published head' && echo yes)"

# The published head somewhere no release left it: the full split, said, and still checked.
( set -e
  git init -q -b main "$rs_dir/elsewhere"
  printf 'weeds\n' > "$rs_dir/elsewhere/weeds.txt"
  git -C "$rs_dir/elsewhere" add -A
  git -C "$rs_dir/elsewhere" -c user.name=Maya -c user.email=maya@example.com commit -q -m "A head no release made"
) >/dev/null 2>&1
rs_out=$(rs_split "$rs_dir/elsewhere"); rs_rc=$?
eq "a published head no release left falls back to the full split, saying why" "yes" "$(printf '%s\n' "$rs_out" | grep -q "Falling back to the full split.*not where a release left off" && echo yes)"
eq "and the fast-forward check stops it before any push" "1 yes" "$rs_rc $(printf '%s\n' "$rs_out" | grep -q '^Not published: the new head does not continue the published history' && echo yes)"
rs_out=$(rs_split "$rs_dir/no-such-repository"); rs_rc=$?
eq "a published repository that cannot be read falls back too, and leaves the fast-forward to the push" "0 yes yes" "$rs_rc $(printf '%s\n' "$rs_out" | grep -q 'could not be fetched' && echo yes) $(printf '%s\n' "$rs_out" | grep -q 'the push itself checks the fast-forward' && echo yes)"
eq "the full split's head is plugin/ at the release" "$(git -C "$rs_src" rev-parse HEAD:plugin)" "$(git -C "$rs_src" rev-parse publish^{tree})"
eq "and the same tree the new way gave" "$rs_fast_tree" "$(git -C "$rs_src" rev-parse publish^{tree})"
rs_out=$(rs_split "$rs_pub" "--search 1"); rs_rc=$?
eq "a last release further back than it looks falls back, and a published head the full split made passes both checks" "0 yes yes" "$rs_rc $(printf '%s\n' "$rs_out" | grep -q 'Falling back' && echo yes) $(printf '%s\n' "$rs_out" | grep -q 'fast-forward of the published head' && echo yes)"
# Run again once that release is published: nothing new, the same head.
git -C "$rs_src" push -q "$rs_pub" publish:refs/heads/main >/dev/null 2>&1
rs_out=$(rs_split "$rs_pub"); rs_rc=$?
eq "a release with nothing new since the published head writes no commit and keeps that head" "0 yes $(git -C "$rs_pub" rev-parse main)" "$rs_rc $(printf '%s\n' "$rs_out" | grep -q 'Wrote 0 new commit' && echo yes) $(git -C "$rs_src" rev-parse publish)"
fi
