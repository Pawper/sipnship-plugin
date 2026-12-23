section 'the drive reads a red pull request nobody works, a stale main, and a release already underway (drive)'
PLUGIN_PUBLISHED_TAGS=; export PLUGIN_PUBLISHED_TAGS
. "$root/scripts/drive/release-lib.sh"
. "$root/scripts/drive/rank-lib.sh"
nb_t=$(printf '\t')
# A red pull request is busy only for a push in the last 30 minutes: a comment, the drive's own post or a re-run never counts.
eq "the plan passes no comment time to the busy reading" "0" "$(grep -c 'issues/$p_num/comments' "$root/scripts/drive/pr-read-lib.sh")"
eq "red, last push 2 hours ago: nobody is on it" "no" "$(recently_touched 1000 '' 8200 30)"
eq "red, pushed 10 minutes ago: someone is" "yes" "$(recently_touched 7600 '' 8200 30)"
eq "a red change waits 10 minutes from its last push, a conflicting one 30" "1" "$(grep -c 'p_wait=30; \[ "$p_ci" != red \] || p_wait=10' "$root/scripts/drive/pr-read-lib.sh")"
eq "red, last push 42 minutes ago, is past the red wait" "no" "$(recently_touched 5680 '' 8200 10)"
eq "leftover remote branches are an unnumbered note, never a goal" "note: 300 branch(es) are still on the remote after their pull request merged or closed. run it
stop: nothing to propose" "$(propose_round "$(printf 'audit\t300 branch(es) are still on the remote after their pull request merged or closed. run it\n')" 2 4 2 | number_proposal "$(cat)")"
eq "a held change holds no round: the approval leaves queue:hold pull requests out of the running ones" "1" "$(grep -c -- '--jq "$PULL_LINES_JQ"' "$root/scripts/drive/approval.sh")"
# A round held behind one pull request for over an hour says so, with the time; the other areas' units start anyway.
eq "held 2 hours 5 minutes is named with its time" "waits: the round has been held behind pull request 53 for 2 hours 5 minutes; units in other areas start anyway" "$(held_wait_note "$(printf '53\t1000\n')" 8500)"
eq "held 70 minutes reads as one hour" "waits: the round has been held behind pull request 53 for 1 hour 10 minutes; units in other areas start anyway" "$(held_wait_note "$(printf '53\t1000\n')" 5200)"
eq "held under an hour says nothing" "" "$(held_wait_note "$(printf '53\t1000\n')" 4000)"
eq "nothing held says nothing" "" "$(held_wait_note '' 8500)"
eq "plan.sh prints the held-behind note" "1" "$(grep -c 'held_wait_note "' "$root/scripts/drive/plan.sh")"
nb_snap=$(printf 'pr\t53\tSeed list\tred\tmergeable\tapp\nissue\t9\tReady thing\tready\tno\nissue\t10\tAnother\tready\tno\n')
eq "red and quiet gets a fix sent, and the ready issues are dispatched beside it" "fix-pr 53${nb_t}Seed list
dispatch 9${nb_t}Ready thing" "$(propose_round "$(overlay_rest "$nb_snap" "$(printf '53\tunstable\t0\tno\tno\tno\n')")" 2 4 2 | sed -n '1,2p')"
eq "red after two fixes is set aside, the round moves on" "set-aside 53${nb_t}Seed list${nb_t}(red 2 times)" "$(propose_round "$(overlay_rest "$nb_snap" "$(printf '53\tunstable\t2\tno\tno\tno\n')")" 2 4 2 | sed -n 1p)"
eq "red with a recent push is a busy line, the other issues still dispatch" "busy 53${nb_t}Seed list${nb_t}its last push is recent (a red change waits 10 minutes from its last push, a conflicting one 30); someone is on it
dispatch 9${nb_t}Ready thing" "$(propose_round "$(overlay_rest "$nb_snap" "$(printf '53\tunstable\t0\tno\tyes\tno\n')")" 2 4 2 | sed -n '1,2p')"

