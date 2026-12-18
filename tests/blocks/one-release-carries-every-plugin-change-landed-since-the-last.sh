section 'one release carries every plugin change landed since the last'
# Maya's rooftop-garden plugin project. A release waits while other plugin changes are on their way to main and goes when none is, or when the gap has passed.
. "$root/scripts/drive/drive-lib.sh"
. "$root/scripts/drive/release-lib.sh"
rg_dir=$(mktemp -d)
mkdir -p "$rg_dir/bin" "$rg_dir/maya-garden"
printf '#!/bin/sh\nexit 1\n' > "$rg_dir/bin/gh"; chmod +x "$rg_dir/bin/gh"
(
  cd "$rg_dir/maya-garden" || exit 1
  git init -q . && git config user.email t@t && git config user.name t && git branch -M main
  mkdir -p plugin/.claude-plugin
  printf '{\n  "version": "0.1.0"\n}\n' > plugin/.claude-plugin/plugin.json
  git add -A && git commit -q -m release
  echo a > plugin/watering.txt; git add -A && git commit -q -m "Watering reminders"
)
rg_old=$(git -C "$rg_dir/maya-garden" log -1 --format=%ct main)
printf '41\n42\n' > "$rg_dir/two.txt"; printf '41\n' > "$rg_dir/one.txt"; : > "$rg_dir/none.txt"
rg_wait() { (cd "$rg_dir/maya-garden" && PATH="$rg_dir/bin:$PATH" RELEASE_NOW=$((rg_old + $1 * 60)) RELEASE_COMING="$rg_dir/$2.txt" release_wait_reason main); }

eq "three plugin changes on their way: the release waits, and says how long at most" "waiting for 2 other plugin changes on the way to main; the release goes with them or in 15 minutes, whichever comes first" "$(rg_wait 5 two)"
eq "one on its way is said in the singular" "waiting for 1 other plugin change on the way to main; the release goes with them or in 20 minutes, whichever comes first" "$(rg_wait 0 one)"
eq "nothing else on its way: the release goes at once" "" "$(rg_wait 0 none)"
eq "the gap passed with others still on their way: the release goes" "" "$(rg_wait 20 two)"
eq "just under the gap it still waits" "waiting for 2 other plugin changes on the way to main; the release goes with them or in 1 minutes, whichever comes first" "$(rg_wait 19 two)"
eq "the gap is a setting of the script, five minutes shortens it" "" "$(cd "$rg_dir/maya-garden" && PATH="$rg_dir/bin:$PATH" RELEASE_GAP_MINUTES=5 RELEASE_NOW=$((rg_old + 360)) RELEASE_COMING="$rg_dir/two.txt" release_wait_reason main)"
eq "a gap that is not a number falls back to twenty minutes" "waiting for 2 other plugin changes on the way to main; the release goes with them or in 15 minutes, whichever comes first" "$(cd "$rg_dir/maya-garden" && PATH="$rg_dir/bin:$PATH" RELEASE_GAP_MINUTES=soon RELEASE_NOW=$((rg_old + 300)) RELEASE_COMING="$rg_dir/two.txt" release_wait_reason main)"
eq "the age is read from the oldest unreleased plugin commit in git, not from a stand-in" "" "$(cd "$rg_dir/maya-garden" && PATH="$rg_dir/bin:$PATH" RELEASE_NOW=$((rg_old + 3600)) RELEASE_COMING="$rg_dir/two.txt" release_wait_reason main)"
eq "a project with no version history is never held" "" "$(cd "$(mktemp -d)" && RELEASE_COMING="$rg_dir/two.txt" release_wait_reason main)"

# What the proposal and the script say while it waits. The script is named from the plugin root ($root), never from the
# folder the suite was started in: run by itself from a project's root, the block would otherwise look for it there.
rg_prep() { (cd "$rg_dir/maya-garden" && PATH="$rg_dir/bin:$PATH" PREPARE_ISSUES=/dev/null PREPARE_PULLS=/dev/null RELEASE_NOW=$((rg_old + $1 * 60)) RELEASE_COMING="$rg_dir/$2.txt" sh "$root/scripts/release/prepare.sh" --dry-run 2>/dev/null | tail -n 1); }
eq "prepare.sh waits and says why, so nothing is cut" "release: waiting for 2 other plugin changes on the way to main; the release goes with them or in 15 minutes, whichever comes first" "$(rg_prep 5 two)"
rg_go=$(rg_prep 0 none)
eq "prepare.sh goes when nothing else is on its way" "0" "$(case "$rg_go" in *waiting*) echo 1 ;; *) echo 0 ;; esac)"
rg_go=$(rg_prep 25 two)
eq "prepare.sh goes when the gap has passed" "0" "$(case "$rg_go" in *waiting*) echo 1 ;; *) echo 0 ;; esac)"
rg_prop() { (cd "$rg_dir/maya-garden" && PATH="$rg_dir/bin:$PATH" RELEASE_NOW=$((rg_old + $1 * 60)) RELEASE_COMING="$rg_dir/$2.txt" release_proposal "" ""); }
eq "the plan proposes no release while it waits, and names why" "note: the release of 0.1.1 is waiting for 2 other plugin changes on the way to main; the release goes with them or in 15 minutes, whichever comes first" "$(rg_prop 5 two)"
eq "the plan proposes the release when it is due" "release 0.1.1 (1 plugin commit unreleased)" "$(rg_prop 0 none)"
eq "one rule in one place: only release-lib.sh defines it, and prepare.sh and the proposal call it" "1 1 1" "$(grep -c '^release_wait_reason()' "$root/scripts/drive/release-lib.sh") $(grep -c 'release_wait_reason' "$root/scripts/release/prepare.sh" | sed 's/^[2-9]/1/; s/^1$/1/') $(grep -c 'rp_wait=$(release_wait_reason' "$root/scripts/drive/release-lib.sh")"
eq "the drive skill names the wait" "1" "$(grep -q 'whichever comes first' "$root/skills/project-drive/SKILL.md" && echo 1 || echo 0)"
