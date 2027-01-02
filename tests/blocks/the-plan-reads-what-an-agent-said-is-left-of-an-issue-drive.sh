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
lf_long=$(printf 'the soil probe page and the watering schedule %.0s' 1 2 3 4 5 6 7)
lf_t=$(left_title 'Water the beds (left: the planter map)' "left${lf_tab}${lf_long}${lf_tab}plugin")
eq "an old tail is replaced, a long remainder is cut, and the title stays under 256 characters" "1 yes" "$(printf '%s' "$lf_t" | grep -c -F '(left:') $([ ${#lf_t} -lt 256 ] && echo yes || echo no)"
lf_areas='# areas
plugin          plugin/
ci              scripts/ .github/
design-system   design/tokens.json'
eq "a note's areas become the first path of each area" "plugin/,scripts/" "$(left_areas_files "left${lf_tab}x${lf_tab}Plugin, CI" "$lf_areas")"
eq "a note with no areas places nothing" "" "$(left_areas_files "left${lf_tab}x${lf_tab}" "$lf_areas")"
eq "the plan reads the note once per ready issue, and the skill tells agents to leave it" "1 1 1" "$(grep -c 'say = left_say(notes)' "$root/scripts/drive/plan-ready-lib.sh") $(grep -c 'Left: <what is still to build> | areas: <area names>' "$root/skills/project-drive/SKILL.md") $(grep -c 'plan_stage "board read"' "$root/scripts/drive/plan.sh")"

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
. "$root/tests/plan-ready-case.sh"
lw_said='Left: the bed count page, built once #52 is answered'
lw_case() { plan_case "$(printf '%s\n%s\n' "$(prc_row "$1" 'Bed counts' 'Counts.')" "$2")" '' "$lw_said" | grep "^hold${lf_tab}$1${lf_tab}"; }
eq "a part left that waits on an issue itself waiting on the owner is held on it, not dispatched" "hold${lf_tab}41${lf_tab}Bed counts (left: the bed count page, built once #52 is answered)${lf_tab}Waits on your answer on \"How often may beds be watered?\" (after: 52)" "$(lw_case 41 "$lw_facts_waiting")"
eq "a part left that waits on another open issue is held until it closes (#6019)" "1" "$(lw_case 41 "$lw_facts_ready" | grep -c 'Waits for "How often may beds be watered?" to land (after: 52)')"
eq "an issue whose note names itself is not held on itself" "" "$(lw_said='Left: the rows, after #41'; lw_case 41 '')"

# #6204: the status note's own "Waits on: #N" line holds the issue while #N is open, and ends when it closes.
lw_status='<!-- sipnship-status -->\n- Waits on: #52'
lw_scase() { lw_said=$lw_status; lw_case 41 "$1"; }
eq "a status note that waits on an open issue holds it, in those words" "1" "$(lw_scase "$lw_facts_ready" | grep -c 'Waits for "How often may beds be watered?" to land (after: 52)')"
eq "the hold ends when that issue is closed" "0" "$(lw_scase '' | grep -c 'after: 52')"

# #7174: the same wait said in a sentence holds the issue too, and is never proposed while what it waits on is open.
eq "a status note saying it waits on #N holds the issue while #N is open" "1" "$(lw_said='<!-- sipnship-status -->\nNothing built. It waits on #52.'; lw_case 41 "$lw_facts_ready" | grep -c 'after: 52')"
eq "the hold ends when that issue is closed, and the issue is a unit again" "0" "$(lw_said='<!-- sipnship-status -->\nNothing built. It waits on #52.'; lw_case 41 '' | grep -c 'after: 52')"
eq "a status note that says it no longer waits holds nothing" "0" "$(lw_said='<!-- sipnship-status -->\nIt no longer waits on #52.'; lw_case 41 "$lw_facts_ready" | grep -c 'after: 52')"
eq "a status note saying the fix is an open change waiting to land holds the issue while that change is open" "1" "$(lw_said='<!-- sipnship-status -->\nThe fix is an open change, #77, waiting to land.'; plan_case "$(prc_row 41 'Bed counts' 'Counts.')" "$(printf '77\037feature\037abc\037\037\0373\037')" "$lw_said" | grep -c 'Waits for change 77 to land')"