# Start-now requests that carry the builder's own words are printed with them, one line each.
nb_c="2026-11-13T19:00:00Z${nb_t}maya${nb_t}Queue request: start-now by maya: Owner: get it done now with #1462, same rows
2026-11-13T19:01:00Z${nb_t}maya${nb_t}Queue request: start-now by maya: Owner: rush it; Finished back to issue rows
2026-11-13T19:02:00Z${nb_t}sipnship[bot]${nb_t}Queue request: start-now #1462 by maya"
eq "start-now with words prints the words; one with an issue prints its number" "start-now ? by maya: Owner: get it done now with #1462, same rows
start-now ? by maya: Owner: rush it; Finished back to issue rows
start-now 1462 by maya" "$(work_requests "$nb_c" 2026-11-13T00:00:00Z 2026-11-13T00:00:00Z)"
eq "an answer on #0 spends the round-wide ones, not the issue's" "start-now 1462 by maya" "$(work_requests "$nb_c
2026-11-13T19:05:00Z${nb_t}maya${nb_t}Queue answer: start-now #0: started-now" 2026-11-13T00:00:00Z 2026-11-13T00:00:00Z)"
eq "a round-wide start-now with no words still reads as start-now 0" "start-now 0 by maya" "$(work_requests "2026-11-13T19:00:00Z${nb_t}maya${nb_t}Queue request: start-now by maya" 2026-11-13T00:00:00Z 2026-11-13T00:00:00Z)"
eq "approval reads a round-wide Start now as it reads Start this round, with or without words" "maya maya maya" "$(start_request 'Queue request: start-now by maya') $(start_request 'Queue request: start-now by maya: the reviews are blocked') $(start_request 'Queue request: start-now #0 by maya')"
eq "a Start now that names an issue does not start the round" "" "$(start_request 'Queue request: start-now #301 by maya')"
eq "approval.sh counts a number-less Start now as the reply that starts the round" "1" "$(grep -c 'start-now( #0)? by' "$root/scripts/drive/approval.sh")"

