section 'a red change whose closing issue carries a live claim is shown as worked on, with no fix goal (#5834)'
# The case: two red changes in one tick, each one's closing issue held by another starter's live claim; the plan proposed a fix
# agent for both, each agent's claim was refused and each stopped having built nothing (Maya's rooftop-garden app).
. "$root/scripts/drive/claim-lib.sh"; . "$root/scripts/drive/claimed-lib.sh"; . "$root/scripts/drive/drive-lib.sh"
fc_t=$(printf '\t'); fc_us=$(printf '\037'); fc_now=1800000000
fc_snap="pr${fc_t}41${fc_t}Watering reminders${fc_t}red${fc_t}mergeable${fc_t}app${fc_t}1${fc_t}no${fc_t}no${fc_t}no${fc_t}none
pr${fc_t}42${fc_t}Bed photos${fc_t}red${fc_t}mergeable${fc_t}app${fc_t}1${fc_t}no${fc_t}no${fc_t}no${fc_t}none"
fc_list="41${fc_us}issue-300${fc_us}aaa${fc_us}${fc_us}${fc_us}300
42${fc_us}issue-301${fc_us}bbb${fc_us}${fc_us}${fc_us}301"
fc_live="300${fc_t}901${fc_t}$((fc_now - 600))${fc_t}Claim: other-1${fc_t}"
fc_free="301${fc_t}902${fc_t}$((fc_now - 600))${fc_t}Claim: gone-1${fc_t}
301${fc_t}903${fc_t}$((fc_now - 300))${fc_t}Claim released: gone-1${fc_t}"
fc_goals() { propose_round "$(claimed_reds "$fc_snap" "$fc_list" "$1")" 4 4 2 | grep -E '^(fix-pr|busy) '; }

eq "an issue with a live claim is named, one released or past its limit is not" "300" "$(claimed_issues "$fc_live
$fc_free" "$fc_now" 14400)"
eq "a claim whose run has ended holds nothing" "" "$(claimed_issues "300${fc_t}901${fc_t}$((fc_now - 600))${fc_t}Claim: other-1${fc_t}777" "$fc_now" 14400 777)"
eq "with a live claim on its closing issue, the change shows as worked on and gets no fix goal" "0 1" "$(fc_goals 300 | grep -c '^fix-pr 41') $(fc_goals 300 | grep -c "^busy 41${fc_t}Watering reminders${fc_t}another starter")"
eq "with no claim, the change keeps its fix goal and is not shown as worked on" "1 0" "$(fc_goals '' | grep -c '^fix-pr 41') $(fc_goals '' | grep -c '^busy 41')"
eq "only the claimed change is left out: its neighbour with no live claim still gets its fix goal" "1" "$(fc_goals 300 | grep -c '^fix-pr 42')"
eq "a claim on the change's own number counts the same" "0" "$(fc_goals 42 | grep -c '^fix-pr 42')"
eq "a held red change is left as it was" "$fc_snap" "$(claimed_reds "$(printf '%s\n' "$fc_snap" | sed 's/\tno\tno\tno\tnone/\tyes\tno\tno\tnone/')" "$fc_list" 300 | sed 's/\tyes\tno\tno\tnone/\tno\tno\tno\tnone/')"
eq "plan.sh reads the claims of red changes before it proposes" "1" "$(grep -c 'plan_red_claimed' "$root/scripts/drive/plan.sh")"
block_end
