section 'a look short of time proposes no landing, and a batch member is never landed by hand (drive, #4225)'
. "$root/scripts/drive/round-lib.sh"; . "$root/scripts/drive/landing-unread-lib.sh"
# Maya's rooftop-garden app: three green changes that are already members of the open batch, whose checks still run.
ll_round=$(printf 'merge-batch 41 42 45\nstop: proposal ready for approval\n')
ll_after=$(landing_unread "$ll_round")
eq "a look short of time proposes no merge for green changes" "0" "$(printf '%s\n' "$ll_after" | grep -c '^merge')"
eq "it says why, naming the changes" "1" "$(printf '%s\n' "$ll_after" | grep -c '^landing 41 42 45: .*ran short of time before it read')"
eq "the stop line stays last" "stop: proposal ready for approval" "$(printf '%s\n' "$ll_after" | tail -n 1)"
eq "a round with nothing to land comes back as it was" "fix-pr 7" "$(landing_unread 'fix-pr 7')"
eq "single merge goals are dropped too" "0" "$(landing_unread "$(printf 'merge 41\nmerge 42\n')" | grep -c '^merge')"
# A look that did read the batch lists its members as already landing, never as a merge.
ll_read=$(landing_goals "$ll_round" "$(printf '41\t3\n42\t3\n45\t3\n')" 15 900 "41 42 45" "" "")
eq "members of the open batch are listed as already landing" "landing 41 42 45: members of the queue batch (pull request 900) already landing; no drain is proposed" "$(printf '%s\n' "$ll_read" | grep '^landing')"
eq "and no merge or drain goal is left" "0" "$(printf '%s\n' "$ll_read" | grep -c '^\(merge\|drain\)')"
eq "plan.sh drops the landing goals when it runs short of time" "1" "$(grep -c 'landing_unread "$round"' "$root/scripts/drive/plan.sh")"
# A change the open batch already carries is never brought up to date by a second agent (#6834).
mm_tab=$(printf '\t')
mm_round=$(printf 'merge-main 41\tWatering schedule page\nfix-pr 7\tHarvest list\nstop: proposal ready for approval\n')
mm_after=$(merge_main_unread "$mm_round")
eq "a look short of time proposes no merge-main goal" "0" "$(printf '%s\n' "$mm_after" | grep -c '^merge-main')"
eq "it says the change waits for the next look" "1" "$(printf '%s\n' "$mm_after" | grep -c "^busy 41${mm_tab}Watering schedule page${mm_tab}.*waits for the next look")"
eq "other goals and the stop line are kept" "fix-pr 7${mm_tab}Harvest list" "$(printf '%s\n' "$mm_after" | sed -n 2p)"
eq "a round with no merge-main goal comes back as it was" "fix-pr 7" "$(merge_main_unread 'fix-pr 7')"
eq "plan.sh drops merge-main goals when it runs short of time" "1" "$(grep -c 'merge_main_unread "$round"' "$root/scripts/drive/plan.sh")"