# A fix for a failure on main never waits behind the round it blocks, and a failed drive-issue lookup says so.
mf_facts=$(printf 'issue\t70\tWater schedule row\tstate:ready\t2026-11-14T10:00:00Z\tShows the next watering\nissue\t71\tTwo test files fail on main\tstate:ready\t2026-11-14T10:00:00Z\tThe seed list test and the bed map test fail on main.\n')
eq "an issue saying tests fail on main is a fix for main" "71" "$(mainfix_numbers "$mf_facts")"
mf_units=$(printf 'unit\t70\tWater schedule row\t\tsrc/water/row.ts\nunit\t71\tTwo test files fail on main\t\ttest/seed.test.ts\n')
mf_round=$(apply_units "$(printf 'merge 41\ndispatch 70\tWater schedule row\ndispatch 71\tTwo test files fail on main\nstop: proposal ready for approval')" "$mf_units" 2 71)
eq "the plan puts the fix for main first, marked, then the rest" "dispatch 71${nb_t}Two test files fail on main${nb_t}First: A fix for a failure on main
merge 41
dispatch 70${nb_t}Water schedule row
stop: proposal ready for approval" "$(lead_main_fixes "$mf_round")"
eq "the approval holds the feature work behind the running round and not the fix for main" "dispatch 71${nb_t}Two test files fail on main${nb_t}First: A fix for a failure on main
merge 41
held: 1 dispatch goal(s) wait for the running round (#9) to land" "$(hold_dispatch "$(lead_main_fixes "$mf_round" | sed '/^stop:/d')" 9)"
eq "no drain while a fix for main is ready: the round waits on it, naming each pull request" "landing 41 42: green, but main fails the same test; the round waits on the fix for main (#71) before they are batched
stop: proposal ready for approval" "$(hold_drain_for_main "$(printf 'drain 41 42\t(green for 30 minutes; one drain lands them)\nstop: proposal ready for approval')" 71)"
eq "with main right a drain goes on as it came" "drain 41 42${nb_t}(green)" "$(hold_drain_for_main "$(printf 'drain 41 42\t(green)')" '')"
eq "plan.sh puts the fix for main first and holds the drain" "1 1" "$(grep -c 'lead_main_fixes "\$round"' "$root/scripts/drive/plan.sh") $(grep -c 'hold_drain_for_main "\$round" "\$MAINFIX_ISSUES"' "$root/scripts/drive/plan.sh")"
eq "a drive issue found reads as on" "on 12" "$(auto_drive_state "$(printf '12\tdrive,drive:auto\t3')")"
eq "no drive issue reads as none" "none" "$(auto_drive_state '')"
eq "the drive issue is a standing issue, whatever its State" "yes yes" "$(standing_issue 'drive,state:ready,drive:auto') $(standing_issue 'State: Ready,Drive')"
eq "the audit issue is a standing issue" "yes" "$(standing_issue 'audit,state:ready')"
eq "a label that only starts the same is not one, and plain work is not" "no no" "$(standing_issue 'driven,state:ready') $(standing_issue 'state:ready,area:plugin')"
eq "plan.sh leaves the drive and audit issues out of its snapshot and its dispatch guesses" "2" "$(cat "$root/scripts/drive/plan-ready-lib.sh" "$root/scripts/drive/snapshot-rows-lib.sh" | grep -cE 'standing \|\| red\) continue|standing && st == "ready"')"
eq "a failed lookup reads as failed, never as none" "failed" "$(auto_drive_state 'lookup-failed')"
eq "and the plan says the lookup failed, not that Auto Drive is off" "auto drive: not known; the lookup of the drive issue failed (it may still exist), so try the round again or ask in the session" "$(auto_line failed)"
eq "the one reader of the drive issue is used by every script" "4" "$(grep -l 'drive_line=$(drive_issue_line)' "$root"/scripts/drive/approval.sh "$root"/scripts/drive/plan.sh "$root"/scripts/drive/work-requests.sh "$root"/scripts/drive/handoff.sh | wc -l | tr -d ' ')"
eq "a short unit prompt that points at a brief and a pull request is no lookup" "routine" "$(task_tier general-purpose 'Unit B' 'Read the brief at .scratch/drive/brief.md in full and do what it says for unit B. Find your issues there.')"
eq "a prompt naming a branch to work on is no lookup either" "routine" "$(task_tier general-purpose 'Unit C' 'List the failing tests on your branch issue-9-r51 and report them.')"
eq "a find with no branch, worktree or pull request is still a lookup" "lookup" "$(task_tier general-purpose 'Find the parser' 'Find which file parses dates and list the callers')"

# A release already underway is a hold naming its issue, never a second goal.
nb_facts=$(printf 'issue\t1450\tRelease the plugin as 0.43.12\tstate:in-progress\t2026-11-13T21:00:00Z\tbump\nissue\t1451\tRelease the plugin as 0.43.121\tstate:ready\t2026-11-13T21:00:00Z\tx\nissue\t1452\tScreen fix\tstate:ready\t2026-11-13T21:00:00Z\tx\n')
eq "an open issue that names the release is found" "1450${nb_t}Release the plugin as 0.43.12" "$(open_release_issue "$nb_facts" 0.43.12)"
eq "a longer version is not the same release" "" "$(open_release_issue "$nb_facts" 0.43.1)"
eq "no issue names it: nothing found" "" "$(open_release_issue "$nb_facts" 0.43.13)"
eq "a release hold goes in before the stop line without changing it" "hold${nb_t}1450${nb_t}Release the plugin as 0.43.12${nb_t}the release of 0.43.12 is already underway
stop: nothing to propose" "$(add_release "stop: nothing to propose" "$(printf 'hold\t1450\tRelease the plugin as 0.43.12\tthe release of 0.43.12 is already underway')")"
eq "a release goal still makes the proposal ready" "release 0.43.12 (1 plugin commit unreleased)
stop: proposal ready for approval" "$(add_release "stop: nothing to propose" "release 0.43.12 (1 plugin commit unreleased)")"
eq "plan.sh reads the release from release-lib" "1" "$(grep -c 'release_proposal "$facts" "$pull_links"' "$root/scripts/drive/plan.sh")"
# The release is read from the remote's main: a checkout nobody fast-forwarded proposes the same release.
nb_g="$SUITE_TMP_ROOT/release-git"; mkdir -p "$nb_g/origin" "$nb_g/clone"
git -C "$nb_g/origin" init -q -b main && git -C "$nb_g/origin" config user.email t@t && git -C "$nb_g/origin" config user.name t
mkdir -p "$nb_g/origin/plugin/.claude-plugin"
printf '{"version": "0.1.0"}\n' > "$nb_g/origin/plugin/.claude-plugin/plugin.json"
git -C "$nb_g/origin" add -A && git -C "$nb_g/origin" commit -q -m release
git clone -q "$nb_g/origin" "$nb_g/clone" 2>/dev/null
printf 'x\n' > "$nb_g/origin/plugin/a.txt"; git -C "$nb_g/origin" add -A && git -C "$nb_g/origin" commit -q -m "plugin change"
eq "a stale checkout proposes the release after its own fetch" "release 0.1.1 (1 plugin commit unreleased)" "$(cd "$nb_g/clone" && gh() { return 1; } && release_proposal '' '')"
eq "the local main alone would have proposed none" "" "$(cd "$nb_g/clone" && release_goal 0.1.0 "$(plugin_unreleased_count main)")"
# Two release pull requests landing out of order can leave main's own version
# behind what is already published (#2052): the release number always comes
# from the newer of the two, never from main alone.
eq "newer_plugin_version keeps the greater of two versions" "0.43.45" "$(newer_plugin_version 0.43.44 0.43.45)"
eq "newer_plugin_version the same either way round" "0.43.45" "$(newer_plugin_version 0.43.45 0.43.44)"
eq "newer_plugin_version passes a lone version through when the other is empty" "0.43.44 0.43.44" "$(newer_plugin_version '' 0.43.44) $(newer_plugin_version 0.43.44 '')"
eq "newer_plugin_version is empty when both are" "" "$(newer_plugin_version '' '')"
# The tags API names no order (a tag for an earlier version can be read after
# a later one, exactly when releases land out of turn): the highest version
# wins, never the first or last the call happens to list.
eq "published_plugin_version takes the highest tag, whatever order the API lists them in" "0.43.45" "$(gh() { printf 'v0.43.44\nv0.43.45\nv0.43.40\n'; } && published_plugin_version)"
eq "published_plugin_version is empty when the call fails, so main alone still decides" "" "$(gh() { return 1; } && published_plugin_version)"
# #3231: a release that did not publish is said, and no release follows it until the key works again.
eq "a newer version on main than the public one says the newest release has not been published" "the newest release has not been published: the plugin is made at 0.43.173, the public repository shows 0.43.123" "$(release_unpublished_say 0.43.173 0.43.123)"
eq "equal versions say nothing" "" "$(release_unpublished_say 0.43.123 0.43.123)"
eq "an unreadable public version says nothing" "" "$(release_unpublished_say 0.43.173 '')"
eq "an open release-red issue is read from the one REST call" "77" "$(gh() { printf '77\r\n'; } && release_red_issue)"
eq "no release-red issue reads as nothing" "" "$(gh() { printf '\n'; } && release_red_issue)"
eq "a landing says Landed, not published while a failed release is open" "release: Landed, not published; the last release did not reach the public repository (issue #77), and the next one carries everything since." "$( ( say() { printf '%s\n' "$*"; }; . "$root/templates/scripts/ci/queue/deploy.sh" 2>/dev/null; gh() { printf '77\n'; }; release_not_published_say ) )"
eq "a landing says nothing of it when no failed release is open" "" "$( ( say() { printf '%s\n' "$*"; }; . "$root/templates/scripts/ci/queue/deploy.sh" 2>/dev/null; gh() { printf '\n'; }; release_not_published_say ) )"
eq "a failed release's second failure in a row says again, since" "Again, since 2026-11-25T21:46:00Z: the plugin release plugin-v0.43.125 did not publish either." "$( ( RELEASE_RED_SOURCE_ONLY=yes; . "$root/../scripts/release-red.sh"; release_red_again plugin-v0.43.125 https://example.test/run/2 2026-11-25T21:46:00Z | head -n 1 ) )"
eq "a refused key is named by its name only, never shown" "0" "$( ( RELEASE_RED_SOURCE_ONLY=yes; . "$root/../scripts/release-red.sh"; release_red_body plugin-v0.43.124 run refused | grep -c 'x-access-token\|ghp_\|github_pat' ) )"
eq "a refused key comes with numbered steps, no choices" "0" "$( ( RELEASE_RED_SOURCE_ONLY=yes; . "$root/../scripts/release-red.sh"; release_red_steps refused | grep -c 'Recommended' ) )"
eq "the release workflow says a failed release and a published one" "2" "$(grep -c 'sh scripts/release-red.sh' "$root/../.github/workflows/plugin-release.yml")"
eq "the plan's note while a failed release is open names the issue and the next release" "note: the last release did not publish (issue #77), so no release is proposed; the next one, 0.43.174, goes out when the key works again and carries everything since" "$(release_red_say 77 0.43.174)"

# A ready issue that fixes a failure on main leads; two issues on one tab's rows are one unit.
eq "an issue saying a test fails on main fixes main" "yes" "$(fixes_main 'Make the watering test pass again; it fails on main since the last merge')"
eq "a feature issue does not" "no" "$(fixes_main 'Show the Main card heading on one line; the check list is shorter')"
eq "a failing check named in the Main card is not main failing" "no" "$(fixes_main 'The Main card shows a failing check in red')"
eq "the ready issues that fix main are found in the facts" "9 11" "$(mainfix_numbers "$(printf 'issue\t9\tFix the failing test on main\tstate:ready\tt\tx\nissue\t10\tAdd a row\tstate:ready\tt\tx\nissue\t11\tx\tstate:ready\tt\tThe build is red on main\nissue\t12\tFix main test\tstate:in-progress\tt\tx\n')")"
eq "a ready fix for main leads, so it is the one that is not deferred" "dispatch 9${nb_t}Fix main test
defer 1 ready issue(s): the limit on agents is reached this round" "$(MAINFIX_ISSUES=9 propose_round "$(printf 'issue\t8\tFeature\tready\tno\nissue\t9\tFix main test\tready\tno\n')" 1 4 2 | sed -n '1,2p')"
eq "a bundle with a main fix outranks a larger bundle" "dispatch 9${nb_t}Fix main${nb_t}First: A fix for a failure on main" "$(apply_units "$(printf 'dispatch 1\ndispatch 9\nstop: proposal ready\n')" "$(printf 'unit\t3 4\tA | B\twhy\tx\nunit\t9\tFix main\t\ty\n')" 1 9 | sed -n 1p)"
nb_p=$(printf 'packages/web/src/work-rows.ts\nscripts/ci/hotspots.txt\nspecs/010-work/')
eq "a screen issue that only mentions a CI file in passing is not plugin or CI work" "packages/web/src/work-rows.ts
specs/010-work/" "$(changed_paths "$nb_p")"
eq "a plugin issue keeps its plugin and CI paths" "plugin/scripts/drive/plan.sh
scripts/ci/hotspots.txt" "$(changed_paths "$(printf 'plugin/scripts/drive/plan.sh\nscripts/ci/hotspots.txt')")"
eq "so a screen issue is not bundled with the drive scripts" "2" "$(plan_units "$(printf '1\tScreen\t%s\n2\tDrive fix\tplugin/scripts/drive/plan.sh\n' "$(guess_files 'Rows: packages/web/src/work-rows.ts, limits in scripts/ci/hotspots.txt' '' '')")" '' | grep -c '^unit')"
eq "plan.sh places an issue by its title and the start of its body" "1" "$(grep -c 'title_area_files(title " " body, areas)' "$root/scripts/drive/plan-ready-lib.sh")"
unset PLUGIN_PUBLISHED_TAGS