# An issue the owner just answered leads the next round by itself, with no second press (#2079).
eq "an issue with no comments, or none that answered, leads nothing" "no|no" "$(answer_leads '')|$(answer_leads 'Started on the rooftop sensors')"
eq "a question with no answer yet leads nothing" "no" "$(answer_leads "Keep a year of watering history, or ninety days?\\n1. A year. Recommended.
2. Ninety days.")"
eq "the newest comment answering the ask leads the round" "yes" "$(answer_leads "Keep a year of watering history, or ninety days?\\n1. A year. Recommended.
maya answered on the dashboard: A year.\\nBuilder answer: #214 choice 1 by maya")"
eq "one of many decisions, the last answered, still leads" "yes" "$(answer_leads "maya answered decision 3 on the dashboard: Yes.\\nBuilder answer: #230 choice 2 by maya ask 123 decision 3")"
eq "a later comment with no answer of its own closes the lead" "no" "$(answer_leads "maya answered on the dashboard: A year.\\nBuilder answer: #214 choice 1 by maya
An agent started on this now.")"
eq "an answered ready issue is wired to lead the next round like an asked one, with no second press" "1 1 1" "$(grep -c '^answer_leads()' "$root/scripts/drive/left-lib.sh") $(grep -c 'read && answer_leads(notes)' "$root/scripts/drive/plan-ready-lib.sh") $(grep -c 'answer_led_notes' "$root/scripts/drive/plan.sh")"


# #5754: a Left note folded into the issue's status note is read as its entry, and the newest entry wins even
# though a status note keeps its newest entry on top. Maya's rooftop-garden app.
lf_fold='<!-- sipnship-status -->\n<!-- sipnship-entry Dec 3, 6:29 AM -->\nLeft: the planter map | areas: plugin\n\n<!-- sipnship-earlier -->\n<details><summary>Earlier notes</summary>\n\n<!-- sipnship-entry Dec 2, 9:00 AM -->\n**Dec 2, 9:00 AM**\n\nLeft: the soil probe page | areas: ci\n\n<!-- sipnship-earlier -->\n</details>\n<!-- sipnship-earlier-end -->'
eq "a Left note inside a status note is read, the newest entry winning" "left${lf_tab}the planter map${lf_tab}plugin" "$(left_comments_say "$lf_fold")"
eq "a status note's Left entry that is the older of two comments' notes still loses to a later plain note" "left${lf_tab}the bed labels${lf_tab}" "$(left_comments_say "$lf_fold
Left: the bed labels")"
eq "a status note with no entries is read as it stands" "" "$(left_comments_say '<!-- sipnship-status -->\nWatered the beds.')"
eq "a wait named in an older entry of a status note is still kept" "12 " "$(LC_SAID='<!-- sipnship-status -->\n<!-- sipnship-entry Dec 3, 6:29 AM -->\nBuilt the page.\n\n<!-- sipnship-entry Dec 2, 9:00 AM -->\n**Dec 2, 9:00 AM**\n\nLeft: the planter map, waits on #12 | areas: plugin' awk "$LEFT_AWK"'BEGIN { print left_waits(ENVIRON["LC_SAID"]) }')"

