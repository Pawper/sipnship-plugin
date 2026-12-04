section 'the plan reads what an agent said is left of an issue (drive)'
. "$root/scripts/drive/left-lib.sh"
lf_settle='Pull request #12 merged without closing this issue, so it is back to Ready; nobody is on it now.'
lf_tab=$(printf '\t')
eq "an issue no merged pull request worked on says nothing" "" "$(left_comments_say 'Watering schedule shows the wrong day')"
eq "a merged pull request with no note says nothing: an issue is never read as partly landed" "" "$(left_comments_say "Started on the rooftop sensors\\n$lf_settle")"
eq "a note in the fixed form says what is left and where" "left${lf_tab}the soil probe page${lf_tab}plugin, ci" "$(left_comments_say "$lf_settle
Done the sensors.\\nLeft: the soil probe page | areas: plugin, ci")"
eq "a note with no areas still says what is left" "left${lf_tab}the soil probe page${lf_tab}" "$(left_comments_say "$lf_settle
Left: the soil probe page")"
eq "the newest note wins" "left${lf_tab}the planter map${lf_tab}plugin" "$(left_comments_say "Left: the soil probe page | areas: ci
Left: the planter map | areas: plugin")"
eq "a pull request merged after the note leaves the note as it was" "left${lf_tab}the soil probe page${lf_tab}ci" "$(left_comments_say "Left: the soil probe page | areas: ci
$lf_settle")"
eq "a title says what is left, or nothing" "Water the beds (left: the soil probe page)|Water the beds" "$(left_title 'Water the beds' "left${lf_tab}the soil probe page${lf_tab}plugin")|$(left_title 'Water the beds' '')"
lf_areas='# areas
plugin          plugin/
ci              scripts/ .github/
design-system   design/tokens.json'
eq "a note's areas become the first path of each area" "plugin/,scripts/" "$(left_areas_files "left${lf_tab}x${lf_tab}Plugin, CI" "$lf_areas")"
eq "a note with no areas places nothing" "" "$(left_areas_files "left${lf_tab}x${lf_tab}" "$lf_areas")"
eq "the plan reads the note once per ready issue, and the skill tells agents to leave it" "1 1 1" "$(grep -c 'left_say=$(left_comments_say' "$root/scripts/drive/left-lib.sh") $(grep -c 'Left: <what is still to build> | areas: <area names>' "$root/skills/project-drive/SKILL.md") $(grep -c 'plan_stage "board read"' "$root/scripts/drive/plan.sh")"

# #3290: a note that says what is left can also say that part waits on another issue; an agent started on it
# would build against a design nobody has approved. Maya's rooftop-garden app: the bed-count page's note says
# the rest waits on the watering-frequency decision.
eq "no left note names no wait" "" "$(left_wait_ref '')"
eq "a note with no dependency names no wait" "" "$(left_wait_ref "left${lf_tab}the bed count page${lf_tab}")"
eq "'waits on #N' names the issue" "52" "$(left_wait_ref "left${lf_tab}the bed count page waits on #52${lf_tab}")"
eq "'built once #N is answered' names the issue too" "52" "$(left_wait_ref "left${lf_tab}the bed count page, built once #52 is answered${lf_tab}")"
lw_facts_waiting=$(printf 'issue\t52\tHow often may beds be watered?\tstate:waiting-on-owner\t2026-01-01\t\t\t\n')
lw_facts_ready=$(printf 'issue\t52\tHow often may beds be watered?\tstate:ready\t2026-01-01\t\t\t\n')
lw_left=$(printf 'left\tthe bed count page, built once #52 is answered\t')
lw_hold() { ( num=41; title="Bed counts"; left_say=$1; facts=$2; reasons=""; left_wait_hold && printf '%s\n' "$reasons" ); }
eq "a part left that waits on an issue itself waiting on the owner is held on it, not dispatched" "hold${lf_tab}41${lf_tab}Bed counts${lf_tab}Waits on your answer on \"How often may beds be watered?\" (after: 52)" "$(lw_hold "$lw_left" "$lw_facts_waiting")"
eq "a part left that waits on an issue not waiting on the owner is not held by this check" "" "$(lw_hold "$lw_left" "$lw_facts_ready")"
eq "a note with no dependency holds nothing" "" "$(lw_hold "$(printf 'left\tthe bed count page\t')" "$lw_facts_waiting")"
eq "an issue whose note names itself is not held on itself" "" "$( ( num=52; title="x"; left_say=$lw_left; facts=$lw_facts_waiting; reasons=""; left_wait_hold && printf '%s\n' "$reasons" ) )"
eq "the plan checks a part-left issue's own wait right after the design and draft holds" "1" "$(grep -c 'held_draft_hold && continue; left_wait_hold && continue' "$root/scripts/drive/plan.sh")"

# An issue the owner just answered leads the next round by itself, with no second press (#2079).
eq "an issue with no comments, or none that answered, leads nothing" "no|no" "$(answer_leads '')|$(answer_leads 'Started on the rooftop sensors')"
eq "a question with no answer yet leads nothing" "no" "$(answer_leads "Keep a year of watering history, or ninety days?\\n1. A year. Recommended.
2. Ninety days.")"
eq "the newest comment answering the ask leads the round" "yes" "$(answer_leads "Keep a year of watering history, or ninety days?\\n1. A year. Recommended.
maya answered on the dashboard: A year.\\nBuilder answer: #214 choice 1 by maya")"
eq "one of many decisions, the last answered, still leads" "yes" "$(answer_leads "maya answered decision 3 on the dashboard: Yes.\\nBuilder answer: #230 choice 2 by maya ask 123 decision 3")"
eq "a later comment with no answer of its own closes the lead" "no" "$(answer_leads "maya answered on the dashboard: A year.\\nBuilder answer: #214 choice 1 by maya
An agent started on this now.")"
eq "an answered ready issue is wired to lead the next round like an asked one, with no second press" "1 1 1 1 2" "$(grep -c '^answer_leads()' "$root/scripts/drive/left-lib.sh") $(grep -c 'ready_answer_led=$(answer_leads' "$root/scripts/drive/left-lib.sh") $(grep -c '^answer_lead_apply()' "$root/scripts/drive/left-lib.sh") $(grep -c 'answer_lead_apply "$num" "$asked"' "$root/scripts/drive/plan.sh") $(grep -c 'answer_led_notes' "$root/scripts/drive/plan.sh")"

