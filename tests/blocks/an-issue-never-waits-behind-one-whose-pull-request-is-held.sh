section 'an issue never waits behind one whose pull request is held for the owner (drive)'
. "$root/scripts/drive/bundle-lib.sh"; . "$root/scripts/drive/guess-lib.sh"
. "$root/scripts/drive/hold-reasons-lib.sh"
. "$root/scripts/drive/areas-lib.sh"
. "$root/scripts/drive/area-plan-lib.sh"
. "$root/scripts/drive/held-running-lib.sh"
. "$root/tests/plan-ready-case.sh"
hr_t=$(printf '\t')
# Maya's rooftop-garden app: the irrigation redesign is in progress, its only pull request a spec draft held for the owner's read.
hr_pulls=$(printf '201\tyes\t\t31\n202\tno\t32\n')
eq "an issue only a held pull request only refers to holds nothing (Closes alone reads)" "" "$(held_only_issues "$hr_pulls")"
eq "an issue a pull request not held closes is not held-only, even when a held one names it" "" "$(held_only_issues "$(printf '201\tyes\t\t32\n202\tno\t32\n')")"
eq "a held pull request that closes an issue makes it held-only" "31" "$(held_only_issues "$(printf '201\tyes\t31\n')")"
eq "no pull requests, none held-only" "" "$(held_only_issues '')"
rh_list="$(printf '301\037branch\037\037queue:hold\037\037\0373050,77\n302\037branch\037\037\037\037\03788\n')"
# held_say PRS FACTS EXPRESSION [TEXT]: one of the plan's own awk functions (held-running-lib.sh) over PRS and FACTS.
held_say() { ( held_rows_of "$1"; HS_ROWS=$hr_rows HS_PRS=$1 HS_FACTS=$2 HS_T=${4:-} awk "$HELD_AWK"'BEGIN { held_load(ENVIRON["HS_ROWS"], ENVIRON["HS_PRS"], ENVIRON["HS_FACTS"]); t = ENVIRON["HS_T"]; printf "%s", '"$3"' }' ); }
hd_left=$(printf 'left\tWrite the irrigation spec draft\t')
eq "an issue only a held pull request refers to is read as waiting on that draft" "Its draft is waiting for your read (#301); no agent is started on it" "$(held_say "$rh_list" '' 'draft_why(3050, t)' "$hd_left")"
eq "an issue no pull request refers to is not held" "" "$(held_say "$rh_list" '' 'draft_why(5, t)' "$hd_left")"
# #3208: a part-left issue whose draft an open pull request already carries is held, never proposed every round.
eq "a pull request that is not held and refers to the issue holds it, in the words an open carrier gets" "Its pull request (#302) is already open and carries it; no agent is started on it" "$(held_say "$rh_list" '' 'draft_why(88, t)' "$hd_left")"
eq "an issue with nothing left is not held by a pull request that refers to it" "" "$(held_say "$rh_list" '' 'draft_why(88, t)')"
eq "the plan holds a part-left issue with a held draft, whole" "hold${hr_t}3050${hr_t}Irrigation redesign (left: Write the irrigation spec draft)${hr_t}Its draft is waiting for your read (#301); no agent is started on it" "$(plan_case "$(prc_row 3050 'Irrigation redesign' 'Rows.')" "$rh_list" 'Left: Write the irrigation spec draft')"
eq "the pull request list reads a Follows line and a Spec line as naming an issue" "1 1" "$(grep -c 'follows|continues' "$root/scripts/drive/pr-read-lib.sh") $(grep -c 'select(test("^spec:"' "$root/scripts/drive/pr-read-lib.sh")"
# #3230: answering a design's decisions is not approving it; the build waits while the design's pull request is held.
dd_list="$(printf '311\037design-work-tab\037\037queue:hold\037\037\0374100\n312\037fix-irrigation\037\037queue:hold\037\037\0374200\n')"
design_of() { held_say "$1" '' "design_held_pr($2, t)" "${3:-}"; }
eq "an issue a held design pull request refers to is waiting on that design" "311" "$(design_of "$dd_list" 4100)"
eq "a held pull request not on a design branch is not a design" "" "$(design_of "$dd_list" 4200)"
eq "an issue no design refers to is not held" "" "$(design_of "$dd_list" 5)"
eq "a design that has landed holds nothing" "" "$(design_of "$(printf '313\037design-x\037\037\037\037\0374100\n')" 4100)"
eq "the plan holds a build whose design awaits the read, in the fixed words" "hold${hr_t}4100${hr_t}Work tab rows${hr_t}Its design is waiting for your read (#311); no agent is started on it" "$(plan_case "$(prc_row 4100 'Work tab rows' 'Rows.')" "$dd_list")"
# #3367: a build filed ahead of its design waits while the design is held, whichever of the two names the other, and goes free when the design lands.
bf_list="$(printf '321\037plan-garden-tiers\037\037queue:hold\037\037\0374300\n')"
eq "a held design named by the build's own words holds it, whatever its branch is called" "321" "$(design_of "$bf_list" 4400 "Build the tier rows. Held until the design in #321 lands.")"
eq "a held pull request the build names without saying design is not its design" "" "$(design_of "$bf_list" 4400 "Rows for the garden app. Related to #321.")"
# A number inside what the builder said is not a note of the issue's own (#3476): Maya quoted a pull request while reporting a bug in the watering view.
bq_body=$(printf '%s\n' 'Touches: src/watering.ts' '' '## What the builder said' '' 'Maya: "I clicked "View the design" on the watering card and it did not load. this was for PR #321"' '' '## What was found' '' 'The card gives up when no screen is mapped.')
eq "a pull request number quoted in what the builder said does not hold the build" "" "$(design_of "$bf_list" 4400 "$bq_body")"
eq "a quoted line starting with a mark is not the issue's own words either" "" "$(design_of "$bf_list" 4400 "> Maya wrote: the design in #321 never loaded")"
eq "a design the build's own sentence names still holds it" "321" "$(design_of "$bf_list" 4400 "$(printf '%s\n' '## What was found' '' 'Held until the design in #321 lands.')")"
eq "a design pull request that names the build as Build: reads as referring to it" "1" "$(grep -c 'builds?|build issue|build is' "$root/scripts/drive/pr-read-lib.sh")"
eq "a build named by a design on a design branch is held" "322" "$(design_of "$(printf '322\037design-tiers\037\037queue:hold\037\037\0374300\n')" 4300)"
eq "once the design has landed the build is free with no one touching it" "" "$(design_of "" 4300 "Held until the design in #322 lands.")"
named() { held_say '' '' 'design_named(t)' "$1"; }
eq "the numbers read: one a match, left to right, none past sixty characters" "321,|12,13,14,|16,|17,|19," "$(named 'Held until the design in #321 lands.')|$(named 'SPEC for the beds: #12 and the design #13, and spec#14')|$(named "design $(printf '%070d' 0) #15 then spec #16")|$(named 'design #x then spec #17')|$(named '"design #18" quoted; design in #19')"
eq "the plan holds a build named by its held design in the fixed words" "hold${hr_t}4400${hr_t}Tier rows${hr_t}Its design is waiting for your read (#321); no agent is started on it" "$(plan_case "$(prc_row 4400 'Tier rows' 'Held until the design in #321 lands.')" "$bf_list")"
eq "an agent started on something that waits says so on the issue in one line" "1 1" "$(grep -c 'app_post_note_text "$issue" "$(empty_round_note "$rel_why")"' "$root/scripts/drive/claim.sh") $(grep -c 'Nothing was built here: %s' "$root/scripts/drive/empty-round-lib.sh")"
# #3235: a change whose body says its own design is held is itself held for the read, in the one list the plan reads.
eq "a pull request body that says its design is held reads as held" "1" "$(grep -c 'its (own )?design\[^.\]{0,40}(held|waiting|waits|awaits)' "$root/scripts/drive/round-state-lib.sh")"
eq "a build waiting on its design says the design, never the draft" "hold${hr_t}4100${hr_t}Work tab rows (left: the rows)${hr_t}Its design is waiting for your read (#311); no agent is started on it" "$(plan_case "$(prc_row 4100 'Work tab rows' 'Rows.')" "$dd_list" 'Left: the rows')"
# #3389: a build's own "Design: #N" line, read straight (not something that refers to the build or names it loosely), is followed to the design issue's own state: its held pull request, or its own waiting-on-owner label when it has no pull request open yet.
number_of() { held_say '' '' 'design_issue_number(t)' "$1"; }
eq "a build's own Design line names its issue" "311" "$(number_of "Design: #311")"
eq "the field is read among other lines in the body" "311" "$(number_of "$(printf 'Build the tier rows.\nDesign: #311\nSpec: specs/042-tiers\n')")"
eq "a mention of redesign is never read as the field" "" "$(number_of "Redesign: #311")"
eq "prose that just mentions the design is not the field" "" "$(number_of "See the design discussion in #311.")"
di_list="$(printf '350\037design-queue\037\037queue:hold\037\0373312\037\n')"
follow() { held_say "$2" "$1" 'design_issue_why(t)' "$3"; }
eq "a build's Design line followed to a held pull request that closes the design" "Its design is waiting for your read (#350); no agent is started on it" "$(follow "" "$di_list" "Design: #3312")"
eq "a design issue with no held pull request and no waiting label holds nothing" "" "$(follow "$(printf 'issue\t3312\tQueue redesign\tstate:ready\tx\tbody\n')" "" "Design: #3312")"
di_facts=$(printf 'issue\t3312\tQueue redesign\tstate:waiting-on-owner\tx\tbody\n')
eq "a design issue itself waiting on the owner holds the build, with no pull request to read yet" "Its design (#3312) waits on your answer; no agent is started on it" "$(follow "$di_facts" "" "Design: #3312")"
eq "no Design line, nothing to follow" "" "$(follow "$di_facts" "$di_list" "Build the tier rows.")"
eq "the held pull requests are named by number" "201" "$(held_pull_numbers "$hr_pulls")"
eq "without_issues drops the named numbers" "32" "$(without_issues "$(printf '31\n32\n')" "31")"
hr_guess=$(printf '41\tWater the roof beds on a timer\tsrc/water/timer.ts\n')
hr_run=$(printf 'Redesign the irrigation plan\tsrc/water/timer.ts\n')
hr_list=$(printf 'water\tsrc/water/\n')
hr_titles=$(printf '31\tRedesign the irrigation plan\n')
hr_unit=$(printf 'unit\t41\tWater the roof beds on a timer\t\tsrc/water/timer.ts\n')
eq "an issue overlapping a live unit's files waits behind it" "hold${hr_t}41${hr_t}Water the roof beds on a timer${hr_t}After: Redesign the irrigation plan [shares: src/water/timer.ts]" "$(plan_units "$hr_guess" "$hr_run")"
eq "the same issue with the held-read unit left out of what is running starts" "unit${hr_t}41${hr_t}Water the roof beds on a timer${hr_t}${hr_t}src/water/timer.ts" "$(plan_units "$hr_guess" "")"
eq "an issue in the area of a live unit waits behind it" "hold${hr_t}41${hr_t}Water the roof beds on a timer${hr_t}After: Redesign the irrigation plan [area: water] (after: 31)" "$(area_units "$hr_list" "$hr_unit" "$(printf '31\twater\n')" "$hr_titles")"
eq "an issue in the area of a unit that is not running starts" "$hr_unit" "$(area_units "$hr_list" "$hr_unit" "" "$hr_titles")"
eq "plan.sh leaves a held-only issue and a held pull request out of what is running" "5" "$(cat "$root/scripts/drive/plan.sh" "$root/scripts/drive/plan-reasons-lib.sh" | grep -v "^#" | grep -c 'held_only\|held_pull_numbers')"
eq "approval.sh reads the running round through the plan's held-only rule" "2" "$(grep -c 'held_only_issues "$pull_lines"\|PULL_LINES_JQ' "$root/scripts/drive/approval.sh")"
# The Saturday case: an agent ended its unit by opening a held pull request, leaving the irrigation issue In progress; the approval must not read that label as a running round.
ap_in=$(printf '31\n32\n')
eq "an In progress issue whose only pull request is held is left out of what is running" "32" "$(without_issues "$ap_in" "$(held_only_issues "$(printf '201\tyes\t31\n202\tno\t32\n')")")"
eq "the approval's pull-line query keeps the number, the hold and what the body closes" "yes" "$(grep -q 'PULL_LINES_JQ=.*closes|fixes|resolves' "$root/scripts/drive/round-state-lib.sh" && echo yes)"
# A design/spec/mocks pull request held for the owner's read by its own words, not a label or a
# "Queue: hold" line, is read as held too (#2598): the running round it belongs to then holds nothing
# but its own area, instead of blocking every later round that shares no file with it.
eq "the approval's pull-line query also reads a design change held by its own words, not only a label" "yes" "$(grep -q 'PULL_LINES_JQ=.*hold_words' "$root/scripts/drive/round-state-lib.sh" && echo yes)"
eq "the plan's pull-list query reads the same held-by-its-words wording" "yes" "$(grep -q 'hold_words' "$root/scripts/drive/pr-read-lib.sh" && echo yes)"
eq "the plan and the approval never disagree: both read the exact same held-by-its-words wording" "1" "$(printf '%s\n%s\n' "$(grep -c 'def hold_words' "$root/scripts/drive/round-state-lib.sh")" "$(grep -c 'HOLD_WORDS_JQ_DEF' "$root/scripts/drive/pr-read-lib.sh")" | sort -u | wc -l | tr -d ' ')"
# issue_titles was once set by a statement hidden after a trailing # comment,
# so it was always empty and an area hold named the issue it waits behind by
# number, never by title (#2066).
hr_facts=$(printf 'issue\t31\tRedesign the irrigation plan\tstate: in-progress\t\t\n')
eq "issue_titles_from_facts reads NUMBER and TITLE from an issue fact" "31${hr_t}Redesign the irrigation plan" "$(issue_titles_from_facts "$hr_facts")"
eq "issue_titles_from_facts is never empty when a fact names an issue (#2066)" "no" "$([ -z "$(issue_titles_from_facts "$hr_facts")" ] && echo yes || echo no)"
eq "an area hold built from issue_titles_from_facts still names the issue it waits behind, by title" "hold${hr_t}41${hr_t}Water the roof beds on a timer${hr_t}After: Redesign the irrigation plan [area: water] (after: 31)" "$(area_units "$hr_list" "$hr_unit" "$(printf '31\twater\n')" "$(issue_titles_from_facts "$hr_facts")")"
eq "plan.sh sets issue_titles on its own reachable statement, not inside a trailing comment" "1" "$(grep -c 'issue_titles=\$(issue_titles_from_facts "\$facts")' "$root/scripts/drive/plan.sh")"
# The general pattern (#2066): a statement hidden after a trailing # comment,
# of the shape "# ...; name=$(", never runs. A real trailing comment is
# preceded by whitespace; a parameter expansion's own # (as in ${v#pattern})
# is not, so it is not mistaken for one.
hc_bad=$(cd "$root" && grep -nE '[[:space:]]#.*; *[A-Za-z_][A-Za-z0-9_]*=\$\(' scripts/drive/*.sh)
eq "no drive script hides a statement after a trailing comment" "" "$hc_bad"
eq "the check itself still catches the shape of the bug it guards against" "1" "$(printf '%s\n' 'x=$(f "a")  # a note (#1); y=$(g "b")' | grep -cE '[[:space:]]#.*; *[A-Za-z_][A-Za-z0-9_]*=\$\(')"
# A chain of three names its first cause: the held read at the end, not the issue in the middle.
hr_facts=$(printf 'issue\t51\tAdd a rain sensor\tstate: ready\t\tafter #52\nissue\t52\tShow sensor history\tstate: ready\t\tafter #53\nissue\t53\tRedesign the irrigation plan\tstate: in-progress\t\t\n')
eq "a chain of three names its first cause, a held read" "hold${hr_t}51${hr_t}Add a rain sensor${hr_t}Waits on your read of \"Redesign the irrigation plan\" (after: 52)
hold${hr_t}52${hr_t}Show sensor history${hr_t}Waits on your read of \"Redesign the irrigation plan\" (after: 53)" "$(hold_reasons "$hr_facts" "53")"
eq "the same chain with an agent at work names the live unit" "hold${hr_t}51${hr_t}Add a rain sensor${hr_t}Waits for \"Redesign the irrigation plan\" to land (after: 52)
hold${hr_t}52${hr_t}Show sensor history${hr_t}Waits for \"Redesign the irrigation plan\" to land (after: 53)" "$(hold_reasons "$hr_facts")"
hr_ask=$(printf 'issue\t51\tAdd a rain sensor\tstate: ready\t\tafter #52\nissue\t52\tShow sensor history\tstate: ready\t\tafter #53\nissue\t53\tHow often may beds be watered?\tstate: waiting-on-owner\t\t\n')
eq "a chain ending at a question names the answer" "Waits on your answer on \"How often may beds be watered?\" (after: 52)" "$(hold_reasons "$hr_ask" | sed -n 1p | cut -f4)"
# Words between the wait and its number still hold the issue, until the named issue closes (#5246).
hr_slice=$(printf 'issue\t61\tWatering page, slice 5\tstate:ready\t\tWaits on slice 4, #60, which adds the schedule.\nissue\t60\tWatering page, slice 4\tstate:in-progress\t\t\n')
eq "a wait with words before its number is held" "hold${hr_t}61${hr_t}Watering page, slice 5${hr_t}Waits for \"Watering page, slice 4\" to land (after: 60)" "$(hold_reasons "$hr_slice")"
eq "and planned once the named issue closes" "" "$(hold_reasons "$(printf '%s\n' "$hr_slice" | sed -n 1p)")"
eq "a wait whose number is in another sentence holds nothing" "" "$(hold_reasons "$(printf 'issue\t61\tWatering page\tstate:ready\t\tWaits on nothing. See #60 for the history.\nissue\t60\tOld page\tstate:in-progress\t\t\n')")"
eq "after keeps its number beside it" "" "$(hold_reasons "$(printf 'issue\t61\tWatering page\tstate:ready\t\tAfter the move in #60 the page is slow.\nissue\t60\tOld page\tstate:in-progress\t\t\n')")"
# Every ready issue held and runners free is a stall, naming the actions that free the most.
hr_round=$(hold_reasons "$hr_ask" | sed 's/^hold\t\([0-9]*\)\t/hold \1\t/')
eq "a stall names the answer that frees the most, with the count" "stall: every ready issue is held; answering \"How often may beds be watered?\" frees 2 issues" "$(stall_note "$hr_round")"
eq "no stall when an issue is dispatched" "" "$(stall_note "$(printf 'dispatch 9\tWater\n%s\n' "$hr_round")")"
# Eleven issues held for one reason, with runners free: the round says so (#2047), and not when no runner is online.
hr_part=$(printf 'hold 1469\tFrost alerts\tPart of it landed; the drive has a reader working out what is left of it this round\nhold 1752\tSeed list\tPart of it landed; the drive has a reader working out what is left of it this round\n')
eq "a round holding every issue says so as a stall" "stall: every ready issue is held (2), and nothing in it waits on you" "$(stall_note "$hr_part" 6)"
eq "no runner online is a different cause, so no stall line here" "" "$(stall_note "$hr_part" 0)"
block_end
# #3024: a note or a Design line past the board's 300-character mark is still read. The board query hands over the whole
# body, its line ends as one record-separator byte, and board_body_facts (run by board-now.sh) makes it short.
bc_rs=$(printf '\036'); bc_pad=$(printf 'Water the beds. %.0s' $(seq 1 18))
bc_row() { printf 'issue\t%s\t%s\tstate:ready\tx\t%s\t\t\n' "$1" "$2" "$3"; }
bc_cut() { board_body_facts "$(bc_row "$1" 'Show sensor history' "$2")"; }
bc_open=$(printf 'issue\t2518\tRedesign the irrigation plan\tstate:in-progress\tx\t\t\t\n')
bc_held() { hold_reasons "$(printf '%s\n%s\n' "$1" "$bc_open")" | cut -f2,4; }
bc_want="61${hr_t}Waits for \"Redesign the irrigation plan\" to land (after: 2518)"
eq "a wait note that crosses the 300th character still holds the issue" "$bc_want" "$(bc_held "$(bc_cut 61 "$bc_pad Waits on #2518 (its spec) before this builds.")")"
eq "a note far down the body still holds it, words before its number and all" "$bc_want" "$(bc_held "$(bc_cut 61 "$bc_pad$bc_pad$bc_rs${bc_rs}Waits on slice 4, #2518.")")"
eq "a long body is cut at a word, so no part of a number is ever read" "" "$(bc_cut 61 "$(printf 'x%.0s' $(seq 1 287)) after #2518 and more" | cut -f6 | grep -o 'after #[0-9]*' | grep -vx 'after #2518')"
eq "the body a reader gets stays short however long the issue is" "yes" "$([ "$(bc_cut 61 "$bc_pad$bc_pad$bc_pad$bc_pad" | cut -f6 | wc -c)" -le 302 ] && echo yes)"
eq "a short body passes as it came, its line ends as spaces" "Rows. More rows." "$(bc_cut 61 "Rows.${bc_rs}More rows." | cut -f6)"
bc_design=$(bc_cut 61 "$bc_pad$bc_pad${bc_rs}Design: #3333${bc_rs}Spec: specs/042-tiers" | cut -f6)
eq "a Design line far down the body still names its design" "3333" "$(number_of "Show sensor history $bc_design specs/042-tiers")"
eq "a design named mid-sentence is still not the field" "" "$(number_of "Show sensor history $(bc_cut 61 "$bc_pad$bc_pad See the design: #3333 talk." | cut -f6)")"
# #5755: a read the build waits on, and a design named in running words, hold it from far down a long body too.
bc_read=$(printf '331\037plan-watering\037\037queue:hold\037\037\037\n')
bc_plan() { plan_case "$(bc_cut 4500 "$1")" "$bc_read"; }
bc_hold="hold${hr_t}4500${hr_t}Show sensor history${hr_t}Its design is waiting for your read (#331); no agent is started on it"
eq "a read it waits on, far down a long body, holds it" "$bc_hold" "$(bc_plan "$bc_pad$bc_pad${bc_rs}Held until #331 is read.")"
eq "a design named in running words, far down a long body, holds it" "$bc_hold" "$(bc_plan "$bc_pad$bc_pad${bc_rs}Build the rows from the design in #331.")"
eq "quoted words far down name no design and no read" "" "$(bc_cut 4500 "$bc_pad$bc_pad${bc_rs}Maya wrote \"held until #331 is read, per the design in #331\"." | cut -f6 | grep -o 'design #331\|held until #331')"
eq "the board reader loads the words it reads them with" "1" "$(grep -c '\. "$here_bn/../../scripts/drive/held-running-lib.sh"' "$root/hooks/scripts/board-now.sh")"
eq "the board sends the whole body to be cut, never its first 300 characters" "1 0" "$(grep -c 'board_body_facts "\$' "$root/hooks/scripts/board-now.sh") $(grep -c '\[0:300\]' "$root/hooks/scripts/board-now.sh")"
# #5672: an issue named without a number sign is a wait too.
for bc_say in 'issue 2518, which this waits for' 'This waits for issue 2518.' 'Waiting on issue #2518.' 'It waits for #2518.' 'Rows after #2518.' 'Waits on #2518.' 'Depends on #2518.' 'Blocked by #2518.'; do
  eq "held behind the named issue: $bc_say" "$bc_want" "$(bc_held "$(bc_row 61 'Show sensor history' "$bc_say")")"
  eq "and read far down the body: $bc_say" "$bc_want" "$(bc_held "$(bc_cut 61 "$bc_pad$bc_pad $bc_say")")"
done
eq "an issue only mentioned by number holds nothing" "" "$(bc_held "$(bc_row 61 'Show sensor history' 'See issue 2518, which changed this. It waits for 2518 seconds.')")"
. "$root/scripts/drive/left-lib.sh"
for bc_say in 'issue 2518, which this waits for' 'the rows; waits for issue 2518' 'the rows once #2518 is answered'; do
  eq "a Left note names what it waits on: $bc_say" "2518" "$(left_wait_ref "$(printf 'left\t%s\t' "$bc_say")")"
done