# #7184: a standing issue is never planned, and an In progress issue no agent of the drive ever claimed is never reset.
# Maya's rooftop-garden app: a register of open questions, and an epic for the whole watering feature.
. "$root/scripts/drive/standing-lib.sh"
sd_facts=$(printf 'issue\t10\tWatering register\tstate:in-progress,standing\t2026-01-01\t\t\t\nissue\t11\tBed counts\tstate:ready\t2026-01-01\t\t\t\n')
eq "an issue labelled standing is left out of the board the plan reads" "11" "$(facts_without_standing "$sd_facts" | cut -f2 | tr '\n' ' ' | sed 's/ $//')"
sd_stale=$(printf 'stale\t20\tready\t\tWatering epic\nstale\t21\tready\t\tBed counts\nstale\t22\twaiting\t5\tPump page\nstale\t23\tready\t\tSensor page\tlanded\n')
sd_gh() { gh() { case "$*" in *issues/20/*) echo 0 ;; *issues/21/*) echo 1 ;; *issues/24/*) return 1 ;; esac; }; }
eq "an In progress issue no agent ever claimed is left as it is, and said so" "left|21 22 23" "$(sd_gh; o=$(stale_only_drive_work "$sd_stale" ''); printf '%s|%s' "$(printf '%s\n' "$o" | awk -F'\t' '$1 == "left" { print "left" }' | head -1)" "$(printf '%s\n' "$o" | awk -F'\t' '$1 == "stale" { printf "%s ", $2 }' | sed 's/ $//')")"
eq "a line for an issue a started unit holds is kept whatever its comments say" "20" "$(sd_gh; stale_only_drive_work "$sd_stale" "$(printf '7\t20 25')" | awk -F'\t' '$1 == "stale" && $2 == 20 { print $2 }')"
eq "comments that could not be read are never read as no claim, so the issue is left" "left" "$(sd_gh; stale_only_drive_work "$(printf 'stale\t24\tready\t\tX')" '' | cut -f1)"
unset -f gh sd_gh

# #7291: a project's first look moves nothing before the builder has seen what it would move, and asks once.
# Maya's rooftop-garden app: no round was ever started, and two issues look ready to be moved.
fl_out=$(mktemp "${TMPDIR:-/tmp}/first-look.XXXXXX")
fl_look() {  # COMMENTS [PUBLISH [DRIVE_LINE]]: one look's gate; says which issues are left to move, and what was posted
  ( app_post_note_text() { printf 'post %s\n' "$1"; printf '%s\n' "$2" | head -n 1; }
    stale=$(printf 'stale\t21\tready\t\tBed counts\nstale\t22\twaiting\t5\tPump page\n'); PLAN_PUBLISH=${2:-yes}
    first_look_gate "$1" "${3-$(printf '7\tdrive\t0')}" > "$fl_out"
    printf '%s|%s' "$(printf '%s\n' "$stale" | cut -f2 | tr '\n' ' ' | sed 's/ $//')" "$(grep -E '^(post|<!--)' "$fl_out" | tr '\n' ' ' | sed 's/ $//')" )
}
fl_asked=$(printf '2026-03-01T10:00:00Z\tsipnship[bot]\t<!-- sipnship-first-look 21 22 -->\\nThis is my first look')
eq "the first look moves nothing and asks once, naming the issues" "|post 7 <!-- sipnship-first-look 21 22 -->" "$(fl_look '')"
eq "a round only proposed is still the first look" "|post 7 <!-- sipnship-first-look 21 22 -->" "$(fl_look 'sipnship-proposal {"status":"proposed"}')"
eq "the moves are listed by their titles" "2" "$(fl_look '' >/dev/null; grep -c '^- [A-Z][a-z ]* (#[0-9]*): from ' "$fl_out")"
eq "a dry run lists them and posts nothing" "|" "$(fl_look '' no)"
eq "with no drive issue to ask on, they are listed and nothing moves" "|" "$(fl_look '' yes '')"
eq "asked and not answered: they stay, and it is not asked again" "|" "$(fl_look "$fl_asked")"
eq "the builder's words move them, on the next look" "21 22|" "$(fl_look "$(printf '%s\n2026-03-01T11:00:00Z\tmaya\tMove them.' "$fl_asked")")"
eq "other talk is no such word" "|" "$(fl_look "$(printf '%s\n2026-03-01T11:00:00Z\tmaya\tDo not move them yet' "$fl_asked")")"
eq "a project whose rounds have started is set right as before" "21 22|" "$(fl_look 'sipnship-proposal {"status":"started","units":[]}')"
eq "an issue not asked about moves while the asked one stays" "22|" "$(fl_look "$(printf '2026-03-01T10:00:00Z\tsipnship[bot]\t<!-- sipnship-first-look 21 -->')")"
eq "the plan asks before it writes any of the moves" "1" "$(awk '/^first_look_gate / { a = NR } /stale_apply "\$stale"/ { b = NR } END { print (a && a < b) ? 1 : 0 }' "$root/scripts/drive/plan.sh")"
eq "the builder's words are not read as a reply to a proposal" "1" "$(grep -c '|move them).*next  #' "$root/scripts/drive/approval.sh")"
unset -f fl_look; rm -f "$fl_out"
