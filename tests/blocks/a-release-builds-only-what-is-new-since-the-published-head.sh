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
eq "a published head no release left is not matched, and the release says so without the slow split" "yes yes" "$(printf '%s\n' "$rs_out" | grep -q "Could not find where the last release left off.*not where a release left off" && echo yes) $(printf '%s\n' "$rs_out" | grep -q 'one commit on top of the published head' && echo yes)"
eq "it still publishes: one commit on that head whose files are the plugin's" "0 $(git -C "$rs_src" rev-parse HEAD:plugin) $(git -C "$rs_dir/elsewhere" rev-parse HEAD)" "$rs_rc $(git -C "$rs_src" rev-parse publish^{tree}) $(git -C "$rs_src" rev-parse publish~1)"
rs_out=$(rs_split "$rs_dir/no-such-repository"); rs_rc=$?
eq "a published repository that cannot be read falls back too, and leaves the fast-forward to the push" "0 yes yes" "$rs_rc $(printf '%s\n' "$rs_out" | grep -q 'could not be fetched' && echo yes) $(printf '%s\n' "$rs_out" | grep -q 'the push itself checks the fast-forward' && echo yes)"
eq "the full split's head is plugin/ at the release" "$(git -C "$rs_src" rev-parse HEAD:plugin)" "$(git -C "$rs_src" rev-parse publish^{tree})"
eq "and the same tree the new way gave" "$rs_fast_tree" "$(git -C "$rs_src" rev-parse publish^{tree})"
rs_out=$(rs_split "$rs_pub" "--search 1"); rs_rc=$?
eq "a last release further back than an explicit limit gives one commit on the published head, and passes both checks" "0 yes yes" "$rs_rc $(printf '%s\n' "$rs_out" | grep -q 'one commit on top' && echo yes) $(printf '%s\n' "$rs_out" | grep -q 'fast-forward of the published head' && echo yes)"
# Run again once that release is published: nothing new, the same head.
git -C "$rs_src" push -q "$rs_pub" publish:refs/heads/main >/dev/null 2>&1
rs_out=$(rs_split "$rs_pub"); rs_rc=$?
eq "a release with nothing new since the published head writes no commit and keeps that head" "0 yes $(git -C "$rs_pub" rev-parse main)" "$rs_rc $(printf '%s\n' "$rs_out" | grep -q 'Wrote 0 new commit' && echo yes) $(git -C "$rs_src" rev-parse publish)"

