section 'one held issue leaves the rest of its unit to start (drive, #5522)'
# Maya's rooftop-garden app: a round approved a unit of four issues while another starter held the claim on one of them, so
# none of the four could start. The held issue is now left out, with one plain line, and the free ones start unless they
# share files with the held work.
. "$root/scripts/drive/claim-lib.sh"
. "$root/scripts/drive/claimed-lib.sh"
. "$root/scripts/drive/areas-lib.sh"
. "$root/scripts/drive/area-plan-lib.sh"
. "$root/scripts/drive/bundle-lib.sh"
. "$root/scripts/drive/guess-lib.sh"
. "$root/scripts/drive/fit-lib.sh"
. "$root/scripts/drive/clash-lib.sh"
oh_t=$(printf '\t')
oh_now=$(date +%s)
oh_facts=$(printf 'issue\t11\tWatering schedule\tstate:ready\t\t\nissue\t12\tShade map\tstate:ready\t\t\nissue\t13\tSeed list\tstate:ready\t\t\nissue\t14\tCompost log\tstate:in-progress\t\t\n')
oh_comments=$(printf '12\t901\t%s\tClaim: other-1\t\n13\t902\t%s\tClaim: gone-1\t\n13\t903\t%s\tClaim released: gone-1\t\n14\t904\t%s\tClaim: other-2\t\n' "$(( oh_now - 600 ))" "$(( oh_now - 900 ))" "$(( oh_now - 800 ))" "$(( oh_now - 60 ))")
eq "the plan holds a Ready issue a live claim holds, with a plain line, and no other" "hold${oh_t}12${oh_t}Shade map${oh_t}$(claimed_why)" "$(claimed_holds "$oh_facts" "$oh_comments" "$oh_now" 14400)"
eq "a claim whose run ended holds nothing" "" "$(claimed_holds "$oh_facts" "$(printf '12\t901\t%s\tClaim: other-1\t777\n' "$(( oh_now - 600 ))")" "$oh_now" 14400 "777")"
eq "a claim older than its time limit holds nothing" "" "$(claimed_holds "$oh_facts" "$(printf '12\t901\t%s\tClaim: other-1\t\n' "$(( oh_now - 20000 ))")" "$oh_now" 14400)"
# One pass for the whole board (#5997): a release counts only for its own issue, and the issues come in the board's order.
oh_two=$(printf '13\t911\t%s\tClaim: same-token\t\n11\t912\t%s\tClaim: same-token\t\n11\t913\t%s\tClaim released: same-token\t\n' "$(( oh_now - 60 ))" "$(( oh_now - 60 ))" "$(( oh_now - 30 ))")
eq "a release on one issue leaves the same token live on another" "13" "$(claimed_holds "$oh_facts" "$oh_two" "$oh_now" 14400 | cut -f2)"
eq "every live claim's issue is named, once" "13" "$(claimed_issues "$oh_two" "$oh_now" 14400)"
. "$root/scripts/drive/taken-lib.sh"
eq "a taken note holds its Ready issue with the words taken_why says, and no other" "hold${oh_t}11${oh_t}Watering schedule${oh_t}$(taken_why 1 'Taken by Maya.')
hold${oh_t}12${oh_t}Shade map${oh_t}$(taken_why 5 'Taken by Maya.')
hold${oh_t}13${oh_t}Seed list${oh_t}$(taken_why 0 'Taken by Maya, no round should start it')" "$(taken_holds "$oh_facts" "$(printf '11\t1\tTaken by Maya.\n12\t5\tTaken by Maya.\n13\t0\tTaken by Maya, no round should start it\n14\t2\tTaken by Maya.\n99\t2\tTaken by Maya.')")"
# The approval: a unit of four with one held.
oh_goals=$(printf 'dispatch 11 12 13 15\nmerge-main 40\n')
oh_out=$(drop_claimed "$oh_goals" "12" "")
eq "the free issues still start, as their own goal" "dispatch 11 13 15" "$(printf '%s\n' "$oh_out" | sed -n 1p)"
eq "one plain line says which was left out" "held: #12 is left out of dispatch #11, #12, #13, #15 because another starter is working on it now" "$(printf '%s\n' "$oh_out" | sed -n 2p)"
eq "other goals pass" "merge-main 40" "$(printf '%s\n' "$oh_out" | sed -n 3p)"
eq "a First: field stays with the free issues" "dispatch 11 13${oh_t}First: a fix for main" "$(drop_claimed "dispatch 11 12 13${oh_t}Titles${oh_t}First: a fix for main" "12" "" | sed -n 1p)"
eq "a goal with every issue held is held whole" "held: dispatch #12, #13 is held by another starter that is working on it now" "$(drop_claimed "dispatch 12 13" "12 13" "")"
eq "free issues that share files with the held work wait with it" "held: dispatch #11, #12 waits: #12 is held by another starter, and the rest shares files with that work" "$(drop_claimed "dispatch 11 12" "12" "11")"
eq "a goal with none held is untouched" "dispatch 11 13" "$(drop_claimed "dispatch 11 13" "12" "")"
