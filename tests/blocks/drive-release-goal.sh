section 'drive release goal'
. "$root/scripts/drive/drive-lib.sh"
. "$root/scripts/drive/release-lib.sh"
. "$root/scripts/drive/auto-lib.sh"
eq "next patch bumps the last part" "0.23.8" "$(next_patch 0.23.7)"
eq "next patch carries no overflow" "1.0.10" "$(next_patch 1.0.9)"
eq "next patch refuses a non-version" "" "$(next_patch latest)"
eq "release goal names version and count" "release 0.23.8 (3 plugin commits unreleased)" "$(release_goal 0.23.7 3)"
eq "release goal says commit for one" "release 0.23.8 (1 plugin commit unreleased)" "$(release_goal 0.23.7 1)"
eq "release goal silent at zero" "" "$(release_goal 0.23.7 0)"
eq "release goal silent with no count" "" "$(release_goal 0.23.7 '')"
eq "add goal goes before the stop line" "merge 5
release 0.1.1 (2 plugin commits unreleased)
stop: proposal ready for approval" "$(add_goal "$(printf 'merge 5\nstop: proposal ready for approval')" "release 0.1.1 (2 plugin commits unreleased)")"
eq "add goal turns an idle stop into a ready one" "release 0.1.1 (2 plugin commits unreleased)
stop: proposal ready for approval" "$(add_goal "stop: nothing to propose" "release 0.1.1 (2 plugin commits unreleased)")"
rel_dir=$(mktemp -d)
(
  cd "$rel_dir" || exit 1
  PLUGIN_PUBLISHED_TAGS=; export PLUGIN_PUBLISHED_TAGS
  git init -q . && git config user.email t@t && git config user.name t
  mkdir -p plugin/.claude-plugin
  printf '{\n  "version": "0.1.0"\n}\n' > plugin/.claude-plugin/plugin.json
  git add -A && git commit -q -m release
  git branch -M main
  printf '%s\n' "$(plugin_unreleased_count)" > "$rel_dir/c0"
  echo a > plugin/a.txt; git add -A && git commit -q -m a
  echo other > other.txt; git add -A && git commit -q -m other
  echo b > plugin/b.txt; git add -A && git commit -q -m b
  printf '%s\n' "$(plugin_unreleased_count)" > "$rel_dir/c2"
  printf '{\n  "version": "0.1.1"\n}\n' > plugin/.claude-plugin/plugin.json
  git add -A && git commit -q -m bump
  printf '%s\n' "$(plugin_unreleased_count)" > "$rel_dir/c3"
  mv plugin/.claude-plugin/plugin.json plugin/.claude-plugin/p.bak
  printf '%s\n' "$(plugin_unreleased_count)" > "$rel_dir/cn"
)
eq "no commits since the release counts zero" "0" "$(cat "$rel_dir/c0")"
eq "counts only commits touching plugin since the version change" "2" "$(cat "$rel_dir/c2")"
eq "a version bump resets the count" "0" "$(cat "$rel_dir/c3")"
eq "no plugin version file prints nothing" "" "$(cat "$rel_dir/cn")"
eq "session brief names the unreleased count" "1" "$(grep -q 'unreleased commit' "$root/hooks/scripts/session-brief-local.sh" && echo 1 || echo 0)"
eq "drive skill names the release goal" "1" "$(grep -q 'release X.Y.Z' "$root/skills/project-drive/SKILL.md" && echo 1 || echo 0)"
. "$root/scripts/drive/release-lib.sh"
. "$root/scripts/drive/deploy-goal-lib.sh"
dg_now=1000000
eq "deploy goal: three landed changes, the oldest 42 minutes ago, nothing deploying" "deploy (3 landed changes are not live yet, the oldest for 42 minutes)" "$(deploy_goal 3 $((dg_now - 2520)) $dg_now no)"
eq "deploy goal says change for one" "deploy (1 landed change is not live yet, the oldest for 10 minutes)" "$(deploy_goal 1 $((dg_now - 600)) $dg_now no)"
eq "deploy goal: given its few minutes first" "" "$(deploy_goal 2 $((dg_now - 540)) $dg_now no)"
eq "deploy goal: none while a deploy runs" "" "$(deploy_goal 2 $((dg_now - 3600)) $dg_now yes)"
eq "deploy goal: nothing behind, nothing proposed" "" "$(deploy_goal 0 $((dg_now - 3600)) $dg_now no)"
eq "deploy goal: no landing time, nothing proposed" "" "$(deploy_goal 2 '' $dg_now no)"
eq "a deploy goal is a goal: the proposal is ready for approval" "deploy (1 landed change is not live yet, the oldest for 12 minutes)
stop: proposal ready for approval" "$(add_deploy 'stop: nothing to propose' 'deploy (1 landed change is not live yet, the oldest for 12 minutes)')"
eq "no deploy line leaves the round as it was" "stop: nothing to propose" "$(add_deploy 'stop: nothing to propose' '')"
eq "a project with no deploy settings proposes nothing" "" "$(cd "$(mktemp -d)" && deploy_proposal)"
# #7000: a branch that merged main in lists, against itself, files production already holds. Only files on
# which production and main differ can still have to ship.
nd=$(mktemp -d); mkdir -p "$nd/bin"; printf '#!/bin/sh\n' > "$nd/bin/gh"; chmod +x "$nd/bin/gh"
(
  GIT_AUTHOR_DATE='2026-01-01T12:00:00' GIT_COMMITTER_DATE='2026-01-01T12:00:00'; export GIT_AUTHOR_DATE GIT_COMMITTER_DATE
  git init -q -b main "$nd/repo" && cd "$nd/repo" || exit 1
  git config user.email t@t && git config user.name t
  git commit -q --allow-empty -m start && git branch side
  echo one > app.js; git add app.js && git commit -q -m app
  git update-ref refs/deploy/production HEAD && git remote add origin .
  git checkout -q side; echo notes > notes.md; git add notes.md && git commit -q -m notes
  git merge -q --no-ff -m 'main into the branch' main
  git checkout -q main && git merge -q --no-ff -m land side
  mkdir -p .claude scripts/ci; printf '{"path": "runner"}\n' > .claude/deploy.json
  cp "$root/templates/scripts/ci/deploy-lib.sh" scripts/ci/deploy-lib.sh
) >/dev/null 2>&1
nd_ask() { (cd "$nd/repo" && PATH="$nd/bin:$PATH" RELEASE_REF=main deploy_proposal); }
eq "a branch that merged main in and landed only files that never ship: no deploy is proposed" "" "$(nd_ask)"
(cd "$nd/repo" && echo two > page.js && git add page.js && GIT_COMMITTER_DATE='2026-01-02T12:00:00' git commit -q -m page)
eq "...and a file that ships, landed after it, is the one change counted" "deploy (1 landed change is" "$(nd_ask | cut -c1-26)"
eq "plan.sh adds the deploy goal and the skill names it" "1 1" "$(grep -c 'add_deploy "\$round" "\$(deploy_proposal)"' "$root/scripts/drive/plan.sh") $(grep -c 'landed changes are not live yet' "$root/skills/project-drive/SKILL.md")"
eq "plan script adds the release goal, read in release-lib" "1" "$(grep -q release_goal "$root/scripts/drive/release-lib.sh" && grep -q release_proposal "$root/scripts/drive/plan.sh" && echo 1 || echo 0)"