# A last release 400 changes back is found: there is no two-week limit.
( set -e
  rs_src=$rs_dir/long; rs_pub=$rs_dir/long.git
  git init -q -b main "$rs_src"
  rs_change plugin/beds.txt "tomatoes" "Plant the first beds"
  git init -q --bare -b main "$rs_pub"
  rs_git push -q "$rs_pub" "$(rs_git subtree split -q --prefix=plugin HEAD):refs/heads/main"
  # 400 more changes to the plugin, written in one stream so the test stays quick.
  i=1
  {
    while [ $i -le 400 ]; do
      printf 'commit refs/heads/main\ncommitter Maya <maya@example.com> %d +0000\ndata 4\nBed\n' $((1700000000 + i))
      [ $i -eq 1 ] && printf 'from refs/heads/main^0\n'
      printf 'M 100644 inline plugin/beds.txt\ndata %d\n%s\n' $((${#i} + 1)) "$i"
      i=$((i + 1))
    done
  } | git -C "$rs_src" fast-import --quiet
  rs_git reset -q --hard main
) >/dev/null 2>&1
rs_out=$( ( cd "$rs_dir/long" && sh "$rs_script" --remote "$rs_dir/long.git" --release HEAD --branch publish 2>&1 ) )
eq "a last release 400 changes back is still found, and 400 commits are written on it" "yes yes" "$(printf '%s\n' "$rs_out" | grep -q 'continuing from there' && echo yes) $(printf '%s\n' "$rs_out" | grep -q 'Wrote 400 new commit' && echo yes)"

# Two releases that started together, and an older one that must never go over a newer one (#3951). Each release
# carries its version in plugin/.claude-plugin/plugin.json, as the real ones do.
rs_push="$root/../scripts/release-push.sh"
if [ -f "$rs_push" ]; then
rs_ver() { printf '{\n  "version": "%s"\n}\n' "$1"; }
# rs_pushit REPO RELEASE BRANCH: the real push script, as the workflow runs it; its words, then rc=N.
rs_pushit() { ( cd "$rs_dir/$1" && sh "$rs_push" --push-url "$rs_dir/$1.git" --fetch-url "$rs_dir/$1.git" --release "$2" --branch "$3" 2>&1 ); echo "rc=$?"; }
rs_build() { ( cd "$rs_dir/$1" && sh "$rs_script" --remote "$rs_dir/$1.git" --release "$2" --branch "$3" 2>&1 ); }
# First: two releases started together. Release A (0.2.0) and release B (0.3.0, which carries A's files by a merge)
# both fetched the same published head, so the one to push second is refused because the head moved.
( set -e
  rs_src=$rs_dir/pair; rs_pub=$rs_dir/pair.git
  git init -q -b main "$rs_src"
  rs_change plugin/beds.txt "tomatoes" "Plant the first beds"
  rs_change plugin/.claude-plugin/plugin.json "$(rs_ver 0.1.0)" "Release 0.1.0"
  git init -q --bare -b main "$rs_pub"
  rs_git push -q "$rs_pub" "$(rs_git subtree split -q --prefix=plugin HEAD):refs/heads/main"
  rs_git checkout -q -b side-a
  rs_change plugin/water.txt "every morning" "Water every morning"
  rs_change plugin/.claude-plugin/plugin.json "$(rs_ver 0.2.0)" "Release 0.2.0"
  rs_git tag release-a
  rs_git checkout -q -b side-b main
  rs_change plugin/shade.txt "cloth" "Shade cloth"
  rs_change plugin/.claude-plugin/plugin.json "$(rs_ver 0.3.0)" "Release 0.3.0"
  rs_git merge -q --no-ff -X ours -m "Bring the watering into the release" side-a
  rs_git tag release-b
  rs_build pair release-a publish-a
  rs_build pair release-b publish-b
) >/dev/null 2>&1
rs_a=$(rs_pushit pair release-a publish-a)
rs_b=$(rs_pushit pair release-b publish-b)
eq "the first of two releases started together publishes" "yes" "$(printf '%s\n' "$rs_a" | grep -q '^rc=0' && echo yes)"
eq "the second is refused because the head moved, builds on the new head once and publishes" "yes yes" "$(printf '%s\n' "$rs_b" | grep -q 'published head moved while this release was built; building again' && echo yes) $(printf '%s\n' "$rs_b" | grep -q '^rc=0' && echo yes)"
eq "the published repository ends with the second release's files" "$(git -C "$rs_dir/pair" rev-parse release-b:plugin)" "$(git -C "$rs_dir/pair.git" rev-parse main^{tree})"
eq "and its history keeps the first release under it" "yes" "$(git -C "$rs_dir/pair.git" log --format=%s main | grep -q 'Water every morning' && echo yes)"
rs_head=$(git -C "$rs_dir/pair.git" rev-parse main)
# The older release, now: the published plugin is at 0.3.0, so it publishes nothing, however it is asked.
rs_old=$( ( cd "$rs_dir/pair" && sh "$rs_script" --remote "$rs_dir/pair.git" --release release-a --branch publish-a2 2>&1 ); echo "rc=$?" )
eq "an older release over a newer one is refused, and the published head does not move" "rc=1 $rs_head" "$(printf '%s\n' "$rs_old" | grep '^rc=') $(git -C "$rs_dir/pair.git" rev-parse main)"
eq "and it says in one plain line that the published plugin is already newer" "yes" "$(printf '%s\n' "$rs_old" | grep -q '^Not published: the published plugin is already at version 0.3.0, which is the same as or newer than this release (0.2.0), so nothing was published\.$' && echo yes)"
eq "and leaves no branch to push" "no" "$(git -C "$rs_dir/pair" rev-parse -q --verify publish-a2 >/dev/null && echo yes || echo no)"
# The same version with the same files is a release that published and did not finish: run again, it adds no commit and
# makes the tag it lacks.
rs_same=$( cd "$rs_dir/pair" && sh "$rs_script" --remote "$rs_dir/pair.git" --release release-b --branch publish-b2 2>&1 && sh "$rs_push" --push-url "$rs_dir/pair.git" --fetch-url "$rs_dir/pair.git" --release release-b --branch publish-b2 --tag v0.3.0 2>&1; echo "rc=$?" )
eq "a second run of a published release goes on to its tag and adds no commit" "yes rc=0 $rs_head $rs_head" "$(printf '%s\n' "$rs_same" | grep -q '^Version 0.3.0 is already published with these files' && echo yes) $(printf '%s\n' "$rs_same" | grep '^rc=') $(git -C "$rs_dir/pair.git" rev-parse main) $(git -C "$rs_dir/pair.git" rev-parse v0.3.0 2>&1)"
# The same version with other files is still refused.
( set -e; rs_src=$rs_dir/pair; rs_git checkout -q side-b; rs_change plugin/shade.txt "more cloth" "More shade cloth"; rs_git tag release-d ) >/dev/null 2>&1
rs_other=$( ( cd "$rs_dir/pair" && sh "$rs_script" --remote "$rs_dir/pair.git" --release release-d --branch publish-d 2>&1 ); echo "rc=$?" )
eq "the same version with other files is refused" "yes rc=1" "$(printf '%s\n' "$rs_other" | grep -q 'already at version 0.3.0, which is the same as or newer than this release (0.3.0)' && echo yes) $(printf '%s\n' "$rs_other" | grep '^rc=')"
# A version with a suffix cannot be put in order, so it is refused, never let over the final one (#3983).
( set -e; rs_src=$rs_dir/pair; rs_git checkout -q side-b; rs_change plugin/.claude-plugin/plugin.json "$(rs_ver 0.4.0-beta)" "Release 0.4.0-beta"; rs_git tag release-c ) >/dev/null 2>&1
rs_suffix=$( ( cd "$rs_dir/pair" && sh "$rs_script" --remote "$rs_dir/pair.git" --release release-c --branch publish-c 2>&1 ); echo "rc=$?" )
eq "a version with a suffix is refused in plain words and publishes nothing" "yes rc=1 $rs_head" "$(printf '%s\n' "$rs_suffix" | grep -q 'is not three plain numbers' && echo yes) $(printf '%s\n' "$rs_suffix" | grep '^rc=') $(git -C "$rs_dir/pair.git" rev-parse main)"
# An older release already built, pushed after the newer one published: the push is refused, the second look
# finds the newer one, and nothing is published or tagged.
( set -e
  rs_src=$rs_dir/late; rs_pub=$rs_dir/late.git
  git init -q -b main "$rs_src"
  rs_change plugin/beds.txt "tomatoes" "Plant the first beds"
  rs_change plugin/.claude-plugin/plugin.json "$(rs_ver 0.1.0)" "Release 0.1.0"
  git init -q --bare -b main "$rs_pub"
  rs_git push -q "$rs_pub" "$(rs_git subtree split -q --prefix=plugin HEAD):refs/heads/main"
  rs_change plugin/water.txt "every morning" "Water every morning"
  rs_change plugin/.claude-plugin/plugin.json "$(rs_ver 0.2.0)" "Release 0.2.0"
  rs_git tag release-a
  rs_change plugin/shade.txt "cloth" "Shade cloth"
  rs_change plugin/.claude-plugin/plugin.json "$(rs_ver 0.3.0)" "Release 0.3.0"
  rs_git tag release-b
  rs_build late release-a publish-a
  rs_build late release-b publish-b
) >/dev/null 2>&1
rs_b=$(rs_pushit late release-b publish-b)
rs_head=$(git -C "$rs_dir/late.git" rev-parse main)
rs_a=$( cd "$rs_dir/late" && sh "$rs_push" --push-url "$rs_dir/late.git" --fetch-url "$rs_dir/late.git" --release release-a --branch publish-a --tag v0.2.0 2>&1; echo "rc=$?" )
eq "the newer release published first" "yes" "$(printf '%s\n' "$rs_b" | grep -q '^rc=0' && echo yes)"
eq "the older one, pushed after it, is refused and publishes nothing" "yes yes $rs_head" "$(printf '%s\n' "$rs_a" | grep -q '^rc=1' && echo yes) $(printf '%s\n' "$rs_a" | grep -q 'Not published: the published plugin is already at version 0.3.0' && echo yes) $(git -C "$rs_dir/late.git" rev-parse main)"
eq "and no tag is made for it" "" "$(git -C "$rs_dir/late.git" tag --list 'v0.2.0')"
# A push refused for another reason stops at once, in words that name the true cause, without building again.
rs_c=$( ( cd "$rs_dir/late" && sh "$rs_push" --push-url "$rs_dir/no-such.git" --release release-b --branch publish-b 2>&1 ); echo "rc=$?" )
eq "a push refused for another reason stops, in plain words, without building again" "yes no" "$(printf '%s\n' "$rs_c" | grep -q '^rc=1' && echo yes) $(printf '%s\n' "$rs_c" | grep -q 'building again' && echo yes || echo no)"
mkdir -p "$rs_dir/guarded.git"
( set -e
  git init -q --bare -b main "$rs_dir/guarded.git"
  printf '#!/bin/sh\necho "this branch is protected" >&2\nexit 1\n' > "$rs_dir/guarded.git/hooks/pre-receive"
  chmod +x "$rs_dir/guarded.git/hooks/pre-receive"
) >/dev/null 2>&1
rs_g=$( ( cd "$rs_dir/late" && sh "$rs_push" --push-url "$rs_dir/guarded.git" --fetch-url "$rs_dir/late.git" --release release-b --branch publish-b 2>&1 ); echo "rc=$?" )
eq "a refusal by the repository's own rules is not taken for a moved head: it does not build again and says so" "yes no yes" "$(printf '%s\n' "$rs_g" | grep -q '^rc=1' && echo yes) $(printf '%s\n' "$rs_g" | grep -q 'building again' && echo yes || echo no) $(printf '%s\n' "$rs_g" | grep -q 'not because the published head moved' && echo yes)"
# The retry happens once, and no key is ever printed: a git that always says the head moved, with a key in its words.
( set -e
  rs_src=$rs_dir/moving; rs_pub=$rs_dir/moving.git
  git init -q -b main "$rs_src"
  rs_change plugin/beds.txt "tomatoes" "Plant the first beds"
  rs_change plugin/.claude-plugin/plugin.json "$(rs_ver 0.1.0)" "Release 0.1.0"
  git init -q --bare -b main "$rs_pub"
  rs_git push -q "$rs_pub" "$(rs_git subtree split -q --prefix=plugin HEAD):refs/heads/main"
  rs_change plugin/water.txt "every morning" "Water every morning"
  rs_change plugin/.claude-plugin/plugin.json "$(rs_ver 0.2.0)" "Release 0.2.0"
  rs_git tag release-a
  rs_build moving release-a publish-a
) >/dev/null 2>&1
rs_shim=$rs_dir/shim; mkdir -p "$rs_shim"
rs_realgit=$(command -v git)
printf '#!/bin/sh\nif [ "$1" = push ]; then\n  echo "To https://x-access-token:SECRETKEY123@github.com/maya/roof.git" >&2\n  echo " ! [rejected]        publish -> main (fetch first)" >&2\n  exit 1\nfi\nexec "%s" "$@"\n' "$rs_realgit" > "$rs_shim/git"
chmod +x "$rs_shim/git"
rs_t=$( ( cd "$rs_dir/moving" && PATH="$rs_shim:$PATH" sh "$rs_push" --push-url "https://x-access-token:SECRETKEY123@github.com/maya/roof.git" --fetch-url "$rs_dir/moving.git" --release release-a --branch publish-a 2>&1 ); echo "rc=$?" )
eq "a head that keeps moving is tried again once, then it stops and says so" "yes 1 yes" "$(printf '%s\n' "$rs_t" | grep -q '^rc=1' && echo yes) $(printf '%s\n' "$rs_t" | grep -c 'building again') $(printf '%s\n' "$rs_t" | grep -q 'moved again' && echo yes)"
eq "no key is ever printed" "0" "$(printf '%s\n' "$rs_t" | grep -c 'SECRETKEY123')"
fi
fi
