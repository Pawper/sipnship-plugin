section 'a red or conflicting change whose closing issue carries a plain taken note gets no fix or merge-main goal (#5847)'
# The case: Maya's rooftop-garden app has a red change whose issue a session took by hand; the plan offered a fix agent, the claim
# refused it ("Marked as taken"), and the goal came back at every look.
. "$root/scripts/drive/claim-lib.sh"; . "$root/scripts/drive/taken-lib.sh"; . "$root/scripts/drive/drive-lib.sh"
tk_t=$(printf '\t'); tk_us=$(printf '\037'); tk_now=1800000000
tk_snap="pr${tk_t}41${tk_t}Watering reminders${tk_t}red${tk_t}mergeable${tk_t}app${tk_t}1${tk_t}no${tk_t}no${tk_t}no${tk_t}none
pr${tk_t}42${tk_t}Bed photos${tk_t}red${tk_t}mergeable${tk_t}app${tk_t}1${tk_t}no${tk_t}no${tk_t}no${tk_t}none
pr${tk_t}43${tk_t}Harvest log${tk_t}green${tk_t}conflicting${tk_t}app${tk_t}0${tk_t}no${tk_t}no${tk_t}no${tk_t}none
pr${tk_t}44${tk_t}Seed list${tk_t}green${tk_t}conflicting${tk_t}app${tk_t}0${tk_t}no${tk_t}no${tk_t}no${tk_t}none"
tk_list="41${tk_us}issue-300${tk_us}aaa${tk_us}${tk_us}${tk_us}300
42${tk_us}issue-301${tk_us}bbb${tk_us}${tk_us}${tk_us}301
43${tk_us}issue-302${tk_us}ccc${tk_us}${tk_us}${tk_us}302
44${tk_us}issue-303${tk_us}ddd${tk_us}${tk_us}${tk_us}303"
tk_held="300${tk_t}12${tk_t}Taken by the coordinator's session.
302${tk_t}0${tk_t}Taken by the coordinator's session (no round should start this)"
tk_goals() { propose_round "$(taken_reds "$tk_snap" "$tk_list" "$1")" 4 4 2 | grep -E '^(fix-pr|merge-main|busy) '; }

eq "with a taken note on its closing issue, the red change gets no fix goal and shows one line saying why" "0 1" "$(tk_goals "$tk_held" | grep -c '^fix-pr 41') $(tk_goals "$tk_held" | grep -c "^busy 41${tk_t}Watering reminders${tk_t}its issue is marked as taken")"
eq "a red change whose issue is not taken keeps its fix goal" "1" "$(tk_goals "$tk_held" | grep -c '^fix-pr 42')"
eq "a conflicting change whose issue is taken gets no merge-main goal, and its neighbour keeps one" "0 1" "$(tk_goals "$tk_held" | grep -c '^merge-main 43') $(tk_goals "$tk_held" | grep -c '^merge-main 44')"
eq "with no note anywhere nothing changes" "$tk_snap" "$(taken_reds "$tk_snap" "$tk_list" "")"
# A change that only says "Part of #304: what is left" (the eighth field) is held by that issue's note too (#6885).
tk_psnap="pr${tk_t}45${tk_t}Rain gauge${tk_t}red${tk_t}mergeable${tk_t}app${tk_t}1${tk_t}no${tk_t}no${tk_t}no${tk_t}none"
tk_plist="45${tk_us}issue-304${tk_us}eee${tk_us}${tk_us}${tk_us}${tk_us}304${tk_us}304"
tk_note="304${tk_t}12${tk_t}Taken by the coordinator's session."
tk_part() { propose_round "$(taken_reds "$tk_psnap" "$tk_plist" "$1")" 4 4 2 | grep -E '^(fix-pr|merge-main|busy) '; }
eq "a red change that is part of a taken issue gets no fix goal, and the line says who has it" "0 1" "$(tk_part "$tk_note" | grep -c '^fix-pr 45') $(tk_part "$tk_note" | grep -c "^busy 45${tk_t}Rain gauge${tk_t}its issue is marked as taken (Taken by the coordinator's session.)")"
eq "and keeps it with no note" "1" "$(tk_part "" | grep -c '^fix-pr 45')"
eq "the plan reads the notes before it proposes" "1" "$(grep -c 'plan_red_taken' "$root/scripts/drive/plan.sh")"
eq "the quick look for owed fix agents reads the notes the same way" "1" "$(grep -c 'taken_reds' "$root/scripts/drive/fix-owed.sh")"
block_end
