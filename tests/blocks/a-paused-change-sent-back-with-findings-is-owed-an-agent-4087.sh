section 'a paused change sent back with findings is owed an agent, and a send that cannot happen says why (#4087)'
# A reader who did not write a change pauses it and leaves a "Findings:" note. Paused means it joins no batch, never that
# nobody may mend it, so the look owes it one agent, once, whatever its checks say.
. "$root/scripts/drive/fix-side-lib.sh"
fo_t=$(printf '\t')
fo_notes=$(printf '1000%sFindings: the seed list drops a bed when two share a name; watering never runs on Sundays\n1500%sLooks good so far\n' "$fo_t" "$fo_t")
eq "the newest findings note newer than the last push is read, its label taken off" "1000${fo_t}the seed list drops a bed when two share a name; watering never runs on Sundays" "$(findings_of "$fo_notes" 900)"
eq "a push after the findings means it was mended: none owed" "" "$(findings_of "$fo_notes" 1200)"
eq "a change with no findings note is paused on purpose: none owed" "" "$(findings_of "$(printf '1000%sPaused so it waits for Maya\n' "$fo_t")" 0)"
fo_f=$(findings_of "$fo_notes" 900)
eq "a paused, green change with findings and nobody on it is owed one agent, with the findings as its brief" "fix-findings 77: the seed list drops a bed when two share a name; watering never runs on Sundays" "$(findings_owed 77 "$fo_f" '' no)"
eq "none when an agent was asked after the findings, or somebody is on it" "" "$(findings_owed 77 "$fo_f" 1100 no)$(findings_owed 77 "$fo_f" '' yes)"
eq "an agent asked before the findings does not count: the findings are new" "fix-findings 77: the seed list drops a bed when two share a name; watering never runs on Sundays" "$(findings_owed 77 "$fo_f" 950 no)"
eq "set -e: nothing owed is no failure" "0" "$(sh -e -c '. "$1"; findings_owed 7 "" "" no; findings_of "" 0' sh "$root/scripts/drive/fix-side-lib.sh" >/dev/null; echo $?)"
# "Send an agent" that cannot be done names the reason in plain words.
eq "no agent free, the round's limit, a claim held, the branch missing: each in plain words" "no agent is free right now, so none could be sent; ask again in a few minutes|the round is at its limit of 4 agents at once, so none could be sent until one finishes|another agent holds a claim on it (claimed 9:05 AM), so a second one was not sent|its branch is missing, so there is nothing for an agent to work on" "$(not_sent_reason busy)|$(not_sent_reason limit 4)|$(not_sent_reason claimed 'claimed 9:05 AM')|$(not_sent_reason branch)"
eq "fix-owed.sh reads a paused change's findings, and the wake passes the line on" "1 1" "$(grep -c 'findings_of "\$fnotes" "\$fpushed"' "$root/scripts/drive/fix-owed.sh") $(grep -c 'fix-conflict|fix-findings' "$root/scripts/drive/wake-check.sh")"
eq "the skill teaches the findings line and the plain reasons" "1 1" "$(grep -c 'fix-findings N: WORDS' "$root/skills/project-drive/SKILL.md") $(grep -c 'not_sent_reason KIND DETAIL' "$root/skills/project-drive/SKILL.md")"
