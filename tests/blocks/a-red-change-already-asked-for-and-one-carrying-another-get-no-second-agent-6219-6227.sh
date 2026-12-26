section 'a red change an agent was asked for, and one that carries another change, get no second agent (#6219, #6227)'
# Maya's rooftop-garden app. "Watering reminders" was red and its fix agent had been asked for; the plan proposed another.
# "Bed photos" was brought up ahead of "Shade map", so it carries its commits: Shade map is red and Bed photos conflicts with
# main, and two agents would have resolved the same conflicts side by side.
. "$root/scripts/drive/claim-lib.sh"; . "$root/scripts/drive/claimed-lib.sh"; . "$root/scripts/drive/drive-lib.sh"
ar_t=$(printf '\t'); ar_now=1800000000
ar_snap="pr${ar_t}41${ar_t}Watering reminders${ar_t}red${ar_t}mergeable${ar_t}app${ar_t}1${ar_t}no${ar_t}no${ar_t}no${ar_t}none
pr${ar_t}42${ar_t}Bed photos${ar_t}red${ar_t}mergeable${ar_t}app${ar_t}1${ar_t}no${ar_t}no${ar_t}no${ar_t}none"
ar_goals() { propose_round "$(red_asked_reds "$ar_snap" "$1" "$ar_now" 14400)" 4 4 2 | grep -E '^(fix-pr|busy) '; }

eq "a red change asked for after its last push is shown as worked on, with no fix goal" "0 1" "$(ar_goals "41${ar_t}$((ar_now - 600))${ar_t}$((ar_now - 1800))" | grep -c '^fix-pr 41') $(ar_goals "41${ar_t}$((ar_now - 600))${ar_t}$((ar_now - 1800))" | grep -c "^busy 41${ar_t}Watering reminders${ar_t}an agent was already asked")"
eq "its neighbour with no note keeps its fix goal" "1" "$(ar_goals "41${ar_t}$((ar_now - 600))${ar_t}$((ar_now - 1800))" | grep -c '^fix-pr 42')"
eq "a push newer than the note puts it back as owed" "1" "$(ar_goals "41${ar_t}$((ar_now - 600))${ar_t}$((ar_now - 60))" | grep -c '^fix-pr 41')"
eq "a note gone stale past the usual bound puts it back as owed" "1" "$(ar_goals "41${ar_t}$((ar_now - 15000))${ar_t}$((ar_now - 16000))" | grep -c '^fix-pr 41')"
eq "a held change keeps its row" "$ar_snap" "$(red_asked_reds "$(printf '%s\n' "$ar_snap" | sed 's/\tno\tno\tno\tnone/\tyes\tno\tno\tnone/')" "41${ar_t}$((ar_now - 600))${ar_t}$((ar_now - 1800))" "$ar_now" 14400 | sed 's/\tyes\tno\tno\tnone/\tno\tno\tno\tnone/')"

# A fake gh answers the compare: change 52's head carries change 51's.
cc_dir=$SUITE_TMP_ROOT/carried-6227; mkdir -p "$cc_dir/bin"
cat > "$cc_dir/bin/gh" <<'CCGHEOF'
#!/bin/sh
shift
for a in "$@"; do case "$a" in repos/*) url=$a ;; esac; done
case "$url" in
  *"/compare/sha51...sha52"*) echo sha51 ;;
  *"/compare/"*) echo other ;;
esac
CCGHEOF
chmod +x "$cc_dir/bin/gh"
cc_snap="pr${ar_t}51${ar_t}Shade map${ar_t}red${ar_t}mergeable${ar_t}app${ar_t}1${ar_t}no${ar_t}no${ar_t}no${ar_t}none
pr${ar_t}52${ar_t}Bed photos${ar_t}green${ar_t}conflicting${ar_t}app${ar_t}0${ar_t}no${ar_t}no${ar_t}no${ar_t}none
pr${ar_t}53${ar_t}Seed list${ar_t}red${ar_t}mergeable${ar_t}app${ar_t}1${ar_t}no${ar_t}no${ar_t}no${ar_t}none"
cc_shas="51${ar_t}sha51
52${ar_t}sha52
53${ar_t}sha53"
cc_goals() { propose_round "$1" 4 4 2 | grep -E '^(fix-pr|merge-main|busy) ' | cut -f1; }
cc_plan() { (PATH="$cc_dir/bin:$PATH"; pr_shas=$cc_shas; plan_carried "$cc_snap"); }

eq "a change holds another's commits only when the other is its merge base" "yes no" "$(PATH="$cc_dir/bin:$PATH"; carries_commits sha52 sha51) $(PATH="$cc_dir/bin:$PATH"; carries_commits sha51 sha52)"
eq "without the pairing, the plan sends an agent to each of the three" "fix-pr 51
fix-pr 53
merge-main 52" "$(cc_goals "$cc_snap")"
eq "with it, the carried change keeps its goal and the carrying one is shown as worked on, one goal for the pair" "fix-pr 51
fix-pr 53
busy 52" "$(cc_goals "$(cc_plan)")"
eq "the carrying change names the one it carries" "1" "$(cc_plan | grep -c 'it carries the commits of “Shade map” (change #51)')"
eq "a carried change that is not owed an agent leaves the carrying one as it was" "merge-main 52" "$(cc_goals "$(printf '%s\n' "$cc_snap" | sed '/\t51\t/d;/\t53\t/d')")"
eq "plan.sh reads both before it proposes" "1 1" "$(grep -c 'plan_red_asked' "$root/scripts/drive/plan.sh") $(grep -c 'plan_carried' "$root/scripts/drive/plan.sh")"
cw() { (PATH="$cc_dir/bin:$PATH"; us=$(printf '\037'); tab=$ar_t; stood=""; fo_pair=$1; list="51${us}sha51
52${us}sha52"; rows="52${tab}yes
"; carried_waits; printf '%s|%s' "$(printf '%s' "$rows" | cut -f1)" "$(printf '%s' "$stood" | grep -c '^fix-waits 52: ')"); }
eq "fix-owed.sh sends no agent for the carrying change while the carried one has one" "|1" "$(cw 51)"
eq "with nobody on the pair but it, the carrying change keeps its agent" "52|0" "$(cw '')"
eq "fix-owed.sh runs the pairing before it names who is owed" "1" "$(grep -c 'carried_waits' "$root/scripts/drive/fix-owed.sh")"
block_end
