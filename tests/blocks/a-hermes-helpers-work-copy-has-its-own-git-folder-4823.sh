# A helper's work copy is a clone with its own git folder, so what a helper writes into git's files (a hook, an alias, a hooks path) never
# runs in the builder's folder; the change comes back by SipNShip's own step (work-copy.sh --bring). The round's caller and the helper's
# caller make the copy through the one script, so both are held here.
section 'a Hermes helper'"'"'s work copy has its own git folder, so a hook or setting written in it never runs in the project (#4823)'
wc_m() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
wc_dir=$(mktemp -d "${TMPDIR:-/tmp}/wc-XXXXXX")
wc_git() { git -c user.email=maya@example.com -c user.name=Maya "$@"; }
# Maya's rooftop-garden app, twice: one project for the control and one for the copy under test.
wc_make() { git init -q "$1" 2>/dev/null; wc_git -C "$1" commit -q --allow-empty -m 'Plant the beds'; }
wc_make "$wc_dir/control"; wc_make "$wc_dir/garden"
# What a helper's command could do to the git folder it can reach: a post-checkout hook, an alias and a hooks path.
wc_plant() { # GIT_DIR MARK
  mkdir -p "$1/hooks"; printf '#!/bin/sh\ntouch "%s"\n' "$2" > "$1/hooks/post-checkout"; chmod +x "$1/hooks/post-checkout"
  git config --file "$1/config" alias.ship 'push origin HEAD'; git config --file "$1/config" core.hooksPath "$1/hooks"
}
# The control: a worktree of the project, as the copy used to be, shares the project's git folder, so the hook it plants runs in the project.
git -C "$wc_dir/control" worktree add -q "$wc_dir/control-old" -b old 2>/dev/null
wc_plant "$(git -C "$wc_dir/control-old" rev-parse --path-format=absolute --git-common-dir)" "$wc_dir/ran-control"
wc_git -C "$wc_dir/control" checkout -q -b after-old 2>/dev/null
eq "the control: a worktree's hook runs in the project, so this test would see the old gap" "yes alias-set" \
  "$([ -f "$wc_dir/ran-control" ] && echo yes || echo no) $([ -n "$(git -C "$wc_dir/control" config --get alias.ship)" ] && echo alias-set || echo alias-unset)"
# The copy: the real script, then the same writes into the git folder the copy has.
wc_copy=$(sh "$root/scripts/work-copy.sh" "$wc_dir/garden" hermes-t41 2>/dev/null | tail -n 1)
wc_cgit=$(git -C "$wc_copy" rev-parse --path-format=absolute --absolute-git-dir)
wc_plant "$wc_cgit" "$wc_dir/ran-copy"
wc_git -C "$wc_dir/garden" checkout -q -b after-copy 2>/dev/null
eq "the copy has a git folder of its own, apart from the project's" "own" \
  "$([ "$wc_cgit" != "$(git -C "$wc_dir/garden" rev-parse --path-format=absolute --absolute-git-dir)" ] && [ -d "$wc_copy/.git" ] && echo own || echo shared)"
eq "git in the project after the helper's writes ran none of them and holds none of the settings" "no none none" \
  "$([ -f "$wc_dir/ran-copy" ] && echo yes || echo no) $([ -z "$(git -C "$wc_dir/garden" config --get alias.ship)" ] && echo none || echo set) $([ -z "$(git -C "$wc_dir/garden" config --get core.hooksPath)" ] && echo none || echo set)"
wc_git -C "$wc_copy" checkout -q -b again 2>/dev/null
eq "the same hook does run in the copy, where it was written" "yes" "$([ -f "$wc_dir/ran-copy" ] && echo yes || echo no)"
# The change comes back by SipNShip's own step, which runs with hooks off; a branch of that name in the project is never moved.
wc_git -C "$wc_copy" commit -q --allow-empty -m 'Water the beds'
wc_name=$(sh "$root/scripts/work-copy.sh" --bring "$wc_dir/garden" "$wc_copy" 2>/dev/null)
eq "the copy's branch comes into the project by the bring step" "again yes" \
  "$wc_name $(git -C "$wc_dir/garden" rev-parse --verify -q "refs/heads/again" >/dev/null && echo yes || echo no)"
wc_git -C "$wc_dir/garden" checkout -q -b clash 2>/dev/null; wc_git -C "$wc_dir/garden" commit -q --allow-empty -m 'Mine'; wc_git -C "$wc_dir/garden" checkout -q after-copy 2>/dev/null
wc_git -C "$wc_copy" checkout -q -b clash 2>/dev/null; wc_git -C "$wc_copy" commit -q --allow-empty -m 'Theirs'
eq "bring does not move a branch of that name that has moved on its own" "refused" "$(sh "$root/scripts/work-copy.sh" --bring "$wc_dir/garden" "$wc_copy" >/dev/null 2>&1 && echo moved || echo refused)"
# The round's caller makes its copy through the same script.
wc_round=$(node -e "process.stdout.write(require(process.argv[1]).realCopy(process.argv[2], 41))" "$(wc_m "$root/scripts/drive/hermes-round.js")" "$(wc_m "$wc_dir/garden")" 2>/dev/null | tr -d '\r')
eq "the round's copy is a clone of its own too" "own" \
  "$([ -n "$wc_round" ] && [ -d "$wc_round/.git" ] && [ "$(git -C "$wc_round" rev-parse --path-format=absolute --absolute-git-dir)" != "$(git -C "$wc_dir/garden" rev-parse --path-format=absolute --absolute-git-dir)" ] && echo own || echo "shared $wc_round")"
