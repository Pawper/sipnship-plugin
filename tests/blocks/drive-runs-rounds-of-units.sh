section 'drive runs rounds of units'
. "$root/scripts/drive/drive-lib.sh"
. "$root/scripts/drive/auto-lib.sh"
. "$root/scripts/drive/bundle-lib.sh"; . "$root/scripts/drive/guess-lib.sh"
. "$root/scripts/drive/hold-reasons-lib.sh"
. "$root/scripts/drive/round-lib.sh"
. "$root/scripts/drive/workflow-models-lib.sh"
. "$root/scripts/drive/round-notes-lib.sh"
. "$root/scripts/drive/round-sizing-lib.sh"
. "$root/scripts/drive/round-state-lib.sh"
. "$root/scripts/drive/plan-read-lib.sh"
rd_defaults=$(drive_settings '{}')
eq "every round key has its default" "2||2|||" "$(for k in unitsPerRound dispatchModel setAsideAfterReds summaryAt healthCommand healthAbove; do printf '%s|' "$(setting "$rd_defaults" $k)"; done | sed 's/|$//')"
rd_cfg='{"unitsPerRound": 5, "dispatchModel": "sonnet", "setAsideAfterReds": 3, "summaryAt": "07:00", "healthNote": {"command": "echo 9.5", "name": "free disk (GB)", "above": 8}}'
rd_set=$(drive_settings "$rd_cfg")
rd_wf='{"unitsPerRound": 3, "workflowModels": {"round": "haiku", "dispatch": "sonnet"}}'
rd_fill() { workflow_models_fill "$(drive_settings "$1")" "$1"; }
eq "the saved choice fills the model lines a project left empty" "haiku|sonnet" "$(rd_w=$(rd_fill "$rd_wf"); printf '%s|%s' "$(setting "$rd_w" roundModel)" "$(setting "$rd_w" dispatchModel)")"
eq "a model written by hand wins over the saved choice" "opus|opus" "$(rd_w=$(rd_fill '{"roundModel": "opus", "dispatchModel": "opus", "workflowModels": {"round": "haiku", "dispatch": "sonnet"}}'); printf '%s|%s' "$(setting "$rd_w" roundModel)" "$(setting "$rd_w" dispatchModel)")"
eq "a project with no saved choice keeps both model lines empty" "|" "$(rd_w=$(rd_fill '{}'); printf '%s|%s' "$(setting "$rd_w" roundModel)" "$(setting "$rd_w" dispatchModel)")"
here="$root/scripts/drive"  # where the variable's reader is found, as plan.sh sets it
rd_var=$(cat "$root/tests/fixtures/workflow-line-claude.txt")  # the whole saved choice: coordinate on Sonnet (low), a small change on Opus (high)
rd_vard=$(cat "$root/tests/fixtures/workflow-line.txt")  # the recommended one: Hermes coordinates, so Haiku (low) is second; Haiku (medium) for a small change
rd_fillv() { workflow_models_fill "$(drive_settings "$1")" "$1" "$rd_var"; }
rd_models() { printf '%s|%s' "$(setting "$1" roundModel)" "$(setting "$1" dispatchModel)"; }
eq "the repository variable fills the model lines when the project's file has no choice" "sonnet|opus" "$(rd_models "$(rd_fillv '{}')")"
rd_eff() { printf '%s|%s' "$(setting "$1" roundEffort)" "$(setting "$1" dispatchEffort)"; }
eq "the variable's effort goes with the model it was chosen for" "low|high" "$(rd_eff "$(rd_fillv '{}')")"
eq "a Hermes first choice falls to the Claude second choice" "haiku|haiku" "$(rd_models "$(workflow_models_fill "$(drive_settings '{}')" '{}' "$rd_vard")")"
eq "and takes that choice's effort" "low|medium" "$(rd_eff "$(workflow_models_fill "$(drive_settings '{}')" '{}' "$rd_vard")")"
eq "no effort is set beside a model written by hand" "|" "$(rd_eff "$(rd_fillv '{"roundModel": "haiku", "dispatchModel": "haiku"}')")"
eq "no effort is set beside the file's own saved models" "|" "$(rd_eff "$(rd_fillv "$rd_wf")")"
eq "a variable that is not the saved shape changes nothing" "|" "$(rd_models "$(workflow_models_fill "$(drive_settings '{}')" '{}' '{"round":"sonnet","dispatch":"opus"}')")"
eq "a saved choice the list does not offer changes nothing" "|" "$(rd_models "$(workflow_models_fill "$(drive_settings '{}')" '{}' "$(printf '%s' "$rd_var" | sed 's/"sonnet"/"gpt-9"/')")")"
eq "the file's own saved choice wins over the variable" "haiku|sonnet" "$(rd_models "$(rd_fillv "$rd_wf")")"
eq "a roundModel written by hand is never overridden by the variable" "haiku|opus" "$(rd_models "$(rd_fillv '{"roundModel": "haiku"}')")"
eq "a dispatchModel written by hand is never overridden by the variable" "sonnet|haiku" "$(rd_models "$(rd_fillv '{"dispatchModel": "haiku"}')")"
eq "both written by hand: the variable changes nothing" "haiku|haiku" "$(rd_models "$(rd_fillv '{"roundModel": "haiku", "dispatchModel": "haiku"}')")"
eq "no variable and no file choice: both lines stay empty" "|" "$(rd_models "$(workflow_models_fill "$(drive_settings '{}')" '{}' '')")"
eq "the environment's own variable is read without a network call" "$rd_var" "$(SIPNSHIP_WORKFLOW_MODELS="$rd_var" workflow_models_variable)"
eq "the project's file is not touched: filling is text in, text out" "yes" "$(grep -q 'printf' "$root/scripts/drive/workflow-models-lib.sh" && ! grep -qE '> *\.claude|project-drive\.json *$|sed -i' "$root/scripts/drive/workflow-models-lib.sh" && echo yes)"
eq "the saved choice does not disturb the other round keys" "3" "$(setting "$(rd_fill "$rd_wf")" unitsPerRound)"
eq "a project's choices are read" "5|sonnet|3|07:00|echo 9.5|free disk (GB)|8" "$(for k in unitsPerRound dispatchModel setAsideAfterReds summaryAt healthCommand healthName healthAbove; do printf '%s|' "$(setting "$rd_set" $k)"; done | sed 's/|$//')"
eq "the template's example config names every round key" "yes" "$(t=$(cat "$root/templates/.claude/project-drive.json"); for k in unitsPerRound dispatchModel setAsideAfterReds summaryAt healthNote; do printf '%s' "$t" | grep -q "\"$k\"" || { echo "no $k"; exit; }; done; echo yes)"
eq "the skill documents every round key" "yes" "$(for k in unitsPerRound dispatchModel setAsideAfterReds summaryAt healthNote; do grep -q "\`$k\`" "$root/skills/project-drive/SKILL.md" || { echo "no $k"; exit; }; done; echo yes)"
eq "a quoted question is never read as a question to the owner" "1" "$(grep -c 'inside a quotation or blockquote.*never a question to them' "$root/workflows/board-digest.js")"
eq "free runners never set the number of agents, and the plan says what bounded the round" "0 1" "$(grep -c 'runners" -lt "$slots"' "$root/scripts/drive/plan.sh") $(grep -c 'sized_words' "$root/scripts/drive/plan.sh")"
eq "the plan's runner count is documented as a cap" "1" "$(grep -c 'an optional cap on how many agents work at once' "$root/skills/project-drive/SKILL.md")"
rd_units=$(printf 'unit\t15\tPhotos\t\tsrc/photos.ts\nunit\t12 14\tWater | Frost\tboth change src/schedule.ts\tsrc/schedule.ts\nunit\t16\tTint\t\tsrc/tint.ts\n')
eq "bundles rank before loose issues" "dispatch 12 14	Water | Frost	Why together: both change src/schedule.ts
dispatch 15	Photos
defer 1 unit(s): the limit of 2 agents a round is reached (#16)
stop: proposal ready for approval" "$(apply_units "$(printf 'dispatch 15\tPhotos\nstop: proposal ready for approval')" "$rd_units" 2)"
rd_listing=$(printf 'online\tfalse\nonline\ttrue\nonline\tfalse\nonline\tfalse\nonline\tfalse\noffline\tfalse\n')
eq "five runners online, one busy: three agents (one kept for the queue)" "3	5	4" "$(agent_runners "$rd_listing")"
eq "the config cap only lowers it" "2	5	4" "$(agent_runners "$rd_listing" 2)"
eq "a cap above the machines changes nothing" "3	5	4" "$(agent_runners "$rd_listing" 9)"
eq "one free runner still allows one agent" "1	2	1" "$(agent_runners "$(printf 'online\ttrue\nonline\tfalse\n')")"
eq "no runner free means no agent" "0	1	0" "$(agent_runners "$(printf 'online\ttrue\n')")"
eq "a listing with no runners says nothing, so the config decides" "" "$(agent_runners '')"
eq "the heading names the number and where it came from" "5 runners online, 4 free for agents" "$(agent_runners_say "$(agent_runners "$(printf 'online\tfalse\nonline\tfalse\nonline\tfalse\nonline\tfalse\nonline\tfalse\n')")")"
rd_sixteen=$(i=1; while [ $i -le 16 ]; do printf 'unit\t%d\tTask %d\t\tsrc/f%d.ts\n' $i $i $i; i=$((i + 1)); done)
rd_planned=$(apply_units "$(printf 'dispatch 1\tTask 1\nstop: proposal ready for approval')" "$rd_sixteen" 4)
eq "sixteen ready units with the limit at four propose four" "4" "$(printf '%s\n' "$rd_planned" | grep -c '^dispatch ')"
eq "the rest are deferred, naming the limit" "defer 12 unit(s): the limit of 4 agents a round is reached (#5, #6, #7, #8, #9, #10, #11, #12, #13, #14, #15, #16)" "$(printf '%s\n' "$rd_planned" | grep '^defer ')"

# The round the drive publishes says how it was sized and why a unit waits (#1257).
eq "each deferred unit becomes a hold with the reason" "hold: 5 | why: The limit of 4 agents a round is reached; it starts as soon as one finishes
hold: 6 7 | why: The limit of 4 agents a round is reached; it starts as soon as one finishes
hold: 8 | why: The limit of 4 agents a round is reached; it starts as soon as one finishes" "$(deferred_holds "$(printf 'dispatch 1\tWater the beds\ndefer 3 unit(s): the limit of 4 agents a round is reached (#5, #6 #7, #8)\nstop: proposal ready\n')")"
eq "no deferral, no hold lines" "" "$(deferred_holds "$(printf 'dispatch 1\tWater the beds\nstop: proposal ready\n')")"
eq "a deferral without its issues names none" "" "$(deferred_holds 'defer 2 ready issue(s): the limit on agents is reached this round')"
eq "the sized line carries the plan's words" "sized: 5 runners online, 4 free for agents" "$(sized_line '5 runners online, 4 free for agents')"
eq "no words, no sized line" "" "$(sized_line '')"
eq "an ask with one recommended choice may be marked without approval" "yes no no no" "$(mark_waiting_ok one) $(mark_waiting_ok none) $(mark_waiting_ok question) $(mark_waiting_ok many)"
eq "an Instructions ask may be marked without approval, an action-and-deferral one may not" "yes no" "$(mark_waiting_ok instructions) $(mark_waiting_ok actiondefer)"
eq "the plan prints its own sized line" "1" "$(grep -c '^sized_said=$(sized_words .*; echo "sized: $sized_said"' "$root/scripts/drive/plan.sh")"
eq "the skill says mark-waiting runs without approval, in the shape" "1 1" "$(grep -c 'Like .ask-owner., it runs without approval' "$root/skills/project-drive/SKILL.md") $(grep -c 'scripts/ci/ask-lib.sh. is' "$root/skills/project-drive/SKILL.md")"
# The plan holds mark-waiting to the ask rule before it proposes it.
. "$root/scripts/drive/ask-gate-lib.sh"
mw_extra=$(printf 'mark-waiting 21\tPlant labels (a question to the owner is open)\nmark-waiting 22\tWatering plan (a question to the owner is open)\nset-ready 23\tShade cloth (the owner answered)\n')
mw_out=$(mark_waiting_goals "$mw_extra" "$(printf '21\tone\n22\tunrecommended\n')")
eq "an ask in the shape is still proposed as mark-waiting" "mark-waiting 21	Plant labels (a question to the owner is open)" "$(printf '%s\n' "$mw_out" | sed -n 1p)"
eq "an ask with no recommended choice is proposed as ask-fix, with what to change" "ask-fix 22	Watering plan (not marked waiting: its ask gives choices and none is recommended. End the one you would pick with \"Recommended.\" and a short reason why, in the same comment)" "$(printf '%s\n' "$mw_out" | sed -n 2p)"
eq "other goals pass through" "set-ready 23	Shade cloth (the owner answered)" "$(printf '%s\n' "$mw_out" | sed -n 3p)"
eq "an issue with no verdict is not marked waiting" "ask-fix 24" "$(mark_waiting_goals "$(printf 'mark-waiting 24\tRoof drains (a question to the owner is open)\n')" '' | cut -c1-10)"
# A fix with tests, a change to the project's own scripts, a release and a regenerated file are never
# held, so an ask that only wears a held change's shape ("Should this change go into your project?") is
# never marked waiting for one that is not actually held (specs/022-asks, #3109): reproduced here from
# the incident's own facts, a script's own ask about a pull request the round's own read shows free.
mw_ht=$(printf '\t')
mw_demo_comment=$(held_ask 777 'Fix the queue drain message' 'https://github.com/owner/repo/pull/777')
mw_demo_gh() { gh() { printf '%s\n' "$mw_demo_comment"; }; }
eq "ask_verdicts_for reads the pull request a script's own held-ask names, from its mark" "41${mw_ht}one${mw_ht}should this change go into your project?|approve it|ask for changes${mw_ht}777" "$(mw_demo_gh; ask_verdicts_for "$(printf 'mark-waiting 41\tQueue drain message (a question to the owner is open)\n')")"
mw_held_extra=$(printf 'mark-waiting 51\tQueue drain message (a question to the owner is open)\n')
mw_held_verdicts=$(printf '51\tone\tsig\t777\n')
mw_pulls_free=$(printf '777\tno\tCloses #51\n')
eq "a held-ask naming a pull request the round reads as free is ask-fix, not mark-waiting" "ask-fix 51	Queue drain message (not marked waiting: its ask says a change is held for your read, but pull request #777 is not held: a fix with tests, a change to the project's own scripts, a release and a regenerated file are never held, and the drive never asks whether work already asked for should go in. Close the issue with one comment saying what was built; wait on the builder only for a new or amended design, a change to prices, policy or what is asked of users, or a step only they can do)" "$(mark_waiting_goals "$mw_held_extra" "$mw_held_verdicts" "$mw_pulls_free")"
mw_pulls_held=$(printf '777\tyes\tCloses #51\n')
eq "the same ask stands once the pull request it names really is held" "mark-waiting 51	Queue drain message (a question to the owner is open)" "$(mark_waiting_goals "$mw_held_extra" "$mw_held_verdicts" "$mw_pulls_held")"
eq "an ask with no pull request named (an ordinary decision) is unaffected by the held check" "mark-waiting 21	Plant labels (a question to the owner is open)" "$(mark_waiting_goals "$mw_extra" "$(printf '21\tone\n22\tunrecommended\n')" "$mw_pulls_free" | sed -n 1p)"
eq "plan.sh gives the ask gate the round's own pull requests, so a stale hold is never trusted blind" "1" "$(grep -c 'mark_waiting_goals "\$extra" "\$(ask_verdicts_for "\$extra")" "\$pull_links"' "$root/scripts/drive/plan.sh")"
# The same words, written once, posted as the ask on two issues: neither is proposed as mark-waiting, whatever its own shape read as (#1752).
dp_verdicts=$(printf '25\tone\tis the mote done|done, close both|keep it open\n26\tone\tis the mote done|done, close both|keep it open\n27\tone\tsomething else entirely|yes|no\n')
eq "two issues whose ask signed the same are both named" "25 26" "$(duplicate_ask_issues "$dp_verdicts" | sed 's/ $//')"
eq "an issue with no match, or none to compare, names none" "" "$(duplicate_ask_issues "$(printf '28\tone\tnone\n29\tone\t\n')")"
dp_extra=$(printf 'mark-waiting 25\tRoof drains (a question to the owner is open)\nmark-waiting 27\tShade cloth (a question to the owner is open)\n')
dp_out=$(mark_waiting_goals "$dp_extra" "$dp_verdicts")
eq "the duplicated issue is ask-fix, naming its own number, though its shape alone read as one" "ask-fix 25	Roof drains (not marked waiting: the same words were written once as the ask and posted on more than one issue, so none of them says what to look at for issue #25 on its own. Write this issue its own question, naming only its own work, with its own choices and one recommendation; the other issue keeps its own)" "$(printf '%s\n' "$dp_out" | sed -n 1p)"
eq "an issue whose ask signed apart from the others is unaffected by the duplicate check" "mark-waiting 27	Shade cloth (a question to the owner is open)" "$(printf '%s\n' "$dp_out" | sed -n 2p)"
# An issue put to the owner is not also offered to an agent.
ow_round=$(printf 'dispatch 31\tWatering plan\ndispatch 32 33\tSeed list\nstop: proposal ready for approval\n')
ow_extra=$(printf 'ask-fix 31\tWatering plan (not marked waiting: no ask)\nmark-waiting 33\tSeed list (a question to the owner is open)\n')
eq "an issue with ask-fix or mark-waiting leaves the dispatch lines, with a hold saying why" "dispatch 32	Seed list
hold 31	Watering plan	Waits on your answer; not offered to an agent while it is open
hold 33		Waits on your answer; not offered to an agent while it is open
stop: proposal ready for approval" "$(owner_waiting_holds "$ow_round" "$ow_extra")"
eq "a dispatch with no issue left goes, and goals unrelated to the owner's issues stay" "merge 9
hold 31	Watering plan	Waits on your answer; not offered to an agent while it is open" "$(owner_waiting_holds "$(printf 'merge 9\ndispatch 31\tWatering plan\n')" 'ask-fix 31	x')"
eq "with nothing put to the owner the round is unchanged" "$ow_round" "$(owner_waiting_holds "$ow_round" 'drain 5')"
eq "plan.sh keeps an issue it asks the owner about out of its dispatches" "1" "$(grep -c 'add_owner_goals "\$round" "\$extra"' "$root/scripts/drive/plan.sh")"
eq "plan.sh checks the ask before it proposes mark-waiting" "1" "$(grep -c 'mark_waiting_goals "\$extra"' "$root/scripts/drive/plan.sh")"
eq "plugin and CI issues go in one bundle, even with no file in common" "unit	31 32	Hook fix | Queue fix	both are plugin or CI work, which shares one test suite	plugin/hooks/a.sh,scripts/ci/b.sh" "$(plan_units "$(printf '31\tHook fix\tplugin/hooks/a.sh\n32\tQueue fix\tscripts/ci/b.sh\n')" "" | sed -n 1p)"
eq "plugin work waits on a running plugin unit" "hold	33	Brief fix	After: Hook fix [tooling]" "$(plan_units "$(printf '33\tBrief fix\tplugin/brief.sh\n')" "$(printf 'Hook fix\tplugin/hooks/a.sh\n')")"
rd_snap=$(printf 'pr\t51\tBeds page\tgreen\tmergeable\tapp\npr\t52\tFrost alert\tpending\tmergeable\tapp\npr\t53\tSeed list\tred\tmergeable\tapp\npr\t54\tWatering copy\tgreen\tmergeable\tapp\nissue\t9\tReady thing\tready\tno\n')
rd_rest=$(printf '51\tclean\t0\tno\n52\tdirty\t0\tno\n53\tunstable\t2\tno\n54\tdirty\t0\tyes\n')
rd_over=$(overlay_rest "$rd_snap" "$rd_rest")
eq "REST's mergeable_state: dirty conflicts, and reds, holds, busy and pending are added" "pr	52	Frost alert	pending	conflicting	app	0	no	no	no	none
pr	54	Watering copy	green	conflicting	app	0	yes	no	no	none" "$(printf '%s\n' "$rd_over" | grep -E '^pr	5[24]	')"
eq "a head commit under 30 minutes old is someone at work" "yes" "$(recently_touched 10000 '' 11000 30)"
eq "a comment under 30 minutes old is not someone at work (the plan passes none)" "yes" "$(recently_touched 1000 10500 11000 30)"
eq "both older is nobody" "no" "$(recently_touched 1000 2000 11000 30)"
eq "no times is nobody" "no" "$(recently_touched '' '' 11000 30)"
rd_busy=$(overlay_rest "$rd_snap" "$(printf '52\tdirty\t0\tno\tyes\n53\tunstable\t1\tno\tyes\n')")
eq "a busy pull request gets no agent: neither merge-main nor fix-pr, only a busy line" "0 2 busy 52	Frost alert	its last push is recent (a red change waits 10 minutes from its last push, a conflicting one 30); someone is on it" "$(p=$(propose_round "$rd_busy" 2 4 2); printf '%s ' "$(printf '%s\n' "$p" | grep -cE '^(merge-main|fix-pr) 5[23]')"; printf '%s ' "$(printf '%s\n' "$p" | grep -c '^busy 5[23]')"; printf '%s\n' "$p" | grep '^busy 52')"
eq "a busy line is not numbered" "busy 52	Frost alert" "$(number_proposal "$(printf 'busy 52\tFrost alert')")"
eq "red too often is set aside once its newest commit is neither new nor waiting on checks" "set-aside 53	Seed list	(red 2 times)" "$(propose_round "$(overlay_rest "$rd_snap" "$(printf '53\tunstable\t2\tno\tno\tno\n')")" 2 4 2 | grep '53')"
eq "red twice before, but a head commit under 30 minutes old: busy, not set aside" "busy 53	Seed list	its last push is recent (a red change waits 10 minutes from its last push, a conflicting one 30); someone is on it" "$(propose_round "$(overlay_rest "$rd_snap" "$(printf '53\tunstable\t2\tno\tyes\tno\n')")" 2 4 2 | grep '53')"
eq "red twice before, a pending head commit: no set-aside, and no fix, only a busy line saying why" "busy 53	Seed list	its newest commit is still waiting on its checks" "$(propose_round "$(overlay_rest "$rd_snap" "$(printf '53\tunstable\t2\tno\tno\tyes\n')")" 2 4 2 | grep '53')"
# The words on a red change's line: the last push and the reds a set-aside counted (#1645, #1621).
. "$root/scripts/drive/round-words-lib.sh"
eq "the reds a set-aside counted are named by commit, one each, with the ones main caused left out" "red on commits aaaaaaa, bbbbbbb; 1 red from main left out" "$(reds_words "$(printf 'aaaaaaaaaaaa\nbbbbbbbbbbbb\naaaaaaaaaaaa\n')" 1)"
eq "one red names one commit" "red on commit ccccccc" "$(reds_words ccccccccccc 0)"
eq "no commit, no words" "" "$(reds_words '' 0)"
eq "an epoch becomes a clock time and a bad one nothing" "1 0" "$(clock_of 1700000000 | grep -Ec '^[0-9]{1,2}:[0-9]{2} (AM|PM)$') $(clock_of abc | grep -c .)"
rd_words=$(overlay_rest "$rd_snap" "$(printf '53\tunstable\t3\tno\tno\tno\tnone\t11:13 AM\t11:23 AM\tred on commits aaaaaaa, bbbbbbb, ccccccc\n')")
eq "the overlay carries the push time, when an agent goes and the reds counted" "11:13 AM	11:23 AM	red on commits aaaaaaa, bbbbbbb, ccccccc" "$(printf '%s\n' "$rd_words" | awk -F'\t' '$2 == 53 { print $12 "\t" $13 "\t" $14 }')"
eq "the set-aside line says which reds it counted" "set-aside 53	Seed list	(red 3 times: red on commits aaaaaaa, bbbbbbb, ccccccc)" "$(propose_round "$rd_words" 2 4 2 | grep '^set-aside')"
# A fix-pr line, not set aside yet, carries the same reds words (#3186), so the brief can hand the
# agent the change's state rather than sending it to discover it again.
eq "the fix-pr line says which commit it is red on too" "fix-pr 53	Seed list	red on commits aaaaaaa, bbbbbbb, ccccccc" "$(propose_round "$rd_words" 2 4 0 | grep '^fix-pr')"
eq "a red pull request with no reds words keeps the plain fix-pr line" "fix-pr 53	Seed list" "$(propose_round "$rd_over" 2 4 0 | grep '^fix-pr')"
eq "the skill tells fix-pr to hand its brief the change's own state, not send the agent to re-read it" "1 1" "$(grep -c 'The reds a fix-pr line names too (#3186)' "$root/scripts/drive/drive-lib.sh") $(grep -c 'which commit it is red on (reds_words, .round-words-lib.sh.): put that' "$root/skills/project-drive/SKILL.md")"
rd_wait=$(overlay_rest "$rd_snap" "$(printf '53\tunstable\t1\tno\tyes\tno\tnone\t11:13 AM\t11:23 AM\tred on commit aaaaaaa\n')")
eq "a waiting red change says the last push and when an agent goes" "busy 53	Seed list	its last push was at 11:13 AM, so an agent goes at 11:23 AM if nobody is on it (a red change waits 10 minutes from its last push, a conflicting one 30)" "$(propose_round "$rd_wait" 2 4 2 | grep '^busy 53')"
# board_load returns, so a project with no State field falls to the label (#1651).
eq "board_load returns 1 when the project has no State field, and the caller carries on" "returned 1 carried-on" "$(sh -c 'gh() { case "$*" in *"project view"*) echo PVT_1 ;; esac; }; . "$0"; if board_load 1 maya 2>/dev/null; then echo loaded; else echo "returned $? carried-on"; fi' "$root/templates/scripts/board-lib.sh")"
eq "the board library no longer exits from board_load" "0" "$(sed -n '/^board_load()/,/^}/p' "$root/templates/scripts/board-lib.sh" | grep -c 'exit ')"
# Checks without a Checks permission (#1629).
. "$root/hooks/scripts/board-checks-lib.sh"
eq "a token refusal is named, a rate limit is not" "yes no" "$(token_refusal 'gh: Resource not accessible by personal access token (x)') $(token_refusal 'secondary rate limit')"
eq "a rollup from runs: a failure wins" "FAILURE" "$(rollup_of "$(printf 'completed\tsuccess\nin_progress\t\ncompleted\tfailure\n')")"
eq "a rollup from runs: one still running is pending" "PENDING" "$(rollup_of "$(printf 'completed\tsuccess\nqueued\t\n')")"
eq "a rollup from runs: all done is success, none is none" "SUCCESS NONE" "$(rollup_of "$(printf 'completed\tsuccess\ncompleted\tskipped\n')") $(rollup_of '')"
eq "commit statuses read as runs" "in_progress	
completed	success
completed	failure" "$(status_lines "$(printf 'pending\nsuccess\nerror\n')")"
bc_gh() { gh() { case "$*" in *check-runs*) return 1 ;; *actions/runs*) printf 'completed\tsuccess\ncompleted\tfailure\n' ;; *status*) printf 'pending\n' ;; esac; }; }
eq "check runs refused: the commit's checks come from the Actions runs and its statuses" "completed	success
completed	failure
in_progress	" "$(bc_gh; head_check_lines abc123)"
eq "a board read with the rollup refused still carries every pull request, its state from the runs" "pr	7	Beds page	FAILURE	MERGEABLE	b	a.sh	t
issue	9	Ready thing	state:ready	t	x" "$(bc_gh; pr_rollups "$(printf 'pr\t7\tBeds page\tabc123\tMERGEABLE\tb\ta.sh\tt\nissue\t9\tReady thing\tstate:ready\tt\tx\n')")"
eq "the plan names the refusal and the board falls back without failing" "2" "$(grep -c "can't read check results" "$root/hooks/scripts/board-now.sh" "$root/scripts/drive/plan.sh" | awk -F: '$2 > 0' | wc -l | tr -d ' ')"
# The installed plugin behind the latest release (#1626).
. "$root/hooks/scripts/session-brief-versions.sh"
eq "a copy twelve releases behind says so, with both versions and how to update" "plugin: this drive runs 0.43.5, and 0.43.17 is released (12 releases behind). Faults fixed in a release come back in the plan until the installed copy is updated. Every drive tick updates it itself, first thing and by script (sh plugin/scripts/release/update-if-behind.sh), and says in its report on the drive issue which release it moved to; the new scripts apply from its next start." "$(plugin_behind_note 0.43.5 0.43.17)"
eq "a current copy says nothing" "" "$(plugin_behind_note 0.43.17 0.43.17)$(plugin_behind_note 0.43.17 '')"
eq "a copy a minor behind names no count" "plugin: this drive runs 0.42.9, and 0.43.1 is released. Faults fixed in a release come back in the plan until the installed copy is updated. Every drive tick updates it itself, first thing and by script (sh plugin/scripts/release/update-if-behind.sh), and says in its report on the drive issue which release it moved to; the new scripts apply from its next start." "$(plugin_behind_note 0.42.9 0.43.1)"
eq "the drive skill has the wake check update the installed copy itself, by script, and report the release" "1 1" "$(grep -c 'the wake check does it before anything else' "$root/skills/project-drive/SKILL.md") $(grep -c 'update-if-behind.sh' "$root/scripts/drive/wake-check.sh")"
eq "plan.sh prints the behind line from one release read, before the proposal's own line" "1 1" "$(grep -c '^\[ "\$fast" = yes \] || plugin_note' "$root/scripts/drive/plan.sh") $(awk '/plugin_note  #/ { a = NR } /^echo "proposal for/ { b = NR } END { print (a && b && a < b) ? 1 : 0 }' "$root/scripts/drive/plan.sh")"
eq "a goal naming the drive or audit issue is dropped, whatever it asks" "ask-owner 9	Water schedule row" "$(drop_standing_goals "$(printf 'ask-owner 5\tDrive\nmark-waiting 6\tAudit\nunasked 5\tDrive\nask-fix 5\tDrive\nask-owner 9\tWater schedule row')" "$(printf 'issue\t5\tDrive\tdrive,state:ready\nissue\t6\tAudit\taudit,state:ready\nissue\t9\tWater schedule row\tstate:ready\n')")"
eq "plan.sh drops goals for the standing issues before it proposes" "1" "$(grep -c 'extra=$(drop_standing_goals' "$root/scripts/drive/plan.sh")"
eq "a pending head commit is read from its check runs: any not completed" "yes no" "$(checks_pending "$(printf 'completed\tfailure\nqueued\t\n')") $(checks_pending "$(printf 'completed\tfailure\ncompleted\tsuccess\n')")"
eq "plan.sh reads the head commit's check runs before it proposes set-aside" "1" "$(grep -c 'p_pend=\${p_say#\* }' "$root/scripts/drive/pr-read-lib.sh")"
rd_held_green=$(printf 'pr\t61\tSeed list\tgreen\tmergeable\tapp\t0\tyes\tno\tno\npr\t62\tBed map\tgreen\tmergeable\tapp\t0\tyes\tno\tno\npr\t63\tFrost alert\tgreen\tmergeable\tapp\t0\tyes\tno\tno\nqueue\tnone\n')
eq "green pull requests that are all held for the owner propose no merge and no drain" "stop: nothing to propose" "$(propose_round "$rd_held_green" 2 4 2)"
eq "a held green one is left out and the rest still lands" "merge 64" "$(propose_round "$(printf '%s\npr\t64\tWatering copy\tgreen\tmergeable\tapp\t0\tno\tno\tno\n' "$rd_held_green")" 2 4 2 | grep '^merge')"
eq "plan.sh leaves held green pull requests out of its drain" "1" "$(grep -c 'green" && $5 == "mergeable" && $8 != "yes" { print \$2 }' "$root/scripts/drive/plan.sh")"
eq "the skill says a busy pull request gets no agent" "yes" "$(grep -q 'busy N TITLE' "$root/skills/project-drive/SKILL.md" && echo yes)"
eq "a pull request that conflicts with main is brought up to date; a held one waits" "1 0" "$(p=$(propose_round "$rd_over" 2 4 2); printf '%s ' "$(printf '%s\n' "$p" | grep -c '^merge-main 52	Frost alert$')"; printf '%s\n' "$p" | grep -c 'merge-main 54')"
eq "red twice is set aside, not fixed again" "set-aside 53	Seed list	(red 2 times)" "$(propose_round "$rd_over" 2 4 2 | grep '53')"
eq "under the limit it is fixed" "fix-pr 53	Seed list" "$(propose_round "$rd_over" 2 4 3 | grep '53')"
eq "a limit of 0 never sets aside" "fix-pr 53	Seed list" "$(propose_round "$rd_over" 2 4 0 | grep '53')"
rd_pf=$(printf 'aaa\t1000\tplugin tests\nbbb\t2000\tplugin tests\n')
rd_mc=$(printf '900\tplugin tests\tfailure\n1500\tplugin tests\tfailure\n2500\tplugin tests\tsuccess\n')
eq "reds whose check was failing on main at the time are main's, not the pull request's" "aaa
bbb" "$(main_reds "$rd_pf" "$(printf '900\tplugin tests\tfailure\n')")"
eq "a red after main went green is the pull request's own" "aaa
bbb" "$(main_reds "$(printf '%s\neee\t3000\tplugin tests\n' "$rd_pf")" "$rd_mc")"
eq "a red with a check main passed is its own, and one with no named check never main's" "" "$(main_reds "$(printf 'ccc\t1000\tapp build\n')" "$(printf '900\tapp build\tsuccess\n')")$(main_reds '' "$rd_mc")"
eq "a commit failing two checks is main's only when both failed on main" "" "$(main_reds "$(printf 'ddd\t1000\tplugin tests\nddd\t1000\tapp build\n')" "$(printf '900\tplugin tests\tfailure\n')")"
eq "main is right again when its newest result for each failed check is not a failure" "yes no" "$(main_now_green "$rd_pf" "$rd_mc") $(main_now_green "$rd_pf" "$(printf '900\tplugin tests\tfailure\n')")"
rd_mred=$(overlay_rest "$rd_snap" "$(printf '53\tunstable\t0\tno\tno\tno\tfixed\n')")
eq "reds from main that main has since put right: merge-main, never set-aside or fix-pr" "merge-main 53	Seed list" "$(propose_round "$rd_mred" 2 4 2 | grep '53')"
eq "the same pull request touched in the last 30 minutes is busy" "busy 53	Seed list	its last push is recent (a red change waits 10 minutes from its last push, a conflicting one 30); someone is on it" "$(propose_round "$(overlay_rest "$rd_snap" "$(printf '53\tunstable\t0\tno\tyes\tno\tfixed\n')")" 2 4 2 | grep '53')"
eq "reds from main while main is still red: a busy line, no fix and no set-aside" "busy 53	Seed list	its reds came from a test broken on main, which is not put right yet; it needs main merged in once it is" "$(propose_round "$(overlay_rest "$rd_snap" "$(printf '53\tunstable\t0\tno\tno\tno\twaiting\n')")" 2 4 2 | grep '53')"
eq "plan.sh discounts reds main caused before it proposes set-aside" "1 1" "$(grep -c 'main_reds "\$p_fails"' "$root/scripts/drive/pr-read-lib.sh") $(grep -c 'main_finished_checks' "$root/scripts/drive/pr-read-lib.sh")"
eq "a re-run of one commit counts once" "2" "$(red_count "$(printf 'aaa\naaa\nbbb\n')")"
eq "a hold label holds" "yes" "$(held_by 'bug,queue:hold' '')"
eq "a Queue: hold line holds" "yes" "$(held_by 'bug' 'Queue: hold')"
eq "nothing else holds" "no" "$(held_by 'bug,holding-pattern' 'We hold the line')"
# A design is held when it opens, by the queue's own rule (#3265).
. "$root/templates/scripts/ci/queue/held.sh"
dh_nl='
'
eq "a change of only a spec and boards is a design held for the owner's read" "it is a design and builds nothing" "$(design_change_why "specs/022-asks/spec.md${dh_nl}design/mocks/asks/board-1.html${dh_nl}status/stubs/asks.md" '')"
eq "a spec whose added lines open an Open decisions section is a design, even beside code" "its spec carries an open decision" "$(design_change_why "specs/022-asks/spec.md${dh_nl}packages/core/src/a.ts" '+## Open decisions')"
eq "a change that builds something, with no open decision, is not a design" "" "$(design_change_why "specs/022-asks/spec.md${dh_nl}packages/core/src/a.ts" '+Some words')"
eq "a change of docs alone is not a design" "" "$(design_change_why 'docs/decisions/one.md' '')"
dh_dir=$(mktemp -d); mkdir -p "$dh_dir/bin"
cat > "$dh_dir/bin/gh" <<'DHEOF'
#!/bin/sh
case "$*" in
  *"pulls?state=open"*) printf '71\n' ;;
  *"pulls/71/files"*) printf 'specs/022-asks/spec.md\n\036\n+## Open decisions\n' ;;
  *"pulls/71/commits"*) [ -f "$DH_LOG.commits" ] && cat "$DH_LOG.commits" ;;
  *"pulls/71"*) printf 'Closes #301\nLeftover: #302\n' ;;
  *"issues/71/comments"*) [ -f "$DH_LOG.marked" ] && cat "$DH_LOG.marked" ;;
  *"commits/c1"*) printf 'packages/core/src/a.ts\nspecs/009-queue-requests/spec.md\n' ;;
  *"commits/c2"*) printf 'packages/core/src/a.ts\n' ;;
esac
DHEOF
dh_run() { DH_LOG="$dh_dir/log" PATH="$dh_dir/bin:$PATH" sh -c '. "$1"; . "$2"; gh_write() { printf "%s\n" "$*" >> "$DH_LOG"; }; say() { :; }; settle_held() { printf "settled %s\n" "$1" >> "$DH_LOG"; }; queue_note_post() { gh_write api -X POST "repos/{owner}/{repo}/issues/$1/comments" -f body="$2"; }; hold_designs' sh "$root/templates/scripts/ci/queue/held.sh" "$root/templates/scripts/ci/waiting-hold-lib.sh"; }
chmod +x "$dh_dir/bin/gh"; : > "$dh_dir/log"; dh_run
eq "the queue holds a design when it opens: label, a note, and its issue set to waiting" "1 1 1" "$(grep -c 'issues/71/labels.*queue:hold' "$dh_dir/log") $(grep -c 'issues/71/comments.*Held for you to read' "$dh_dir/log") $(grep -c 'settled 71' "$dh_dir/log")"
eq "the build filed as its leftover is held with a note that it waits on the read" "1" "$(grep -c 'issues/302/comments.*Held because this build waits on the read of its design' "$dh_dir/log")"
# An approval is kept (#3543). The mock's comment list is "TIME<TAB>kind" lines; commits are "sha" lines.
tab=$(printf '\t')
: > "$dh_dir/log"; printf '2026-12-01T21:00:00Z%sheld\n' "$tab" > "$dh_dir/log.marked"; dh_run
eq "a design already held once, then approved, is never held again" "0" "$(grep -c . "$dh_dir/log")"
: > "$dh_dir/log"; printf '2026-12-01T21:00:00Z%sheld\n2026-12-01T21:19:00Z%sapproved\n' "$tab" "$tab" > "$dh_dir/log.marked"; dh_run
eq "approve, then a drain: still not held" "0" "$(grep -c . "$dh_dir/log")"
: > "$dh_dir/log"; : > "$dh_dir/log.commits"; dh_run; printf 'c2\n' > "$dh_dir/log.commits"; : > "$dh_dir/log"; dh_run
eq "approve, then main brought in or code changed: still not held" "0" "$(grep -c . "$dh_dir/log")"
: > "$dh_dir/log"; printf 'c1\n' > "$dh_dir/log.commits"; dh_run
eq "approve, then the design changes: held again, naming what changed" "1 1" "$(grep -c 'issues/71/labels.*queue:hold' "$dh_dir/log") $(grep -c 'Held again for your read: this changed since you approved it: specs/009-queue-requests/spec.md' "$dh_dir/log")"
: > "$dh_dir/log"; rm -f "$dh_dir/log.marked" "$dh_dir/log.commits"
eq "the drain reads holds only after holding designs" "1" "$(grep -A1 'reading holds' "$root/templates/scripts/ci/queue/held.sh" | grep -c '^  hold_designs$')"
# A build held for its design is freed by itself when the design lands (#4060), read from the design itself, never from the older note.
mkdir -p "$dh_dir/fbin"
cat > "$dh_dir/fbin/gh" <<'FBEOF'
#!/bin/sh
case "$*" in
  *"issues?state=open"*) printf '302\n' ;;
  *"issues/302/comments"*) printf 'Held because this build waits on the read of its design (pull request #71). It starts once the design is approved.\n'; [ -f "$FB_LOG.said" ] && printf '<!-- sipnship-design-free-71 -->\n' ;;
  *"pulls/71"*) printf '%s\n' "${FB_STATE:-open}" ;;
esac
FBEOF
chmod +x "$dh_dir/fbin/gh"
fb_run() { : > "$dh_dir/flog"; FB_STATE=$1 FB_LOG="$dh_dir/flog" PATH="$dh_dir/fbin:$PATH" sh -c '. "$1"; queue_note_post() { printf "%s|%s\n" "$1" "$2" >> "$FB_LOG"; }; free_design_builds' sh "$root/templates/scripts/ci/queue/held.sh"; }
fb_run open; eq "a build whose design is still open stays held: no line" "0" "$(grep -c . "$dh_dir/flog")"
fb_run merged; eq "the design landed: the build's issue gets one plain line that it is free" "1 1" "$(grep -c '^302|No longer held: its design (pull request #71) has landed, so this build can start now' "$dh_dir/flog") $(grep -c "^302|" "$dh_dir/flog")"
: > "$dh_dir/flog.said"; fb_run merged; eq "said once: a second drain adds nothing" "0" "$(grep -c . "$dh_dir/flog")"
mv "$dh_dir/flog.said" "$dh_dir/flog.said.aside"
fb_run closed; eq "the design closed without landing: the line says the build needs a look" "1" "$(grep -c 'was closed without landing, so this build no longer has a design to wait for and needs a look' "$dh_dir/flog")"
eq "the drain frees design builds right after holding designs" "1" "$(grep -A2 'reading holds' "$root/templates/scripts/ci/queue/held.sh" | grep -c '^  free_design_builds$')"
eq "green minutes: since the branch's newest finished run" "20" "$(green_minutes "$(printf 'completed\t0\t1000\tci.yml\tpull_request\tbeds\ncompleted\t0\t1300\tci.yml\tpull_request\tbeds\ncompleted\t0\t2000\tci.yml\tpull_request\tother\n')" beds 2500)"
rd_round=$(printf 'merge-batch 41 42 45\nfix-pr 47\tBroken\nstop: proposal ready for approval\n')
eq "green work under 15 minutes: the queue lands it" "landing 41 42 45: green; the queue lands them, and a drain is proposed if they sit 15 minutes" "$(landing_goals "$rd_round" "$(printf '41\t3\n42\t9\n')" 15 | grep '^landing')"
eq "green work sat 15 minutes: one drain" "drain 41 42 45	(green for 16 minutes; one drain lands them)" "$(landing_goals "$rd_round" "$(printf '41\t16\n42\t9\n')" 15 | grep '^drain')"
eq "a running batch lands them: no drain, even when green over 15 minutes" "landing 41 42 45: a queue batch (pull request 1400) is already landing them; no drain is proposed" "$(landing_goals "$rd_round" "$(printf '41\t40\n42\t9\n')" 15 1400 | grep '^landing')"
eq "a running batch: no drain line at all" "" "$(landing_goals "$rd_round" "$(printf '41\t40\n')" 15 1400 | grep '^drain')"
# Members of an open batch are landing, held ones are never counted, and the minutes run from when the queue last had nothing in flight.
ld_ages=$(printf '41\t40\n42\t40\n45\t40\n')
eq "a member of the open batch is landing, never in a drain" "landing 41 42: members of the queue batch already landing; no drain is proposed
drain 45	(green for 40 minutes; one drain lands them)" "$(landing_goals "$rd_round" "$ld_ages" 15 '' '41 42' '' | grep '^landing\|^drain')"
eq "a held pull request is neither landing nor in a drain" "drain 41 42	(green for 40 minutes; one drain lands them)" "$(landing_goals "$rd_round" "$ld_ages" 15 '' '' '45' | grep '^drain')"
eq "a queue that finished five minutes ago has not left green work waiting fifteen" "landing 41 42 45: green; the queue lands them, and a drain is proposed if they sit 15 minutes" "$(landing_goals "$rd_round" "$ld_ages" 15 '' '' '' 5 | grep '^landing')"
eq "a queue idle for twenty minutes proposes the drain" "drain 41 42 45	(green for 20 minutes; one drain lands them)" "$(landing_goals "$rd_round" "$ld_ages" 15 '' '' '' 20 | grep '^drain')"
eq "a batch's members are read from its body" "1531 1532 1536" "$(batch_members "$(printf 'One integration run for the pull requests below.\n\n- #1536 b\n- #1531 a\n- #1532 c, and #1531 again\n')")"
ld_runs=$(printf 'completed\t1000\t4000\t.github/workflows/queue-drain.yml\tschedule\tmain\ncompleted\t1000\t9000\t.github/workflows/ci.yml\tpush\tmain\n')
eq "the queue's idle time counts from its last drain run ending" "50" "$(queue_idle_minutes "$ld_runs" 7000)"
ld_busy=$(printf '%s
in_progress	6000	6000	.github/workflows/queue-drain.yml	schedule	main
' "$ld_runs")
eq "a drain run still going is no idle time" "0" "$(queue_idle_minutes "$ld_busy" 7000)"
eq "plan.sh hands landing_goals the batch's members, the held ones and the idle time" "1" "$(grep -c 'plan_landing "\$round" "\$ages" "\$batch_pr" "\$snapshot" "\$runs"' "$root/scripts/drive/plan.sh")"
eq "only landing left: work is in flight" "landing 41: green; the queue lands them, and a drain is proposed if they sit 15 minutes
stop: work is in flight; nothing to propose until it lands" "$(landing_goals "$(printf 'merge 41\nstop: proposal ready for approval\n')" "$(printf '41\t2\n')" 15)"
eq "a landing line is not numbered" "landing 41: green" "$(number_proposal 'landing 41: green')"
eq "summary due at its time" "yes" "$(summary_due 07:05 07:00 no)"
eq "not before it" "no" "$(summary_due 06:59 07:00 no)"
eq "not twice a day" "no" "$(summary_due 09:00 07:00 yes)"
eq "no time set, no summary" "no" "$(summary_due 09:00 '' no)"
eq "the health note recommends, never pauses" "health: free disk (GB) is 9.5, over 8; a restart is recommended, and work goes on" "$(health_line 'free disk (GB)' 9.5 8)"
eq "under the line it is fine" "health: free disk (GB) is 3, fine" "$(health_line 'free disk (GB)' 3 8)"
eq "a figure it cannot read still lets work go on" "health: free disk (GB) could not be read; work goes on" "$(health_line 'free disk (GB)' 'error' 8)"
eq "comment pages: the newest two" "4 5" "$(comment_pages 431)"
eq "comment pages: one page" "1" "$(comment_pages 12)"
rd_comments=$(printf '2026-11-01T10:00:00Z\tmaya-drive\tRound started.\\n<!-- sipnship-proposal {"status":"started","units":[{"issues":[214,226],"areas":[]},{"issues":[223],"areas":[],"pr":531}],"held":[{"issues":[212],"waitsOn":[214],"areas":[]}]} -->\n2026-11-01T10:05:00Z\tmaya-drive\tProposed next round.\\n<!-- sipnship-proposal {"units":[{"issues":[240],"areas":[]}],"held":[]} -->\n')
eq "the running round is the latest started one's issues still in progress" "226 223" "$(running_round "$rd_comments" "$(printf '226\n223\n212\n240\n')")"
eq "a landed round is not running" "" "$(running_round "$rd_comments" "$(printf '212\n240\n')")"
eq "while a round runs, its next round's dispatches wait and the rest goes ahead" "merge 41
held: 1 dispatch goal(s) wait for the running round (#226, #223) to land" "$(hold_dispatch "$(printf 'merge 41\ndispatch 240\tSeed packets\n')" '226 223')"
eq "a Start this round request names who pressed it" "maya" "$(start_request 'Queue request: start-round by maya')"
eq "the button's form with #0 is the same" "maya" "$(start_request 'Queue request: start-round #0 by maya')"
eq "anything else is not a start" "" "$(start_request 'please start-round by maya')"
# The Work tab's requests the drive owes (work-requests.sh).
wq_t=$(printf '\t')
wq_c="2026-11-05T08:00:00Z${wq_t}sipnship[bot]${wq_t}Queue request: start-next #214 by maya
2026-11-05T08:01:00Z${wq_t}sipnship[bot]${wq_t}Queue request: hold-agent #223 by maya: the seed list changed
2026-11-05T08:02:00Z${wq_t}maya${wq_t}Queue request: start-next #231 by maya
2026-11-05T08:03:00Z${wq_t}tom${wq_t}Queue request: start-next #232 by maya
2026-11-05T08:04:00Z${wq_t}maya${wq_t}could we Queue request: start-next #233 by maya"
eq "the drive owes each request in the form, left by the App or by the person it names" "start-next 214 by maya
hold-agent 223 by maya
start-next 231 by maya" "$(work_requests "$wq_c" 2026-11-04T08:00:00Z 2026-11-05T07:00:00Z)"
eq "an answer spends one, the rest stay owed" "hold-agent 223 by maya
start-next 231 by maya" "$(work_requests "$wq_c
2026-11-05T08:05:00Z${wq_t}maya${wq_t}Queue answer: start-next #214: started-next" 2026-11-04T08:00:00Z 2026-11-05T07:00:00Z)"
eq "a request asked again after its answer is owed again" "start-next 214 by maya" "$(work_requests "2026-11-05T08:00:00Z${wq_t}maya${wq_t}Queue request: start-next #214 by maya
2026-11-05T08:01:00Z${wq_t}maya${wq_t}Queue answer: start-next #214: started-next
2026-11-05T08:02:00Z${wq_t}maya${wq_t}Queue request: start-next #214 by maya" 2026-11-04T08:00:00Z 2026-11-05T07:00:00Z)"
eq "one past its window has already been told it did not happen" "start-next 214 by maya
start-next 231 by maya" "$(work_requests "$wq_c" 2026-11-04T08:00:00Z 2026-11-05T08:30:00Z)"
# "Send an agent" on a stalled row (#1897): the same road as "Hold it for me", an issue or a pull request alike.
wq_s="2026-11-05T08:00:00Z${wq_t}maya${wq_t}Queue request: send-agent #41 by maya"
eq "Send an agent is owed within the hour-wide window, like Hold it for me" "send-agent 41 by maya" "$(work_requests "$wq_s" 2026-11-04T08:00:00Z 2026-11-05T07:00:00Z)"
eq "an answer spends it" "" "$(work_requests "$wq_s
2026-11-05T08:05:00Z${wq_t}maya${wq_t}Queue answer: send-agent #41: sent" 2026-11-04T08:00:00Z 2026-11-05T07:00:00Z)"
eq "these never count as a reply to the proposal" "1" "$(grep -c 'request: (start-next|start-now|hold-agent|send-agent|land-next|land-now|deploy-now)' "$root/scripts/drive/approval.sh")"
# An issue asked for by name keeps its place until it is done (asked-lib.sh, #1930).
. "$root/scripts/drive/asked-lib.sh"
. "$root/scripts/drive/left-lib.sh"
ak_c="2026-11-16T08:00:00Z${wq_t}sipnship[bot]${wq_t}Queue request: start-next #1890 by maya
2026-11-16T08:05:00Z${wq_t}maya${wq_t}Queue answer: start-next #1890: started-next
2026-11-16T08:06:00Z${wq_t}tom${wq_t}Queue request: start-next #1891 by maya
2026-11-16T08:07:00Z${wq_t}maya${wq_t}Queue request: start-next #1812 by maya"
eq "a request names its issue after its answer too, and only the form left by the App or the person it names" "1890 1812" "$(asked_issues "$ak_c")"
ak_say=$(left_comments_say "Pull request #12 merged without closing this issue, so it is back to Ready.\nLeft: the bed map on phones | areas: web")
eq "a part landed and the issue is Ready again: its line says what is left and that it is still first" "A part of this landed. Left: the bed map on phones. It is still first in the next round, so you do not need to ask again." "$(asked_line "$ak_say")"
eq "an issue nothing landed on says only that it is first" "You asked for this one, so it is first in the next round." "$(asked_line '')"
eq "the asked issues among the ready ones" "1890" "$(asked_ready "1890 1812" "7 1890 9")"
ak_g=$(printf '7\tWater the beds\tsrc/beds/\n1890\tBed map on phones\tsrc/beds/list.ts\n')
eq "without a request the two share a unit" "unit	7 1890	Water the beds | Bed map on phones	both change src/beds/list.ts	src/beds/,src/beds/list.ts" "$(plan_units "$ak_g" "")"
eq "an asked issue is bundled with the work that shares its files, asked or not (#2122)" "unit	7 1890	Water the beds | Bed map on phones	both change src/beds/list.ts	src/beds/,src/beds/list.ts" "$(ASKED_ISSUES=1890 plan_units "$ak_g" "")"
eq "two asked issues still bundle with each other" "unit	7 1890	Water the beds | Bed map on phones	both change src/beds/list.ts	src/beds/,src/beds/list.ts" "$(ASKED_ISSUES="7 1890" plan_units "$ak_g" "")"
ak_g2=$(printf '7	Water the beds	src/beds/
1890	Bed map on phones	src/map/list.ts
')
eq "the next plan puts the asked unit first" "unit	1890	Bed map on phones		src/map/list.ts
unit	7	Water the beds		src/beds/" "$(rush_first "$(ASKED_ISSUES=1890 plan_units "$ak_g2" "")" "1890")"
wq_n="2026-11-11T20:00:00Z${wq_t}sipnship[bot]${wq_t}Queue request: start-now #301 by maya
2026-11-11T20:01:00Z${wq_t}sipnship[bot]${wq_t}Queue request: start-round #0 by maya
2026-11-11T20:02:00Z${wq_t}sipnship[bot]${wq_t}Queue request: start-next #302 by maya"
eq "a Start now request is read and owed with the others" "start-now 301 by maya
start-round by maya
start-next 302 by maya" "$(work_requests "$wq_n" 2026-11-11T00:00:00Z 2026-11-11T19:00:00Z)"
eq "a request with no answer after a tick is still reported; an answer spends only its own" "start-round by maya
start-next 302 by maya" "$(work_requests "$wq_n
2026-11-11T20:05:00Z${wq_t}sipnship[bot]${wq_t}Queue answer: start-now #301: started-now" 2026-11-11T00:00:00Z 2026-11-11T19:00:00Z)"
eq "a start-round answer spends the start-round request" "start-now 301 by maya
start-next 302 by maya" "$(work_requests "$wq_n
2026-11-11T20:05:00Z${wq_t}sipnship[bot]${wq_t}Queue answer: start-round #0: started-round" 2026-11-11T00:00:00Z 2026-11-11T19:00:00Z)"
eq "the skill says to replan and bundle a rush on the tick it is read, and to answer every request" "1 1 1" "$(grep -m1 -c 'start-now N by LOGIN' "$root/skills/project-drive/SKILL.md") $(grep -c 'bundle a rush on the tick' "$root/skills/project-drive/SKILL.md") $(grep -c 'Every request is answered' "$root/skills/project-drive/SKILL.md")"
eq "the skill keeps every open pull request moving" "yes" "$(grep -q 'merge-main N' "$root/skills/project-drive/SKILL.md" && grep -q 'merge-main' "$root/scripts/drive/drive-lib.sh" && echo yes)"
# A started unit is running while its pull request is open, whatever State its issues show.
sr_comments=$(printf '2026-11-12T18:00:00Z\tmaya-drive\tRound started.\\n<!-- sipnship-proposal {"status":"started","units":[{"issues":[301,302,303],"areas":[],"pr":531},{"issues":[310],"areas":[],"pr":532}],"held":[]} -->\n')
eq "a unit with an open pull request is running although its issues read Ready (none In progress)" "301 302 303" "$(running_round "$sr_comments" '' "$(printf '531\n540\n')")"
eq "two units with open pull requests are both running" "301 302 303 310" "$(running_round "$sr_comments" '' "$(printf '531\n532\n')")"
eq "once its pull request merged (no longer open) and nothing is In progress, the round has landed" "" "$(running_round "$sr_comments" '' "$(printf '540\n')")"
eq "an In progress issue still counts, with or without an open pull request" "310" "$(running_round "$sr_comments" "$(printf '310\n')" "$(printf '540\n')")"
eq "an approved dispatch is held while a unit's pull request is open" "merge 41
held: 1 dispatch goal(s) wait for the running round (#301, #302, #303) to land" "$(hold_dispatch "$(printf 'merge 41\ndispatch 320\tSeed packets\n')" "$(running_round "$sr_comments" '' "$(printf '531\n')")")"
eq "approval.sh reads the open pull requests, so the case prints held and no dispatch" "1" "$(grep -c 'running_round "\$comments" "\$inprog" "\$open_prs"' "$root/scripts/drive/approval.sh")"
# A round has landed when every unit's pull request has merged or closed, whatever its issues still show.
eq "a unit whose pull request merged does not hold the round for an issue it did not name" "310" "$(running_round "$sr_comments" "$(printf '302\n310\n')" "$(printf '532\n')" "$(printf '532\n')")"
eq "every unit merged: In progress issues the pull requests did not name hold nothing" "" "$(running_round "$sr_comments" "$(printf '302\n310\n')" '' '')"
eq "a unit whose pull request is held for the owner still holds the round, by its In progress issue" "302" "$(running_round "$sr_comments" "$(printf '302\n')" '' "$(printf '531\n')")"
eq "a unit with no pull request yet still holds the round by its In progress issues" "320" "$(running_round "$(printf '2026-11-12T18:00:00Z\tmaya-drive\tRound started.\\n<!-- sipnship-proposal {"status":"started","units":[{"issues":[320],"areas":[]}],"held":[]} -->\n')" "$(printf '320\n')" '' '')"
eq "approval.sh passes every open pull request, held ones too, as the fourth argument" "1" "$(grep -c 'running_round "\$comments" "\$inprog" "\$open_prs" "\$all_nums"' "$root/scripts/drive/approval.sh")"
# A round whose issues have all closed is over: one change closes its issue, so nothing keeps holding a round
# once its pull requests have merged and its issues are closed.
rs_two=$(printf '2026-11-20T18:00:00Z\tmaya-drive\tRound started.\\n<!-- sipnship-proposal {"status":"started","units":[{"issues":[410,411],"areas":[],"pr":560}],"held":[]} -->\n')
eq "a merged pull request whose issues have all closed leaves the round over" "" "$(running_round "$rs_two" '' '' '')"
eq "approval.sh no longer reads the Ready issues, and running_round takes four arguments" "0 1" "$(grep -c 'labels=state:ready' "$root/scripts/drive/approval.sh") $(grep -c 'running_round "\$comments" "\$inprog" "\$open_prs" "\$all_nums"' "$root/scripts/drive/approval.sh")"
eq "the plan holds every issue of a unit whose pull request is open, one unnumbered hold line each" "hold	301	Water the beds	Its pull request (#531) is still open and its unit is running; no agent is started on it
hold	302	Tint the beds	Its pull request (#531) is still open and its unit is running; no agent is started on it
hold	303		Its pull request (#531) is still open and its unit is running; no agent is started on it" "$(started_pr_holds "$sr_comments" "$(printf '531\n')" "$(printf '301\tWater the beds\n302\tTint the beds\n')")"
eq "a unit whose pull request is not open holds nothing" "" "$(started_pr_holds "$sr_comments" "$(printf '540\n')" '')"
eq "plan.sh reads the started round and holds those issues out of dispatch" "1 1" "$(grep -c 'read_drive_comments "$drive_line"' "$root/scripts/drive/plan.sh") $(grep -c 'started_ready_holds "$drive_comments"' "$root/scripts/drive/plan-reasons-lib.sh")"
# A set-aside already done is not proposed again (#2029): the pull request's issue is blocked and names the cause after its last red run.
. "$root/scripts/drive/set-aside-lib.sh"
sa_round=$(printf 'merge 40\nset-aside 2018\tHarvest chart\t(red 2 times)\nset-aside 2019\tSeed packets\t(red 3 times)\nstop: round ready\n')
eq "a set-aside already done becomes a note, the other stays a goal" "merge 40
note: pull request 2018 is already set aside; its issue is blocked and names the cause, written after its last red run
set-aside 2019	Seed packets	(red 3 times)
stop: round ready" "$(settled_set_asides "$sa_round" "$(printf '2018\n')")"
eq "nothing settled leaves the round as it is" "$sa_round" "$(settled_set_asides "$sa_round" '')"
eq "blocked with a comment after the last red run is settled" "yes" "$(set_aside_settled yes 2000 1000)"
eq "a comment older than the last red run is not settled" "no" "$(set_aside_settled yes 1000 2000)"
eq "an issue not blocked is not settled" "no" "$(set_aside_settled no 2000 1000)"
eq "a time not known is not settled" "no" "$(set_aside_settled yes '' 1000)"
eq "plan.sh reads the settled set-asides before the round is used" "1" "$(grep -c 'drop_settled_set_asides "$round" "$pr_list" "$snapshot"' "$root/scripts/drive/plan.sh")"
# A pull request that only says "Part of #N" (field 7, the refs column), never "Closes #N" (field 6), still
# has its umbrella issue checked for "already blocked after the pull request's last red run" (#2037): the
# umbrella can stay open with other parts unsettled while this one part is set aside. Fields: number, branch,
# head sha, labels, hold, closes, refs (#3203 added the head sha).
sa_us=$(printf '\037')
sa_round2=$(printf 'set-aside 2018\tHarvest chart\t(red 2 times)\n')
sa_snap2=$(printf 'issue\t1023\tUmbrella\tblocked\n')
sa_gh() { gh() { case "$*" in *comments*) echo 2000 ;; *actions/runs*) echo 1000 ;; esac; }; }
sa_closes_list="2018${sa_us}branch2018${sa_us}${sa_us}${sa_us}${sa_us}1023${sa_us}"
sa_refs_list="2018${sa_us}branch2018${sa_us}${sa_us}${sa_us}${sa_us}${sa_us}1023"
eq "a Part of-only pull request settles its set-aside the same as a Closes-only one" "note: pull request 2018 is already set aside; its issue is blocked and names the cause, written after its last red run" "$(us=$sa_us; sa_gh; drop_settled_set_asides "$sa_round2" "$sa_refs_list" "$sa_snap2")"
eq "a Closes-only pull request still settles (unchanged by the refs fallback)" "note: pull request 2018 is already set aside; its issue is blocked and names the cause, written after its last red run" "$(us=$sa_us; sa_gh; drop_settled_set_asides "$sa_round2" "$sa_closes_list" "$sa_snap2")"
sa_empty_list="2018${sa_us}branch2018${sa_us}${sa_us}${sa_us}${sa_us}${sa_us}${sa_us}"
eq "a pull request with neither Closes nor Part of is left as a goal, with no REST call" "set-aside 2018	Harvest chart	(red 2 times)" "$(us=$sa_us; gh() { echo "should not be called"; return 1; }; drop_settled_set_asides "$sa_round2" "$sa_empty_list" "$sa_snap2")"
# A round that only waits on the owner holds no agent and no runner (#2030).
eq "approval.sh leaves out In progress issues that also wait on the owner" "1" "$(grep -c -- '--jq "\$RUNNING_ISSUES_JQ"' "$root/scripts/drive/approval.sh")"
eq "approval.sh reads a pull request held by its body line as held too" "1" "$(grep -c -- '--jq "\$PULL_LINES_JQ"' "$root/scripts/drive/approval.sh")"
eq "the filters name the waiting label and both hold forms" "3" "$(printf '%s\n%s\n' "$RUNNING_ISSUES_JQ" "$HELD_PRS_JQ" | grep -o 'state:waiting-on-owner\|queue:hold\|Queue: hold' | wc -l | tr -d ' ')"
eq "a round whose only pull request is held is not running" "" "$(running_round "$sr_comments" '' "$(printf '540\n')" "$(printf '531\n532\n')")"
# A change whose issue waits on the owner is held, label or not, and the hold is set with the state (#2030).
. "$root/templates/scripts/ci/waiting-hold-lib.sh"
wh_t=$(printf '\t')
wh_pairs=$(printf '801\tCloses #301 for the owner to read\n802\tcloses #302, fixes #303\n803\tPart of #301\n804\tResolves: #305\n')
eq "a pull request closing an issue that waits on the owner is named with that issue" "801${wh_t}301
802${wh_t}303" "$(prs_closing_waiting "$wh_pairs" "$(printf '301\n303\n')")"
eq "a pull request that only says Part of the issue is not named" "" "$(prs_closing_waiting "$(printf '803\tPart of #301\n')" '301')"
eq "nothing waiting names nothing" "" "$(prs_closing_waiting "$wh_pairs" '')"
eq "the colon form closes too" "804${wh_t}305" "$(prs_closing_waiting "$wh_pairs" '305')"
eq "approval.sh marks a pull request whose issue waits as held" "1 1" "$(grep -c 'wh_prs=$(prs_closing_waiting' "$root/scripts/drive/approval.sh") $(grep -c '^    . .*waiting-hold-lib.sh' "$root/scripts/drive/approval.sh")"
wh_held="$root/templates/scripts/ci/queue/held.sh"
eq "the merge queue holds it too, from the same helper" "1 1" "$(grep -c 'held_pairs=$(prs_closing_waiting' "$wh_held") $(grep -c 'waiting-hold-lib.sh' "$wh_held" | sed 's/^[1-9][0-9]*$/1/')"
# What it holds comes from the helper's own lines, and those reach the list of held changes.
eq "the changes the helper names are the ones added to held" "1 1" "$(grep -c 'held_wait=$(printf .%s\\n. "$held_pairs" | cut -f1)' "$wh_held") $(grep -c 'held=$(printf .%s\\n%s\\n. .*"$held_wait"' "$wh_held")"
wh_dir=$(mktemp -d); mkdir -p "$wh_dir/bin"
cat > "$wh_dir/bin/gh" <<'WHEOF'
#!/bin/sh
case "$*" in
  *"-X POST"*"/labels"*) echo "$*" >> "$WH_LOG" ;;
  *"== null)) | .number"*) echo 805 ;;
  *"/pulls?"*) printf '801\tfree\tCloses #301 for the owner to read\n802\theld\tCloses #301\n803\tfree\tCloses #399\n' ;;
  *"/issues?"*) echo 301 ;;
  *"/issues/301/comments"*) printf '<!-- sipnship-held-ask #801 -->\nShould this change go into your project?\n' ;;
  *"/issues/399/comments"*) printf 'Nothing to do with a held pull request.\n' ;;
esac
WHEOF
chmod +x "$wh_dir/bin/gh"; : > "$wh_dir/log"
eq "issue_held_ask_prs reads the pull request an issue's own held-ask names, and none for an issue with no mark" "801 " "$(PATH="$wh_dir/bin:$PATH" sh -c '. "$1"; issue_held_ask_prs 301' sh "$root/templates/scripts/ci/waiting-hold-lib.sh" | tr '\n' ' ')$(PATH="$wh_dir/bin:$PATH" sh -c '. "$1"; issue_held_ask_prs 399' sh "$root/templates/scripts/ci/waiting-hold-lib.sh" | tr '\n' ' ')"
eq "setting an issue to waiting on the owner puts the hold on its open pull request that has none" "1 1" "$(WH_LOG="$wh_dir/log" PATH="$wh_dir/bin:$PATH" sh -c '. "$1"; open_pr_pairs() { printf "801\tfree\tCloses #301\n802\theld\tCloses #301\n803\tfree\tCloses #399\n"; }; hold_prs_for_issue 301' sh "$root/templates/scripts/ci/waiting-hold-lib.sh" | grep -c '^Pull request #801 ') $(grep -c 'issues/801/labels.*queue:hold' "$wh_dir/log")"
# A pull request closing a waiting issue is held only while that issue's own comments name it as held
# (#3109): an ordinary fix with tests that happens to close an issue waiting on an unrelated decision is
# never force-held, since its issue carries no held-ask mark for it (a fix with tests, a change to the
# project's own scripts, a release and a regenerated file are never held).
: > "$wh_dir/log2"
eq "a pull request its issue never named as held takes no hold, however free it is" "0 0" "$(WH_LOG="$wh_dir/log2" PATH="$wh_dir/bin:$PATH" sh -c '. "$1"; open_pr_pairs() { printf "803\tfree\tCloses #399\n"; }; hold_prs_for_issue 399' sh "$root/templates/scripts/ci/waiting-hold-lib.sh" | grep -c '^Pull request #803 ') $(grep -c . "$wh_dir/log2")"
eq "state.sh calls it when the state is waiting on the owner" "1" "$(grep -c 'hold_prs_for_issue "$issue"' "$root/templates/scripts/state.sh")"
eq "the audit names a pull request with no hold whose issue waits, and nothing for a held one" "#801: closes #301, which waits on you, and has no queue:hold." "$(PATH="$wh_dir/bin:$PATH" sh "$root/templates/scripts/ci/waiting-hold-audit.sh" | grep -v '^#805')"
eq "the audit names a pull request whose body says Queue: hold and has no label" "#805: its body says Queue: hold, and it has no queue:hold label." "$(PATH="$wh_dir/bin:$PATH" sh "$root/templates/scripts/ci/waiting-hold-audit.sh" | grep '^#805')"
. "$root/templates/scripts/pr-lib.sh"
eq "a body with a Queue: hold line reads as held, in any case and indent" "yes yes" "$(pr_body_held "$(printf 'Closes #9\nQueue: hold, for your read')") $(pr_body_held "$(printf 'x\n  queue:HOLD')")"
eq "a body that only mentions a hold is not held" "no" "$(pr_body_held "$(printf 'It is not Queue: hold today.')")"
eq "pr-open.sh puts queue:hold on a pull request whose body says so" "1" "$(grep -c 'pr_body_held' "$root/templates/scripts/pr-open.sh")"
# The holds the drive published stay out of the next plan's slots (held-round-lib.sh).
. "$root/scripts/drive/held-round-lib.sh"
hr_t=$(printf '\t')
hr_facts="issue${hr_t}301${hr_t}Water the beds${hr_t}state:ready${hr_t}x
issue${hr_t}302${hr_t}Tint the beds${hr_t}state:ready${hr_t}x
issue${hr_t}303${hr_t}Map the beds${hr_t}state:ready${hr_t}x
issue${hr_t}304${hr_t}Plant list${hr_t}state:waiting-on-owner${hr_t}x
issue${hr_t}305${hr_t}Seed order${hr_t}state:ready${hr_t}x"
hr_c="2026-11-14T10:00:00Z${hr_t}sipnship[bot]${hr_t}<!-- sipnship-proposal {\"status\":\"proposed\",\"units\":[],\"held\":[{\"issues\":[301],\"waitsOn\":[304],\"areas\":[],\"why\":\"Waits on the plant list\"},{\"issues\":[302],\"waitsOn\":[],\"areas\":[],\"why\":\"No free runner this round\"},{\"issues\":[303],\"waitsOn\":[999],\"areas\":[]}],\"sized\":\"5 runners\"} -->"
eq "a published hold whose reason is still true takes no slot; a deferral for a runner, and a hold whose wait ended, do not hold" "hold	301	Water the beds	Held in the last proposed round: Waits on the plant list; it takes no slot until that changes" "$(published_holds "$hr_c" "$hr_facts" '')"
eq "a published hold on a pull request that is no longer open is released" "" "$(published_holds "$(printf '%s' "$hr_c" | sed 's/\"waitsOn\":\[304\]/\"waitsOn\":[],\"pr\":77/')" "$hr_facts" "$(printf '12\n')")"
eq "a hold on an issue that is no longer ready is not repeated" "" "$(published_holds "$hr_c" "$(printf '%s\n' "$hr_facts" | sed 's/301\(.*\)state:ready/301\1state:in-progress/')" '')"
eq "no published round holds nothing" "" "$(published_holds '' "$hr_facts" '')"
hr_part="2026-11-14T10:00:00Z${hr_t}sipnship[bot]${hr_t}"'<!-- sipnship-proposal {"status":"proposed","units":[],"held":[{"issues":[301],"waitsOn":[],"areas":[],"why":"Part of it landed; a reader confirms what is left before it takes an agent"},{"issues":[305],"waitsOn":[],"areas":[],"pr":77,"why":"Its pull request is open"}],"sized":"5 runners"} -->'
eq "a partly landed hold is never carried; a hold behind an open pull request still is" "hold${hr_t}305${hr_t}Seed order${hr_t}Held in the last proposed round: Its pull request is open; it takes no slot until that changes" "$(published_holds "$hr_part" "$hr_facts" "$(printf '77\n')")"
hr_new=$(printf '%s\n' "$hr_facts" | sed "s/^\(issue${hr_t}305${hr_t}[^${hr_t}]*${hr_t}[^${hr_t}]*${hr_t}\)x/\12026-11-14T11:00:00Z/")
eq "a carried hold whose issue changed after the proposal is read afresh" "" "$(published_holds "$hr_part" "$hr_new" "$(printf '77\n')")"
hr_plan="dispatch 305${hr_t}Seed order
defer 2 unit(s): the limit of 1 agent a round is reached (#302, #303)"
eq "the defer line says held issues took no slot, and still ends in its issue list" "dispatch 305${hr_t}Seed order
defer 2 unit(s): the limit of 1 agent a round is reached; the 1 issue held since the last round takes no slot (#302, #303)" "$(defer_note "$hr_plan" 1)"
eq "the defer line is unchanged when nothing was held" "$hr_plan" "$(defer_note "$hr_plan" 0)"
eq "plan.sh keeps the last round's holds out of the slots and says so" "1 1" "$(grep -c 'published_holds "$drive_comments"' "$root/scripts/drive/plan-reasons-lib.sh") $(grep -c 'defer_note "$round"' "$root/scripts/drive/plan.sh")"
# A landed round is no running round, and a reason is written and read back whole (#2104).
. "$root/scripts/drive/round-state-lib.sh"; . "$root/scripts/drive/held-running-lib.sh"; . "$root/scripts/drive/areas-lib.sh"
hl_run="2026-11-20T23:43:00Z${hr_t}sipnship[bot]${hr_t}"'<!-- sipnship-proposal {"status":"proposed","units":[],"held":[{"issues":[301],"waitsOn":[],"areas":[],"why":"Waits on the running round (#1434) to land"},{"issues":[303],"waitsOn":[],"areas":[],"pr":9,"why":"Waits on the seed order"}]} -->'
hl_facts="issue${hr_t}301${hr_t}Water the beds${hr_t}state:ready${hr_t}2026-11-01T00:00:00Z
issue${hr_t}303${hr_t}Map the beds${hr_t}state:ready${hr_t}2026-11-01T00:00:00Z"
eq "a hold that waits on a round that has landed is not carried" "hold${hr_t}303${hr_t}Map the beds${hr_t}Held in the last proposed round: Waits on the seed order; it takes no slot until that changes" "$(published_holds "$hl_run" "$hl_facts" '' '')"
eq "a hold that waits on a round still running is carried" "301 303" "$(published_holds "$hl_run" "$hl_facts" '' '1434' | cut -f2 | tr '\n' ' ' | sed 's/ $//')"
eq "an asked-for issue is never kept back by a carried hold" "303" "$(published_holds "$hl_run" "$hl_facts" '' '1434' '301' | cut -f2)"
hl_started="2026-11-20T20:00:00Z${hr_t}bot${hr_t}"'<!-- sipnship-proposal {"status":"started","units":[{"issues":[1434],"areas":["drive"],"pr":2100}],"held":[]} -->'
eq "a landed round: no unit runs when its pull request has merged, whatever state the issue is left in" "" "$(plan_running "$hl_started" "issue${hr_t}1434${hr_t}Water the beds${hr_t}in-progress" "" "")"
eq "a round with an open pull request that is not held is running" "1434" "$(plan_running "$hl_started" "issue${hr_t}1434${hr_t}Water the beds${hr_t}blocked" "2100" "2100${hr_t}no${hr_t}Closes #1434")"
eq "a landed unit whose issue is left Ready holds nothing: the change that lands an issue closes it" "" "$(plan_running "$hl_started" "issue${hr_t}1434${hr_t}Water the beds${hr_t}ready" "" "")"
eq "a landed unit is no running unit for the areas either" "" "$(running_units "$hl_started" '1434' '' '')"
hl_why="Waits on “Wake's \"tick\" \\ a|b: c” to land"
. "$root/scripts/drive/propose-lib.sh"
hl_dir=$(mktemp -d); echo "none none" > "$hl_dir/areas.txt"
hl_round=$(round_file "hold 302${hr_t}Water${hr_t}${hl_why} (after: 5)" "" "" "$(printf '302\n')" "")
printf '%s\n' "$hl_round" > "$hl_dir/round.txt"
hl_pub=$(sh "$root/scripts/drive/publish-round.sh" --dry-run --areas "$hl_dir/areas.txt" "$hl_dir/round.txt" | grep '^<!-- sipnship-proposal')
hl_back=$(published_holds "2026-11-20T23:43:00Z${hr_t}bot${hr_t}${hl_pub}" "issue${hr_t}5${hr_t}Five${hr_t}state:in-progress${hr_t}x
issue${hr_t}302${hr_t}Water${hr_t}state:ready${hr_t}2026-11-01T00:00:00Z" '' | cut -f4)
eq "a reason holding a double quote, a backslash, an apostrophe, a colon and a pipe is published and read back whole" "Held in the last proposed round: Waits on “Wake's \"tick\" \\ a/b: c” to land; it takes no slot until that changes" "$hl_back"
eq "the drive's comments are read without @tsv, which doubled every backslash" "0" "$(grep -c 'page=\$rdc_page.*| @tsv' "$root/scripts/drive/plan-read-lib.sh")"
# Asked-for issues lead, bundled, and join the running round (#2122).
. "$root/scripts/drive/join-round-lib.sh"; . "$root/scripts/drive/bundle-lib.sh"; . "$root/scripts/drive/guess-lib.sh"; . "$root/scripts/drive/area-plan-lib.sh"; . "$root/scripts/drive/wake-lib.sh"
ja_units="unit${hr_t}3 4${hr_t}Water | Tint${hr_t}both change the beds${hr_t}src/beds/
unit${hr_t}5${hr_t}Map${hr_t}${hr_t}src/map/
unit${hr_t}9${hr_t}Fix main${hr_t}${hr_t}src/ci/"
eq "a loose asked-for issue goes ahead of a bundle nobody asked for" "dispatch 5${hr_t}Map" "$(apply_units "$(printf 'dispatch 1\ndispatch 2\nstop: x\n')" "$ja_units" 1 '' '' '5' | sed -n 1p)"
eq "a fix for a red main still goes ahead of an asked-for issue" "dispatch 9${hr_t}Fix main${hr_t}First: A fix for a failure on main" "$(apply_units "$(printf 'dispatch 1\ndispatch 2\nstop: x\n')" "$ja_units" 1 9 '' '5' | sed -n 1p)"
eq "an unasked bundle leads when nothing was asked" "dispatch 3 4${hr_t}Water | Tint${hr_t}Why together: both change the beds" "$(apply_units "$(printf 'dispatch 1\ndispatch 2\nstop: x\n')" "$ja_units" 1 '' '' '' | sed -n 1p)"
ja_areas='work specs/023-drive-on-work/ plugin/scripts/drive/
other packages/web/'
ja_in="unit${hr_t}2096${hr_t}Wake${hr_t}${hr_t}specs/023-drive-on-work/
unit${hr_t}2052${hr_t}Releases${hr_t}${hr_t}plugin/scripts/drive/plan.sh
unit${hr_t}2104${hr_t}Landed round${hr_t}${hr_t}plugin/scripts/drive/approval.sh
unit${hr_t}1897${hr_t}Red with nobody${hr_t}${hr_t}plugin/scripts/drive/wake-lib.sh"
eq "issues in one area, some asked for and some not, are one unit, not four" "unit${hr_t}2096 2052 2104 1897${hr_t}Wake | Releases | Landed round | Red with nobody${hr_t}all 4 change the work area${hr_t}specs/023-drive-on-work/,plugin/scripts/drive/plan.sh,plugin/scripts/drive/approval.sh,plugin/scripts/drive/wake-lib.sh" "$(ASKED_ISSUES='2096 2052 2104' area_units "$ja_areas" "$ja_in" '' '')"
# A running round of one unit, then two asked-for issues in another area arrive: one bundle that starts in the running round at once; one in the running unit's area waits for that unit only.
ja_run="2026-11-20T20:00:00Z${hr_t}bot${hr_t}"'<!-- sipnship-proposal {"status":"started","units":[{"issues":[1434],"areas":["work"]}],"held":[]} -->'
ja_prop="2026-11-20T21:00:00Z${hr_t}bot${hr_t}"'<!-- sipnship-proposal {"status":"proposed","units":[{"issues":[2300,2301],"whyTogether":"both change the web","areas":["other"]},{"issues":[2302],"areas":["work"]}],"held":[]} -->'
ja_ru=$(running_units "$ja_run" '1434')
eq "two asked issues in another area start in the running round as one unit; the one that shares the running unit's area waits for it" "dispatch 2300 2301${hr_t}A | B${hr_t}Why together: both change the web
held: 1 dispatch goal(s) wait for the running round (#1434) to land
held: dispatch #2302 waits for #1434, since both are in the work area" "$(join_dispatch "$(printf 'dispatch 2300 2301\tA | B\tWhy together: both change the web\ndispatch 2302\n')" 1434 "$ja_ru" "$(proposed_units "$ja_prop")")"
eq "a unit of the proposed round whose areas are unknown never joins a running round blind, and the held line says why" "held: 1 dispatch goal(s) name no known area, so nothing shows they are free of the running round (#1434); name their areas in the plan to start them" "$(join_dispatch "$(printf 'dispatch 7\n')" 1434 "$ja_ru" "$(printf '7\t\n')")"
eq "a goal naming an issue already running is never started twice" "held: 1 dispatch goal(s) wait for the running round (#1434) to land
held: dispatch #1434 waits: it is already part of the running round" "$(join_dispatch "$(printf 'dispatch 1434\n')" 1434 "$ja_ru" "$(printf '1434\tother\n')")"
# A running round with no unit anyone is at work in is waiting, not running: it holds no new work back, so an
# issue asked to start next joins the round that is running rather than only the one after it (#2723).
eq "a dispatch joins a running round nobody is on, in the same look, its areas known or not" "dispatch 7" "$(join_dispatch "$(printf 'dispatch 7\n')" 1434 '' "$(printf '7\t\n')")"
eq "and so does one the proposed round does not name at all" "dispatch 2400 2401${hr_t}A | B" "$(join_dispatch "$(printf 'dispatch 2400 2401\tA | B\n')" 1434 '' "$(proposed_units "$ja_prop")")"
eq "an issue the round already took is still never started a second time, nobody on it or not" "held: 1 dispatch goal(s) wait for the running round (#1434) to land
held: dispatch #1434 waits: it is already part of the running round" "$(join_dispatch "$(printf 'dispatch 1434\n')" 1434 '' "$(printf '1434\twork\n')")"
# A proposed unit published "listed": true (every one of its issues lists its own files) joins the
# running round at once instead of waiting for sharing an area alone (#2452): proposed_units' third
# column carries it from the marker, the same rule publish-round's area check holds unit-for-unit.
ja_prop_listed="2026-11-20T21:30:00Z${hr_t}bot${hr_t}"'<!-- sipnship-proposal {"status":"proposed","units":[{"issues":[2302],"areas":["work"],"listed":true}],"held":[]} -->'
eq "proposed_units carries the listed flag as a third column" "2302${hr_t}work${hr_t}yes" "$(proposed_units "$ja_prop_listed")"
eq "a listed dispatch joins the running round instead of waiting for its area" "dispatch 2302" "$(join_dispatch "$(printf 'dispatch 2302\n')" 1434 "$ja_ru" "$(proposed_units "$ja_prop_listed")")"
eq "without the listed flag the same dispatch still waits" "held: 1 dispatch goal(s) wait for the running round (#1434) to land
held: dispatch #2302 waits for #1434, since both are in the work area" "$(join_dispatch "$(printf 'dispatch 2302\n')" 1434 "$ja_ru" "$(proposed_units "$ja_prop")")"
# A started bundle with no agent on it is picked up in the same look, or the round stops waiting for it, and the band says which (#2828).
ja_units_run="${hr_t}2300 2301
${hr_t}1434"
eq "a bundle whose every issue has no agent is said picked up, with the round no longer waiting for it" "stale: the bundle #2300, #2301 had no agent on it, so this look picked it up: both are back to Ready and planned with the rest, and the round does not wait for it." "$(bundle_idle_notes "$ja_units_run" "2300 2301")"
eq "a bundle with one issue freed says which, and that the round waits for the rest alone" "stale: in the bundle #2300, #2301 no agent was on #2301, so it is back to Ready and planned; the round waits for #2300 alone." "$(bundle_idle_notes "$ja_units_run" "2301")"
eq "a single issue's unit has its own stale line, so no bundle line" "" "$(bundle_idle_notes "$ja_units_run" "1434")"
eq "a bundle with an agent on every issue says nothing" "" "$(bundle_idle_notes "$ja_units_run" "")"
eq "the plan says it after it frees the idle issues, from the lines it freed" "1" "$(grep -c 'bundle_idle_notes' "$root/scripts/drive/plan.sh")"
eq "publishing a started round while another runs keeps the running unit in it, with its pull request" "unit: 2300 2301 | areas: other
unit: 1434 | areas: work | pr: 2100" "$(keep_running_units "$(printf 'status: started\nunit: 2300 2301 | areas: other\n')" "$(printf '1434\twork\t2100\n')" | sed -n '2,3p')"
eq "a running unit the round already names is not added twice" "1" "$(keep_running_units "$(printf 'status: started\nunit: 1434 | areas: work\n')" "$(printf '1434\twork\t\n')" | grep -c '^unit:')"
eq "publish-round.sh adds the running units to a round it publishes as started" "1" "$(grep -c 'keep_running_units "\$round" "\$running_pr"' "$root/scripts/drive/publish-round.sh")"
# A tick that finds approved goals the plan no longer prints starts none of them and says so (#2104).
wp_plan="1. dispatch 2300 2301${hr_t}A | B
2. merge 41${hr_t}x"
eq "an approved dispatch the plan still prints is not stale" "" "$(approved_not_planned "$wp_plan" "$(printf 'dispatch 2300 2301\tA | B\nmerge 41\napproved by x\n')")"
eq "approved dispatches the plan no longer prints are named, each once" "226
223 240" "$(approved_not_planned "$wp_plan" "$(printf 'dispatch 2300 2301\tA\ndispatch 226\tx\ndispatch 223 240\ty\napproved by x\n')")"
# A bundle is one goal in any order: the same issues written another way are not a dropped goal (#2341).
eq "an approved dispatch 1 3 2 and a planned dispatch 1 2 3 are the same goal" "" "$(approved_not_planned "$(printf '1. dispatch 1 2 3\tA\n')" "$(printf 'dispatch 1 3 2\tA\napproved by x\n')")"
eq "a goal dropped from the plan is still named, its issues in ascending order" "2 3" "$(approved_not_planned "$(printf '1. dispatch 1\tA\n')" "$(printf 'dispatch 3 2\tA\napproved by x\n')")"
eq "the wake drops a stale goal from the approval in whatever order it is written, and keeps the rest" "dispatch 1 3 2${hr_t}A
approved by x" "$(drop_stale_goals "$(printf 'dispatch 1 3 2\tA\ndispatch 9 7 8\tB\napproved by x\n')" "7 8 9")"
eq "wake-check.sh says so and starts none of them" "1" "$(grep -c 'approved_not_planned' "$root/scripts/drive/wake-check.sh")"
# A request with no issue: the round-wide Start now.
wq_r="2026-11-12T18:56:00Z${wq_t}sipnship[bot]${wq_t}Queue request: start-now by maya
2026-11-12T18:57:00Z${wq_t}sipnship[bot]${wq_t}Queue request: start-now #301 by maya"
eq "a Start now with no issue reads like start-round, N is 0, beside one that names an issue" "start-now 0 by maya
start-now 301 by maya" "$(work_requests "$wq_r" 2026-11-12T00:00:00Z 2026-11-12T17:00:00Z)"
eq "its answer in the fixed form spends it and only it" "start-now 301 by maya" "$(work_requests "$wq_r
2026-11-12T19:01:00Z${wq_t}sipnship[bot]${wq_t}Queue answer: start-now #0: started-now" 2026-11-12T00:00:00Z 2026-11-12T17:00:00Z)"
eq "a person other than the one named is not read" "" "$(work_requests "2026-11-12T18:56:00Z${wq_t}tom${wq_t}Queue request: start-now by maya" 2026-11-12T00:00:00Z 2026-11-12T17:00:00Z)"
eq "the skill says what the round-wide Start now means and how it is answered" "1" "$(grep -c 'Queue answer: start-now #0: started-now' "$root/skills/project-drive/SKILL.md")"
# Plugin and CI work is one bundle, even when an issue names no file.
bd_guess() { guess_files "$1" '' ''; }
eq "an issue that speaks of the plugin's drive and names no path is guessed as plugin work" "plugin/" "$(bd_guess "The drive's plan proposes a drain for held pull requests. Where: the plugin's drive plan script.")"
eq "so is one that names the project-drive skill or the workflow file" "plugin/ plugin/" "$(bd_guess 'The project-drive skill says one thing') $(bd_guess 'ci.yml skips the job')"
eq "an issue about something else that names no path is still unguessed" "" "$(bd_guess 'The Work tab shows a card for the seed list')"
bd_ready=$(printf '1388\tThe drive proposes a drain for held ones\t%s\n1374\tThe drive proposes set-aside for a waiting one\t%s\n1367\tThe drive proposes mark-waiting every tick\tplugin/scripts/board/digest.sh\n1370\tThe listener carries out land here\tplugin/console/\n1311\tA fix in the workflow\t.github/workflows/ci.yml\n' "$(bd_guess "the plugin's drive plan script")" "$(bd_guess 'in plugin/scripts/drive/plan.sh')")
eq "plugin and CI issues go into units of at most four, with a reason" "2" "$(plan_units "$bd_ready" '' | grep -c '^unit')"
eq "the first unit carries four" "1388 1374 1367 1370" "$(plan_units "$bd_ready" '' | awk -F'\t' '$1 == "unit" { print $2 }' | head -n 1)"
eq "a plugin issue that names no path waits on a running plugin unit" "hold	1388	The drive proposes a drain for held ones	After: Hook fix [shares: plugin/hooks/a.sh]" "$(plan_units "$(printf '1388\tThe drive proposes a drain for held ones\t%s\n' "$(bd_guess "the plugin's drive plan script")")" "$(printf 'Hook fix\tplugin/hooks/a.sh\n')")"
# A red main's issue is one goal, and checks work joins the plugin bundle (#1879).
eq "an issue naming a workflow, the queue's drain or a check of the CI is guessed as plugin work" "plugin/ plugin/ plugin/ plugin/" "$(bd_guess 'The scheduled deploy run skips the build when nothing changed') $(bd_guess 'The queue drain waits on every pull request') $(bd_guess 'queue-drain.yml starts late') $(bd_guess 'The checks job reads each file twice')"
eq "an issue about a bed's watering workflow in the app is not" "" "$(bd_guess "Maya's watering reminders arrive late on the rooftop beds")"
rm_t=$(printf '	')
rm_facts=$(printf 'issue\t90\tMain is red: the bed map test fails\tci-red,state:ready\t2026-11-16T10:00:00Z\tThe bed map test fails on main.\nissue\t91\tShow the next watering\tstate:ready\t2026-11-16T10:00:00Z\tShows the next watering\n')
rm_snap=$( . "$root/hooks/scripts/session-brief-lib.sh"; . "$root/scripts/drive/auto-lib.sh"; . "$root/scripts/drive/owner-lib.sh"; . "$root/scripts/drive/plan-read-lib.sh"; . "$root/scripts/drive/snapshot-rows-lib.sh"; snapshot_rows "$rm_facts" '' '' )
eq "a ready ci-red issue is a red line" "90" "$(printf '%s\n' "$rm_snap" | awk -F'\t' '$1 == "red" { print $2 }')"
eq "and the only issue line left is the ordinary one" "91" "$(printf '%s\n' "$rm_snap" | awk -F'\t' '$1 == "issue" { print $2 }')"
rm_snap2=$( . "$root/hooks/scripts/session-brief-lib.sh"; . "$root/scripts/drive/auto-lib.sh"; . "$root/scripts/drive/owner-lib.sh"; . "$root/scripts/drive/labels-lib.sh"; . "$root/scripts/drive/plan-read-lib.sh"; . "$root/scripts/drive/snapshot-rows-lib.sh"; snapshot_rows "$rm_facts" '' '' )
eq "the same snapshot comes from the label reader that starts no process" "$rm_snap" "$rm_snap2"
eq "the label reader names the state, the standing issues and a red main, in any case and spacing" "ready no no|in-progress yes no|waiting-on-owner yes yes|none no no" "$( . "$root/scripts/drive/labels-lib.sh"; for rm_l in 'state:ready,bug' 'State: In Progress, drive' ' state: waiting on owner ,audit,ci-red' 'bug'; do labels_facts "$rm_l"; printf '%s %s %s|' "$lf_state" "$lf_standing" "$lf_red"; done | sed 's/|$//')"
eq "the label reader starts no outside tool for a plain label list" "0" "$( . "$root/scripts/drive/labels-lib.sh"; rm_n=0; tr() { rm_n=$((rm_n + 1)); }; awk() { rm_n=$((rm_n + 1)); }; sed() { rm_n=$((rm_n + 1)); }; grep() { rm_n=$((rm_n + 1)); }; labels_facts 'state:ready,bug,drive'; echo "$rm_n")"
# #3876: the snapshot is one pass over the board, and reads a pull request's class as classify_paths does, the first rule a path
# matches deciding, a path matching none "other", and the pull request "app" when any of its paths is app, other, tests or data.
rm_rules=$(printf '!rerun-free docs specs\nplugin plugin/*\nspecs specs/*\ndocs docs/* *.md\ntests tests/* test?/*\nweb packages/[!c]*/*\n')
rm_prs=$(printf 'pr\t1\tBed map\tSUCCESS\tMERGEABLE\tb\tspecs/x/spec.md,docs/a.md\tt\npr\t2\tSeed list\tFAILURE\tCONFLICTING\tb\tsrc/app.ts\tt\npr\t3\tTiers\tPENDING\tUNKNOWN\tb\t\tt\npr\t4\tNotes\tERROR\tMERGEABLE\tb\tREADME.md,packages/core/x.ts\tt\npr\t5\tHub\tSUCCESS\tMERGEABLE\tb\ttestx/a.sh\tt\npr\t6\tWeb\tSUCCESS\tMERGEABLE\tb\tpackages/web/a.ts\tt\n')
rm_rows=$( . "$root/scripts/drive/owner-lib.sh"; . "$root/scripts/drive/snapshot-rows-lib.sh"; snapshot_rows "$rm_prs" "$rm_rules" '' | cut -f2,4,5,6 | tr '\t\n' ' |')
eq "pull request rows: checks word, merge state and class, as the rules read them" "1 green mergeable other|2 red conflicting app|3 pending unknown other|4 red mergeable app|5 green mergeable app|6 green mergeable other|" "$rm_rows"
rm_cls=$( . "$root/templates/scripts/ci/lib.sh"; for rm_p in 'specs/x/spec.md docs/a.md' 'src/app.ts' 'README.md packages/core/x.ts' 'testx/a.sh' 'packages/web/a.ts'; do classify_paths "$(printf '%s\n' $rm_p)" "$rm_rules"; printf '|'; done)
eq "and classify_paths itself agrees, path by path" "docs specs|other|docs other|tests|web|" "$rm_cls"
eq "the snapshot starts one process for the whole board" "1" "$( . "$root/scripts/drive/owner-lib.sh"; . "$root/scripts/drive/snapshot-rows-lib.sh"; rm_f=$(mktemp); awk() { echo awk >> "$rm_f"; cat >/dev/null; }; snapshot_rows "$rm_facts$(printf '\n')$rm_prs" "$rm_rules" 'prices' >/dev/null; wc -l < "$rm_f" | tr -d ' ')"
eq "the plan's pass over ready issues passes over a ci-red one too" "1" "$(grep -c 'if (standing || red) continue' "$root/scripts/drive/plan-ready-lib.sh")"
eq "the red main's goal leads every other, and the stop line stays last" "fix-main 90
merge 41
dispatch 91${rm_t}Show the next watering
stop: proposal ready for approval" "$(. "$root/scripts/drive/rank-lib.sh"; lead_red_main "$(printf 'merge 41\ndispatch 91\tShow the next watering\nfix-main 90\nstop: proposal ready for approval')")"
eq "a batch's own fix-main line keeps its place" "merge 41
fix-main batch${rm_t}the last batch went red" "$(. "$root/scripts/drive/rank-lib.sh"; lead_red_main "$(printf 'merge 41\nfix-main batch\tthe last batch went red')")"
eq "plan.sh puts the red main's goal first before it numbers" "1" "$(awk '/lead_red_main "\$round"/ { a = NR } /^number_proposal "\$round"/ { b = NR } END { print (a && b && a < b) ? 1 : 0 }' "$root/scripts/drive/plan.sh")"
# "Part of" does not finish an issue.
eq "only Closes, Fixes and Resolves finish an issue, in any case, with or without a colon" "4
12
9" "$(closed_refs 'Closes #4 and fixes #12; resolved: #9. Part of #20, see #21. Spec: specs/010-work')"
eq "a pull request that says only Part of finishes nothing" "" "$(closed_refs 'Part of #1390. Not done: the rest of #1390 and #1388.')"
eq "the audit reads closing lines, in the workflow and its template alike" "1 1" "$(grep -c 'closed_refs "\$line"' "$root/templates/scripts/ci/nightly-audit.sh") $(grep -c '^closed_refs()' "$root/templates/scripts/ci/lib.sh")"
# A held change's question lives as a comment on the issue it closes (spec 024): the audit
# names one with nowhere for its question to live, and two held changes sharing an issue.
eq "the project's copy of the held-change audit is the template's" "same" "$(cmp -s "$root/templates/scripts/ci/held-change-audit.sh" "$root/../scripts/ci/held-change-audit.sh" && echo same || echo differ)"
eq "the audit calls it, in the workflow and its template alike" "2 2" "$(grep -c 'held-change-audit.sh' "$root/../scripts/ci/nightly-audit.sh") $(grep -c 'held-change-audit.sh' "$root/templates/scripts/ci/nightly-audit.sh")"
eq "the plugin owns the script" "1" "$(grep -c '^scripts/ci/held-change-audit.sh$' "$root/templates/OWNED.txt")"
hc_dir=$(mktemp -d); mkdir -p "$hc_dir/bin"
cat > "$hc_dir/bin/gh" <<'HCEOF'
#!/bin/sh
case "$*" in
  *"/pulls?"*) printf '901\theld\tMake the chime snappier\n902\theld\tCloses #410 for the owner'"'"'s read\n903\theld\tCloses: #410\n904\tfree\tCloses #410\n' ;;
esac
HCEOF
chmod +x "$hc_dir/bin/gh"
eq "a held change that closes no issue has nowhere for its question to live" "#901: closes no issue, so its question has nowhere to live." "$(PATH="$hc_dir/bin:$PATH" sh "$root/templates/scripts/ci/held-change-audit.sh" | grep '^#901')"
eq "two held changes closing the same issue are named, the free one left out" "#902 and #903: both close #410, so the second usually replaces the first." "$(PATH="$hc_dir/bin:$PATH" sh "$root/templates/scripts/ci/held-change-audit.sh" | grep '^#902')"
hc_dir2=$(mktemp -d); mkdir -p "$hc_dir2/bin"
cat > "$hc_dir2/bin/gh" <<'HCEOF2'
#!/bin/sh
case "$*" in
  *"/pulls?"*) printf '905\theld\tCloses #411\n906\tfree\tCloses #412\n' ;;
esac
HCEOF2
chmod +x "$hc_dir2/bin/gh"
eq "a held change with its own issue, and a free one, name nothing" "" "$(PATH="$hc_dir2/bin:$PATH" sh "$root/templates/scripts/ci/held-change-audit.sh")"
# A green, unheld change that has not landed in half an hour is named by the audit (#2398).
eq "the project's copy of the green-stuck audit is the template's" "same" "$(cmp -s "$root/templates/scripts/ci/green-stuck-audit.sh" "$root/../scripts/ci/green-stuck-audit.sh" && echo same || echo differ)"
eq "the audit calls it, in the workflow and its template alike" "2 2" "$(grep -c 'green-stuck-audit.sh' "$root/../scripts/ci/nightly-audit.sh") $(grep -c 'green-stuck-audit.sh' "$root/templates/scripts/ci/nightly-audit.sh")"
eq "the plugin owns the green-stuck script" "1" "$(grep -c '^scripts/ci/green-stuck-audit.sh$' "$root/templates/OWNED.txt")"
gs_dir=$(mktemp -d); mkdir -p "$gs_dir/bin"
cat > "$gs_dir/bin/gh" <<'GSEOF'
#!/bin/sh
case "$*" in
  *"/pulls?"*) printf '931\tfree\tCloses #1\n932\tfree\tCloses #2\n933\theld\tCloses #3\n934\tfree\tCloses #4\n' ;;
  *"/pulls/931"*) echo sha931 ;;
  *"/pulls/932"*) echo sha932 ;;
  *"/pulls/934"*) echo sha934 ;;
  *"sha931/check-runs"*) printf 'completed\tsuccess\t2026-11-22T21:43:00Z\ncompleted\tskipped\t2026-11-22T21:40:00Z\n' ;;
  *"sha932/check-runs"*) printf 'completed\tsuccess\t2026-11-22T22:50:00Z\n' ;;
  *"sha934/check-runs"*) printf 'completed\tsuccess\t2026-11-22T21:00:00Z\ncompleted\tfailure\t2026-11-22T21:05:00Z\n' ;;
esac
GSEOF
chmod +x "$gs_dir/bin/gh"
gs_now=$(date -u -d 2026-11-22T22:52:00Z +%s)
eq "a change green for over thirty minutes is named with its minutes; a fresh, a held and a red one are not" "#931: green for 69 minutes and not landed." "$(PATH="$gs_dir/bin:$PATH" GREEN_STUCK_NOW=$gs_now sh "$root/templates/scripts/ci/green-stuck-audit.sh")"
au_line='Issues still open and labeled ready after their PR merged: - #1273 (merged in #1385) - #1364 (merged in #1385) - #1340 (merged in #1385)'
eq "an audit comment of only stale entries names the merged pull requests once" "1385" "$(audit_stale_prs "$au_line")"
eq "any other audit comment names none" "" "$(audit_stale_prs 'Open issues with no State label: - #12 Issues still open and labeled ready after their PR merged: - #4 (merged in #30)')"
eq "every one said Part of: the audit's line is no goal" "yes" "$(audit_only_part_of "$au_line" "$(printf '1385\tPart of #1273. Part of #1364 and #1340. Closes #1380.\n')")"
eq "one the pull request closed is still a goal" "no" "$(audit_only_part_of "$au_line" "$(printf '1385\tPart of #1273 and #1364. Closes #1340.\n')")"
eq "a body the plan could not read is still a goal" "no" "$(audit_only_part_of "$au_line" '')"
eq "plan.sh drops an audit line of only Part of entries" "1 1" "$(grep -c 'audit_unless_part_of "\$al_last"' "$root/scripts/drive/plan-read-lib.sh") $(grep -c 'audit_last_line "\$facts"' "$root/scripts/drive/plan.sh")"

