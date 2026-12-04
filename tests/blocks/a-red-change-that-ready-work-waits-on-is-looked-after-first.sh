section 'a red change that ready work waits on is looked after first, and its waiting cards say so (#2445)'
# The case: Monday 2:41 PM, a change opened at 2:28 PM went red on two checks while others still ran, its agent had freed its claim,
# and the round of 2:35 PM held eight ready issues behind it and started nothing (fixtures/red-wait, Maya's rooftop-garden app).
. "$root/scripts/drive/plan-green-lib.sh"; . "$root/scripts/drive/red-wait-lib.sh"; . "$root/scripts/drive/wake-lib.sh"
rw_t=$(printf '\t'); rw_fix="$root/tests/fixtures/red-wait"
rw_round=$(cat "$rw_fix/round.txt"); rw_snap=$(cat "$rw_fix/snapshot.tsv"); rw_pulls=$(cat "$rw_fix/pulls.tsv")
eq "eight held issues wait on the change that closes issue 300, counted from the plan's lines and from the published round file" "8 8" "$(red_waiters "$rw_round" 300) $(red_waiters "$(cat "$rw_fix/round-file.txt")" "300,9")"
eq "a change nothing waits on has none waiting" "0" "$(red_waiters "$rw_round" 310)"
eq "the red change nobody is on and eight issues wait on is named, with how many" "560${rw_t}Bed photos in the reminder list${rw_t}8" "$(red_wait_goal "$rw_snap" "$rw_pulls" "$rw_round")"
rw_led=$(red_wait_lead "$rw_round" "$rw_snap" "$rw_pulls")
eq "its fix agent leads the round, ahead of any new work, and says why" "fix-pr 560${rw_t}Bed photos in the reminder list${rw_t}First: 8 ready issues wait on it, and it is red with nobody on it; a fix agent goes ahead of any new work" "$(printf '%s\n' "$rw_led" | sed -n 1p)"
eq "the busy line that waited on its other checks is gone, and every other line stays" "0 1 8" "$(printf '%s\n' "$rw_led" | grep -c '^busy 560') $(printf '%s\n' "$rw_led" | grep -c '^merge 561') $(printf '%s\n' "$rw_led" | grep -c '^hold ')"
eq "a held change, one an agent is on (a recent push) and a change with nothing waiting are not led" "" "$(red_wait_goal "$(printf '%s\n' "$rw_snap" | sed 's/\tno\tno\tyes\tnone/\tyes\tno\tyes\tnone/')" "$rw_pulls" "$rw_round")$(red_wait_goal "$(printf '%s\n' "$rw_snap" | sed 's/\tno\tno\tyes\tnone/\tno\tyes\tyes\tnone/')" "$rw_pulls" "$rw_round")$(red_wait_goal "$rw_snap" "$rw_pulls" "hold 301${rw_t}T${rw_t}Waits (after: 99)")"
eq "a round with nothing waiting on a red change passes unchanged" "$rw_round" "$(red_wait_lead "$rw_round" "$rw_snap" "$(printf '560\tno\t999\n')")"
eq "when everything ready waits on that one change the round says so in one line, with whose turn it is" 'stall: every ready issue (8) waits on "Bed photos in the reminder list", which is red with nobody on it; your drive sends a fix agent to it first, and nothing is owed by you' "$(red_wait_stall "$(printf '%s\n' "$rw_round" | grep -v '^merge')" "$rw_snap" "$rw_pulls" 'stall: old')"
eq "with work to dispatch, or when not everything waits on it, the plan's own stall line stands" "stall: old stall: old" "$(red_wait_stall "$(printf 'dispatch 5\n%s\n' "$rw_round")" "$rw_snap" "$rw_pulls" 'stall: old') $(red_wait_stall "$(printf '%s\nhold 400%sT%sWaits on your answer\n' "$(printf '%s\n' "$rw_round" | grep -v '^merge')" "$rw_t" "$rw_t")" "$rw_snap" "$rw_pulls" 'stall: old')"
eq "one check failed while others still run is a failure" "yes no no" "$(any_failed "completed${rw_t}failure
in_progress${rw_t}") $(any_failed "completed${rw_t}success
in_progress${rw_t}") $(any_failed '')"
rw_now=1800000000
rw_rows="61${rw_t}yes${rw_t}no${rw_t}$((rw_now - 30))${rw_t}${rw_t}8
62${rw_t}yes${rw_t}no${rw_t}$((rw_now - 150))${rw_t}${rw_t}2
63${rw_t}yes${rw_t}no${rw_t}$((rw_now - 150))${rw_t}${rw_t}0
64${rw_t}yes${rw_t}no${rw_t}$((rw_now - 400))${rw_t}${rw_t}0"
eq "the more issues wait on a red change, the sooner its fix agent goes, and the one most wait on first" "fix-agent 61
fix-agent 62
fix-agent 64" "$(wake_fix_owed "$rw_now" "$rw_rows")"
eq "a change nothing waits on keeps its five minutes, and a held one is never owed" "fix-agent 64" "$(wake_fix_owed "$rw_now" "63${rw_t}yes${rw_t}no${rw_t}$((rw_now - 150))${rw_t}${rw_t}0
64${rw_t}yes${rw_t}no${rw_t}$((rw_now - 400))${rw_t}${rw_t}0
65${rw_t}yes${rw_t}yes${rw_t}$((rw_now - 400))${rw_t}${rw_t}9")"
eq "fix-owed.sh reads the last round's holds and the failed check while others run, and plan.sh leads with the fix agent and names the stall" "1 1 1 1" "$(grep -c 'red_waiters' "$root/scripts/drive/fix-owed.sh") $(grep -c 'any_failed' "$root/scripts/drive/fix-owed.sh") $(grep -c 'red_wait_lead' "$root/scripts/drive/plan.sh") $(grep -c 'red_wait_stall' "$root/scripts/drive/plan.sh")"
block_end