# #3315: the drive's release step runs from an old installed copy and cannot mend itself.
op_dir=$(mktemp -d)
eq "no plugin folder of its own: a consuming project" "no" "$(cd "$op_dir" && own_plugin_checkout)"
mkdir -p "$op_dir/plugin/.claude-plugin"
printf '{"version": "0.1.0"}\n' > "$op_dir/plugin/.claude-plugin/plugin.json"
eq "a plugin.json of its own: a project that develops the plugin" "yes" "$(cd "$op_dir" && own_plugin_checkout)"
eq "release_prepare_script picks the project's own checkout when it develops the plugin" "$op_dir/plugin/scripts/release/prepare.sh" "$(cd "$op_dir" && release_prepare_script /installed/plugin/scripts/release/prepare.sh)"
op_bare_dir=$(mktemp -d)
eq "release_prepare_script leaves a consuming project's default alone" "/installed/plugin/scripts/release/prepare.sh" "$(cd "$op_bare_dir" && release_prepare_script /installed/plugin/scripts/release/prepare.sh)"
. "$root/scripts/drive/checkout-lib.sh"
# checkout_level_with_main: the drive's own checkout is brought level with main before anything else reads
# it, and says one line when it cannot (#3315).
cb_g="$SUITE_TMP_ROOT/checkout-sync-git"; mkdir -p "$cb_g/origin"
git -C "$cb_g/origin" init -q -b main && git -C "$cb_g/origin" config user.email t@t && git -C "$cb_g/origin" config user.name t
git -C "$cb_g/origin" commit -q --allow-empty -m one
git clone -q "$cb_g/origin" "$cb_g/clone" 2>/dev/null
(cd "$cb_g/clone" && git config user.email t@t && git config user.name t) >/dev/null 2>&1
eq "already level with main: nothing is said and nothing to move" "" "$(cd "$cb_g/clone" && checkout_level_with_main)"
git -C "$cb_g/origin" commit -q --allow-empty -m two
eq "one landing behind, no local commit of its own: brought level in silence" "" "$(cd "$cb_g/clone" && checkout_level_with_main)"
eq "...and the checkout really moved" "$(git -C "$cb_g/origin" rev-parse main)" "$(git -C "$cb_g/clone" rev-parse main)"
git -C "$cb_g/origin" commit -q --allow-empty -m three
git -C "$cb_g/clone" commit -q --allow-empty -m "a local commit of its own"
cl_before=$(git -C "$cb_g/clone" rev-parse HEAD)
eq "behind, diverged by a local commit of its own: the fast-forward cannot run, and the one line says how far behind" "checkout: 1 commit behind main and could not be brought level with it: it has 1 commit(s) of its own that main does not; move them to a branch of their own and the next look catches up" "$(cd "$cb_g/clone" && checkout_level_with_main)"
eq "...and the checkout did not move" "$cl_before" "$(git -C "$cb_g/clone" rev-parse HEAD)"
git -C "$cb_g/origin" commit -q --allow-empty -m four
eq "says commits for more than one" "checkout: 2 commits behind main and could not be brought level with it: it has 1 commit(s) of its own that main does not; move them to a branch of their own and the next look catches up" "$(cd "$cb_g/clone" && checkout_level_with_main)"
git -C "$cb_g/clone" checkout -q -b side 2>/dev/null
git -C "$cb_g/origin" commit -q --allow-empty -m five
eq "off main: never touched, whatever main is behind by" "" "$(cd "$cb_g/clone" && checkout_level_with_main)"
cb_proj=$(mktemp -d)
eq "no origin at all: nothing to say" "" "$(cd "$cb_proj" && git init -q -b main >/dev/null 2>&1 && checkout_level_with_main)"
# The wake check runs the release step from the project's own checkout, never a stale installed copy,
# so a fix landed on main mends it at once instead of waiting for a release of its own (#3315).
own_dir=$(mktemp -d)
mkdir -p "$own_dir/plugin/.claude-plugin" "$own_dir/plugin/scripts/release"
printf '{"version": "0.1.0"}\n' > "$own_dir/plugin/.claude-plugin/plugin.json"
printf '#!/bin/sh\necho "release: opened pull request #999 for 0.1.1 (issue #998)"\n' > "$own_dir/plugin/scripts/release/prepare.sh"
chmod +x "$own_dir/plugin/scripts/release/prepare.sh"
inst_dir=$(mktemp -d)
mkdir -p "$inst_dir/drive" "$inst_dir/release"
cp "$root/scripts/drive/"*.sh "$inst_dir/drive/" 2>/dev/null
printf '#!/bin/sh\necho "release: could not prepare 0.43.180 (the issue could not be filed: refused for its first line)"\n' > "$inst_dir/release/prepare.sh"
chmod +x "$inst_dir/release/prepare.sh"
rp_nop="$own_dir/nop.sh"; printf '#!/bin/sh\nexit 0\n' > "$rp_nop"; chmod +x "$rp_nop"
rp_bin=$(mktemp -d); printf '#!/bin/sh\nexit 1\n' > "$rp_bin/gh"; chmod +x "$rp_bin/gh"  # no real GitHub call from this test
rp_run() { PATH="$rp_bin:$PATH" WAKE_SPEND="$rp_nop" WAKE_UPDATE=/dev/null WAKE_FIX_SIDE="$rp_nop" WAKE_CLAIM_STALE="$rp_nop" WAKE_FIX_OWED="$rp_nop" WAKE_FIX_MAIN_OWED="$rp_nop" WAKE_PLAN="$rp_nop" WAKE_APPROVAL="$rp_nop" WAKE_REQUESTS="$rp_nop" sh "$inst_dir/drive/wake-check.sh" 2>&1; }
rp_out=$(cd "$own_dir" && rp_run)
eq "a project that develops the plugin, with an older installed copy whose release step fails, still prepares the release from its own checkout" "release: opened pull request #999 for 0.1.1 (issue #998)" "$(printf '%s\n' "$rp_out" | grep '^release:')"
# A consuming project (no plugin.json of its own) is untouched: the installed copy's own step still runs.
con_dir=$(mktemp -d)
con_out=$(cd "$con_dir" && rp_run)
eq "a consuming project with no plugin source of its own runs the installed copy's own step, untouched" "release: could not prepare 0.43.180 (the issue could not be filed: refused for its first line)" "$(printf '%s\n' "$con_out" | grep '^release:')"
# When this tick's checkout could not be brought level with main, the release step is not even attempted:
# running it from a known-stale checkout would only fail for a reason main may already have fixed, which
# is not a new gap to file (#3315); the one line above already says why.
behind_dir="$cb_g/clone2"
git clone -q "$cb_g/origin" "$behind_dir" 2>/dev/null
(cd "$behind_dir" && git config user.email t@t && git config user.name t) >/dev/null 2>&1
git -C "$cb_g/origin" commit -q --allow-empty -m six
git -C "$behind_dir" commit -q --allow-empty -m "a local commit of its own"
mkdir -p "$behind_dir/plugin/.claude-plugin"
printf '{"version": "0.1.0"}\n' > "$behind_dir/plugin/.claude-plugin/plugin.json"
behind_out=$(cd "$behind_dir" && rp_run)
eq "a checkout that could not be brought level names it and the release step is left for the next tick, not attempted" "checkout: 1 commit behind main and could not be brought level with it: it has 1 commit(s) of its own that main does not; move them to a branch of their own and the next look catches up
release: not attempted; the checkout is behind main (see above), so it is left for the next tick" "$(printf '%s\n' "$behind_out" | grep -E '^(checkout|release):')"
eq "...and such a tick ends with one nothing line saying the checkout is behind, never with no line (#5108)" "1" "$(printf '%s\n' "$behind_out" | grep -c '^nothing: this checkout is behind main')"

