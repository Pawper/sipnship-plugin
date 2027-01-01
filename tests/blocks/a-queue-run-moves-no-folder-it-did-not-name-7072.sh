section 'a queue run moves no folder it did not name (7072)'
# Maya's rooftop-garden app. The real queue and the real tidy run in a sandbox of their own, laid out as a machine
# with many projects is: one folder holding the main checkout, the queue's batch folder beside it, a shared worktrees
# folder and other people's folders. The batch folder being a worktree there once made the shared folder a
# "leftover", moved aside by the tidy after a landing without a line said.
. "$root/tests/prove-once-sandbox.sh"
q7072=$(mktemp -d /tmp/q7072.XXXXXX)/projects
pos_setup "$q7072" >/dev/null 2>&1
mkdir -p "$q7072/seed/scripts"; cp "$root/templates/scripts/worktrees.sh" "$root/templates/scripts/worktrees-lib.sh" "$q7072/seed/scripts/"
( cd "$q7072/seed" && git add -A && git -c user.name=Maya -c user.email=maya@example.com commit -q -m "Worktree scripts" && git push -q "$q7072/origin.git" HEAD:refs/heads/main )
git -C "$q7072/work" pull -q
pos_pr "$q7072" 40 src/beds.ts 'export const beds = 4;' 'Water the rooftop beds on a timer' >/dev/null
pos_pr "$q7072" 42 docs/beds.md 'The beds, watered.' 'Say how the beds are watered' >/dev/null
# The stand-in gh also says a merged change's branch ended, as the tidy asks for it by name.
mv "$q7072/bin/gh" "$q7072/bin/gh-queue"
cat > "$q7072/bin/gh" <<'STUB'
#!/bin/sh
case "$*" in
  *"pulls?state=all&head="*)
    b=$(printf '%s' "$*" | sed -n 's/.*head={owner}:\([^&]*\)&.*/\1/p')
    [ ! -f "$POS_DIR/gh/merged-${b#maya/pr-}" ] || printf 'merged\t%s\n' "$b"
    exit 0 ;;
esac
exec "$(dirname "$0")/gh-queue" "$@"
STUB
chmod +x "$q7072/bin/gh"
q7_wt="$q7072/worktrees/rooftop"
git -C "$q7072/work" fetch -q origin maya/pr-40:maya/pr-40 maya/pr-42:maya/pr-42
git -C "$q7072/work" worktree add -q "$q7_wt/pr-40" maya/pr-40
git -C "$q7072/work" worktree add -q "$q7_wt/pr-42" maya/pr-42
git -C "$q7072/work" worktree add -q -b maya/shade "$q7_wt/shade" origin/main
( cd "$q7_wt/shade" && printf 'Shade cloth.\n' > shade.md && git add shade.md && git -c user.name=Maya -c user.email=maya@example.com commit -q -m "Shade the seedlings" && mkdir .scratch && echo notes > .scratch/notes )
mkdir -p "$q7072/garden-photos" "$q7072/worktrees/seed-library/sorting"; echo leaf > "$q7072/garden-photos/leaf"; echo list > "$q7072/worktrees/seed-library/sorting/list"
q7_there() { for q7_f in "$q7_wt/shade/.scratch/notes" "$q7_wt/shade/shade.md" "$q7072/garden-photos/leaf" "$q7072/worktrees/seed-library/sorting/list" "$@"; do [ -e "$q7_f" ] || printf 'missing %s\n' "${q7_f#"$q7072/"}"; done; [ ! -e "$q7072-ended" ] || echo "something was moved aside"; }

# A failed batch first: nothing lands, and every worktree is where it was.
printf 'checks\tsuccess\ntests (web)\tfailure\nCI passed\tfailure\n' > "$q7072/gh/checks-batch"; echo failure > "$q7072/gh/batch-conclusion"
: > "$q7072/gh/open-list"; : > "$q7072/gh/calls"
q7_out=$(QUEUE_IN_DRAIN=1 QUEUE_NO_HALVING=1 pos_queue "$q7072" --batch 40 42)
eq "the failed batch landed nothing" "no no" "$(pos_landed "$q7072" 40) $(pos_landed "$q7072" 42)"
eq "after a failed batch every member's worktree, the one in use and the other folders are there" "" "$(q7_there "$q7_wt/pr-40/.git" "$q7_wt/pr-42/.git")"

# Then a landing, with a sibling worktree still in use: only the landed members' worktrees go, each named.
printf 'checks\tsuccess\nclassify\tsuccess\napp\tsuccess\nscreens\tsuccess\ntests (web)\tsuccess\nCI passed\tsuccess\n' > "$q7072/gh/checks-batch"; echo success > "$q7072/gh/batch-conclusion"
rm -f "$q7072/gh/runs-done"; : > "$q7072/gh/open-batches"
q7_out=$(QUEUE_IN_DRAIN=1 pos_queue "$q7072" --batch 40 42)
eq "the batch landed" "yes yes" "$(pos_landed "$q7072" 40) $(pos_landed "$q7072" 42)"
eq "each landed worktree is removed and named" "2 gone gone" "$(printf '%s\n' "$q7_out" | grep -c '^removed .*/worktrees/rooftop/pr-4[02]$') $([ -e "$q7_wt/pr-40" ] || echo gone) $([ -e "$q7_wt/pr-42" ] || echo gone)"
eq "the worktree in use, with work not pushed, and every other folder are untouched" "" "$(q7_there)"
# A whole tidy: a session's own folder beside its worktrees stays; one a worktree left behind is moved and named.
mkdir -p "$q7_wt/session"; echo plan > "$q7_wt/session/plan"
q7_tidy() { ( cd "$q7072/work" && PATH="$q7072/bin:$PATH" POS_DIR="$q7072" sh scripts/worktrees.sh prune --apply 2>&1 ) | grep '^leftover' || true; }
eq "a folder no worktree of this project ever was is left where it is" "" "$(q7_tidy)$(q7_there "$q7_wt/session/plan")"
git -C "$q7072/work" worktree add -q -b maya/trellis "$q7_wt/trellis" origin/main
( cd "$q7072/work" && PATH="$q7072/bin:$PATH" POS_DIR="$q7072" sh scripts/worktrees.sh list >/dev/null 2>&1 )
echo left > "$q7_wt/trellis/left"; mv "$q7_wt/trellis/.git" "$q7072/trellis-git"; git -C "$q7072/work" worktree prune
q7_out=$(q7_tidy)
eq "a folder a worktree of this project left behind is moved aside and named" "1 gone kept" "$(printf '%s\n' "$q7_out" | grep -c 'worktrees/rooftop/trellis moved aside to') $([ -e "$q7_wt/trellis" ] || echo gone) $([ -f "$q7_wt/session/plan" ] && echo kept)"
rm -rf "${q7072%/projects}"
