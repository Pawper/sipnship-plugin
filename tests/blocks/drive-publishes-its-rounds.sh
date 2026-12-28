section 'drive publishes its rounds'
pr_dir=$(mktemp -d)
mkdir -p "$pr_dir/bin"
# The fake gh finds the drive issue (#99), lists its comments (the file
# "comments", one body a line) and the issues In progress (the file "inprog"),
# says issue labels, and logs every call.
cat > "$pr_dir/bin/gh" <<'FAKE'
#!/bin/sh
printf '%s\n' "$*" >> "$PR_DIR/log"
case "$*" in
  *labels=drive*) echo 99 ;;
  *-X\ POST*comments*) for a in "$@"; do case "$a" in body=@*) cp "${a#body=@}" "$PR_DIR/comment" ;; esac; done ;;
  *comments\?*) cat "$PR_DIR/comments" 2>/dev/null ;;
  *pulls\?state=open*) cat "$PR_DIR/pulls" 2>/dev/null ;;
  *issues\?state=open*) cat "$PR_DIR/inprog" 2>/dev/null ;;
  *issues/*/labels\ --jq*) printf 'bug\nstate:ready\n' ;;
esac
exit 0
FAKE
chmod +x "$pr_dir/bin/gh"
pr_areas="$fx/drive-round/areas.txt"
pr_run() { PR_DIR="$pr_dir" PATH="$pr_dir/bin:$PATH" sh "$root/scripts/drive/publish-round.sh" --areas "$pr_areas" "$@" 2>&1; }
pr_started="$fx/drive-round/started.txt"
eq "a dry run prints the comment with the marker and posts nothing" "0 1" "$(: > "$pr_dir/log"; pr_run --dry-run "$pr_started" > "$pr_dir/dry"; printf '%s ' "$(grep -c -- '-X' "$pr_dir/log")"; grep -c '^<!-- sipnship-proposal {"status":"started","units":\[{"issues":\[214,226\],"whyTogether":"both change the watering schedule","areas":\["watering"\]' "$pr_dir/dry")"
eq "the comment is plain words above the marker, and a change whose agent has left is waiting to land, not an agent at work (#4003)" "Round started: 1 agent at work, 1 change waiting to land." "$(sed -n 1p "$pr_dir/dry")"
printf 'status: started\nunit: 214 | areas: watering | pr: 531\nunit: 223 | areas: seeds | pr: 532\nunit: 226 | areas: frost | pr: 533\nunit: 228 | areas: shade | pr: 534\nunit: 230 | areas: compost\n' > "$pr_dir/line.txt"
cp "$pr_areas" "$pr_dir/areas5.txt"; printf "shade  src/shade/\ncompost  src/compost/\nmulch  src/mulch/\nirrigation  src/irrigation/\n" >> "$pr_dir/areas5.txt"
eq "one agent at work and four changes waiting in the line read exactly so" "Round started: 1 agent at work, 4 changes waiting to land." "$(PR_DIR="$pr_dir" PATH="$pr_dir/bin:$PATH" sh "$root/scripts/drive/publish-round.sh" --areas "$pr_dir/areas5.txt" --dry-run "$pr_dir/line.txt" 2>&1 | sed -n 1p)"
printf 'status: started\nunit: 214 | areas: watering | pr: 531\nunit: 223 | areas: seeds | pr: 532\n' > "$pr_dir/left.txt"
printf 'status: started\nunit: 214 | areas: watering\nunit: 223 | areas: seeds\nunit: 226 | areas: frost\n' > "$pr_dir/carried.txt"
printf '540\t223\n541\t\n' > "$pr_dir/pulls"
pr_run --dry-run "$pr_dir/carried.txt" > "$pr_dir/carried.out"; rm -f "$pr_dir/pulls"
eq "a carried-over unit whose issue an open pull request closes is waiting to land, not an agent (#5019)" "Round started: 2 agents at work, 1 change waiting to land." "$(sed -n 1p "$pr_dir/carried.out")"
eq "and its line names that pull request, as a recorded one does (#5019)" "- #223 (pull request #540)" "$(grep -F -- '- #223' "$pr_dir/carried.out")"
eq "a round whose agents have all left says no agent is at work" "Round started: no agent at work, 2 changes waiting to land." "$(pr_run --dry-run "$pr_dir/left.txt" | sed -n 1p)"
eq "a bundle's line names its issues and why" "- #214, #226: both change the watering schedule" "$(sed -n 3p "$pr_dir/dry")"
eq "a unit with a pull request says so" "- #223 (pull request #531)" "$(sed -n 4p "$pr_dir/dry")"
eq "a dry run says which issues it would set In progress, never one with a pull request" "(would set In progress: 214,226)" "$(tail -n 1 "$pr_dir/dry")"
: > "$pr_dir/log"
pr_out=$(pr_run "$pr_started")
eq "publishing finds the drive issue and posts the comment there" "1" "$(grep -c '^api -X POST repos/{owner}/{repo}/issues/99/comments -F body=@' "$pr_dir/log")"
# #3128: the same oldest-first read as auto-lib.sh's AUTO_DRIVE_QUERY, so a script never finds a
# newer accidental extra instead of the one the service itself keeps.
eq "the drive issue lookup here reads oldest first too" "1" "$(grep -c 'issues?labels=drive&state=open&sort=created&direction=asc&per_page=1' "$root/scripts/drive/publish-round.sh")"
eq "the posted comment is the round's marker" "1" "$(grep -c '<!-- sipnship-proposal {"status":"started"' "$pr_dir/comment")"
# A round is posted once (#3320): a second session publishing the same round, with the same counts, adds nothing.
cp "$pr_dir/comment" "$pr_dir/comments"
cp "$pr_dir/log" "$pr_dir/log.first"; : > "$pr_dir/log"
pr_same=$(pr_run "$pr_started"; echo "rc=$?")
eq "the same round published again is not posted a second time, under any name" "0 11" "$(grep -c 'POST repos/{owner}/{repo}/issues/99/comments' "$pr_dir/log" | tr '\n' ' ')$(printf '%s\n' "$pr_same" | grep -c 'already on #99 exactly as it stands')$(printf '%s\n' "$pr_same" | grep -c 'rc=0')"
: > "$pr_dir/comments"; cp "$pr_dir/log.first" "$pr_dir/log"
eq "a started round sets each unit's issues In progress, replacing the old state" "api -X DELETE repos/{owner}/{repo}/issues/214/labels/state%3Aready
api -X POST repos/{owner}/{repo}/issues/214/labels -f labels[]=state:in-progress
api -X DELETE repos/{owner}/{repo}/issues/226/labels/state%3Aready
api -X POST repos/{owner}/{repo}/issues/226/labels -f labels[]=state:in-progress" "$(grep -E 'DELETE|labels -f' "$pr_dir/log")"
eq "an issue whose unit has a pull request is left alone" "0" "$(grep -c 'issues/223/' "$pr_dir/log")"
eq "the report names the round" "Published the round on #99: 1 agent, started." "$(printf '%s\n' "$pr_out" | sed -n 1p)"
# Two ticks reading one approval: the second finds every issue of the unit already In progress and starts nothing (#1844).
sed 's/state:ready/state:in-progress/' "$pr_dir/bin/gh" > "$pr_dir/bin/gh2"; chmod +x "$pr_dir/bin/gh2"; mv "$pr_dir/bin/gh" "$pr_dir/bin/gh.ready"; mv "$pr_dir/bin/gh2" "$pr_dir/bin/gh"
: > "$pr_dir/log"
pr_twice=$(pr_run "$pr_started"; echo "rc=$?")
eq "a second tick finding the unit's issues already In progress posts nothing and says another session may have it" "0 1" "$(grep -c 'POST repos/{owner}/{repo}/issues/99/comments' "$pr_dir/log" | tr '\n' ' ')$(printf '%s\n' "$pr_twice" | grep -c 'Another session may have started this round')"
# The next tick adds the pull request to a round an earlier session started: an update, not a second start (#1896).
printf 'Round started\n<!-- sipnship-proposal {"status":"started","units":[{"issues":[214,226],"whyTogether":"both change the watering schedule","areas":["watering"]},{"issues":[223],"areas":["seeds"]}],"held":[]} -->\n' > "$pr_dir/comments"
: > "$pr_dir/log"
pr_upd=$(pr_run "$pr_started"; echo "rc=$?")
eq "the same started round published again with a pr added is an update: posted, no state touched" "1 0 1" "$(grep -c 'POST repos/{owner}/{repo}/issues/99/comments' "$pr_dir/log" | tr '\n' ' ')$(grep -c 'labels -f' "$pr_dir/log" | tr '\n' ' ')$(printf '%s\n' "$pr_upd" | grep -c 'rc=0')"
eq "the update's comment carries the pr" "1" "$(grep -c '"issues":\[223\],"areas":\["seeds"\],"pr":531' "$pr_dir/comment")"
# A unit that is not in the round already published as started, with every issue In progress, is still refused.
printf '<!-- sipnship-proposal {"status":"started","units":[{"issues":[300],"areas":["seeds"]}],"held":[]} -->\n' > "$pr_dir/comments"
: > "$pr_dir/log"
pr_other=$(pr_run "$pr_started"; echo "rc=$?")
eq "a unit not in the published started round, all In progress, is refused saying it is no update" "0 1" "$(grep -c 'POST repos/{owner}/{repo}/issues/99/comments' "$pr_dir/log" | tr '\n' ' ')$(printf '%s\n' "$pr_other" | grep -c 'is no update of that one')"
: > "$pr_dir/comments"
mv "$pr_dir/bin/gh" "$pr_dir/bin/gh.inprog"; mv "$pr_dir/bin/gh.ready" "$pr_dir/bin/gh"
: > "$pr_dir/log"
printf 'status: proposed\nunit: 214 226 | why: both change the watering schedule | areas: watering\n' > "$pr_dir/proposed.txt"
pr_run --issue 12 "$pr_dir/proposed.txt" > /dev/null
eq "a proposed round posts on the named issue and sets no label" "1 0" "$(grep -c 'POST repos/{owner}/{repo}/issues/12/comments' "$pr_dir/log" | tr '\n' ' ')$(grep -c 'labels -f' "$pr_dir/log")"
eq "--no-labels leaves the labels alone for a started round" "0" "$(: > "$pr_dir/log"; pr_run --no-labels "$pr_started" >/dev/null; grep -c 'labels -f' "$pr_dir/log")"
pr_two="The round was not published: #214 and #223 are two units in one area, watering; bundle them into one unit, or hold one behind the other (hold: 223 | after: 214 | areas: watering); to run them side by side anyway, say why on an apart: line."
eq "two units sharing a file are refused before anything is posted, saying to bundle or hold" "$pr_two|0" "$(: > "$pr_dir/log"; pr_run "$fx/drive-round/overlap.txt" | tr '\n' '|' | sed 's/|$//')|$(grep -c -- '-X' "$pr_dir/log")"
# The fault this rule was made for: two units in one area, named in different words, went through.
eq "two units in one area under different words are refused too" "$pr_two" "$(pr_run --dry-run "$fx/drive-round/other-words.txt")"
# A unit "listed: yes" (every one of its issues lists its own files) is never refused for sharing an
# area with another unit alone (#2452): it relies on the literal file check the plan already made.
printf 'unit: 214 | areas: watering | listed: yes\nunit: 223 | areas: watering\n' > "$pr_dir/listed.txt"
eq "a listed unit sharing an area with another publishes instead of being refused" "0" "$(pr_run --dry-run "$pr_dir/listed.txt" > /dev/null; echo $?)"
eq "the marker carries the listed flag for the Work tab and the approval step to read" "1" "$(pr_run --dry-run "$pr_dir/listed.txt" | grep -c '"issues":\[214\],"areas":\["watering"\],"listed":true')"
pr_run --dry-run "$pr_dir/listed.txt" > "$pr_dir/listed.out"
eq "the other unit, not listed, carries no such flag" "1 0" "$(grep -c '"issues":\[223\],"areas":\["watering"\]}' "$pr_dir/listed.out") $(grep -c '"issues":\[223\],"areas":\["watering"\],"listed"' "$pr_dir/listed.out")"
eq "a marker carries the area's name, whatever path named it" '"areas":["watering"]},{"issues":[223],"areas":["seeds"]' "$(grep -o '"areas":\["watering"\]},{"issues":\[223\],"areas":\["seeds"\]' "$pr_dir/dry")"
eq "an area not on the list is refused with where the list is" "The round was not published: Work card is not an area on the list in $pr_areas; name one of its areas, or a path inside one." "$(printf 'unit: 1 | areas: Work card\n' > "$pr_dir/free.txt"; pr_run --dry-run "$pr_dir/free.txt")"
eq "a unit that names no area is refused" "The round was not published: the unit 1 names no area; add | areas: NAME, from the list in $pr_areas." "$(printf 'unit: 1 | why: beds\n' > "$pr_dir/none.txt"; pr_run --dry-run "$pr_dir/none.txt")"
eq "a project with no list is told to keep one" "The round was not published: this project keeps no list of areas at $pr_dir/missing.txt; write one, an area a line: its name, then the paths it covers." "$(PR_DIR="$pr_dir" PATH="$pr_dir/bin:$PATH" sh "$root/scripts/drive/publish-round.sh" --areas "$pr_dir/missing.txt" --dry-run "$pr_started" 2>&1)"
eq "holding one behind the other in the same area is allowed" "0" "$(printf 'unit: 214 | areas: watering\nhold: 223 | after: 214 | areas: src/water/\n' > "$pr_dir/behind.txt"; pr_run --dry-run "$pr_dir/behind.txt" > /dev/null; echo $?)"
eq "a hold in a unit's area that waits on something else is refused" "The round was not published: the held #223 shares the area watering with #214 but waits on something else; hold it after that unit (after: 214)." "$(printf 'unit: 214 | areas: watering\nunit: 230 | areas: seeds\nhold: 223 | after: 230 | areas: watering\n' > "$pr_dir/wrong-hold.txt"; pr_run --dry-run "$pr_dir/wrong-hold.txt")"
printf 'unit: 214 | areas: watering\nunit: 223 | areas: src/water/pump.ts\napart: 214 223 | why: the pump only gets a new name | areas: watering\n' > "$pr_dir/apart.txt"
pr_apart=$(pr_run --dry-run "$pr_dir/apart.txt")
eq "two units in one area run apart only with a why, shown as a line and in the marker" "- Left apart: #214, #223: the pump only gets a new name|1" "$(printf '%s\n' "$pr_apart" | grep '^- Left apart')|$(printf '%s\n' "$pr_apart" | grep -cF '"held":[],"apart":[{"issues":[214,223],"why":"the pump only gets a new name","areas":["watering"]}]} -->')"
eq "an apart line with no why is refused" "The round was not published: the apart line 214 223 gives no why; say why those issues run apart with | why: ...." "$(printf 'unit: 214 | areas: watering\nunit: 223 | areas: watering\napart: 214 223\n' > "$pr_dir/apart-bare.txt"; pr_run --dry-run "$pr_dir/apart-bare.txt")"
# A round is running: #300 and #301 work the watering area, #301 still In progress.
printf 'Proposal\nRound started: 1 agent at work. <!-- sipnship-proposal {"status":"started","units":[{"issues":[300,301],"whyTogether":"both water","areas":["watering"]}],"held":[]} -->\n' > "$pr_dir/comments"
printf '301\n' > "$pr_dir/inprog"
eq "new work in an area a running unit owns goes to that unit or waits behind it" "The round was not published: the unit #214 is in the area watering, which the running unit #300, #301 owns; give it to that unit (add it to the line of that unit), or hold it after that unit (hold: 214 | after: 300 301 | areas: watering), or say why it runs apart on an apart: line." "$(printf 'status: started\nunit: 214 | areas: src/schedule.ts\n' > "$pr_dir/feedback.txt"; pr_run --dry-run "$pr_dir/feedback.txt")"
eq "the running unit taking the new issue is allowed" "0" "$(printf 'status: started\nunit: 300 301 214 | why: all water the beds | areas: watering\n' > "$pr_dir/joined.txt"; pr_run --dry-run "$pr_dir/joined.txt" > /dev/null; echo $?)"
eq "a proposed round holds it behind the running unit" "0" "$(printf 'unit: 230 | areas: seeds\nhold: 214 | after: 300 301 | areas: watering\n' > "$pr_dir/next.txt"; pr_run --dry-run "$pr_dir/next.txt" > /dev/null; echo $?)"
: > "$pr_dir/inprog"
eq "once the running unit is no longer in progress its area is free" "0" "$(pr_run --dry-run "$pr_dir/feedback.txt" > /dev/null; echo $?)"
: > "$pr_dir/comments"
# A unit already published as started takes its pr:, whatever areas the other running units have (#5814).
printf '<!-- sipnship-proposal {"status":"started","units":[{"issues":[228],"areas":["watering"]},{"issues":[214],"areas":["watering"],"listed":true}],"held":[]} -->\n' > "$pr_dir/comments"
printf '214\n228\n' > "$pr_dir/inprog"
printf 'status: started\nunit: 214 | areas: watering | pr: 570\n' > "$pr_dir/addpr.txt"
eq "a started unit is given its pull request though another running unit shares its area" "0 1" "$(pr_run --dry-run "$pr_dir/addpr.txt" > "$pr_dir/addpr.out"; echo $?) $(grep -c '"issues":\[214\],"areas":\["watering"\],"pr":570' "$pr_dir/addpr.out")"
: > "$pr_dir/log"
pr_added=$(pr_run "$pr_dir/addpr.txt"; echo "rc=$?")
eq "and it is published as an update: posted, no state touched" "1 0 1" "$(grep -c 'POST repos/{owner}/{repo}/issues/99/comments' "$pr_dir/log" | tr '\n' ' ')$(grep -c 'labels -f' "$pr_dir/log" | tr '\n' ' ')$(printf '%s\n' "$pr_added" | grep -c 'rc=0')"
# The whole round published again, one unit with its pr: added and another still running without one (#6174).
printf 'status: started\nunit: 214 | areas: seeds | pr: 570\nunit: 228 | areas: watering\n' > "$pr_dir/addpr2.txt"
printf '<!-- sipnship-proposal {"status":"started","units":[{"issues":[228],"areas":["watering"]},{"issues":[214],"areas":["seeds"]}],"held":[]} -->\n' > "$pr_dir/comments"
: > "$pr_dir/log"
pr_added2=$(pr_run "$pr_dir/addpr2.txt"; echo "rc=$?")
eq "the round again with one unit's pr added and another unit still running is an update" "1 0 1" "$(grep -c 'POST repos/{owner}/{repo}/issues/99/comments' "$pr_dir/log" | tr '\n' ' ')$(grep -c 'labels -f' "$pr_dir/log" | tr '\n' ' ')$(printf '%s\n' "$pr_added2" | grep -c 'rc=0')"
printf '<!-- sipnship-proposal {"status":"started","units":[{"issues":[228],"areas":["watering"]},{"issues":[214],"areas":["watering"],"listed":true}],"held":[]} -->\n' > "$pr_dir/comments"
printf 'status: started\nunit: 230 | areas: watering\n' > "$pr_dir/newshare.txt"
eq "a new unit that shares an area with a running one is still refused" "1 1" "$(pr_run --dry-run "$pr_dir/newshare.txt" > "$pr_dir/newshare.out"; echo $?) $(grep -c 'which the running unit' "$pr_dir/newshare.out")"
printf 'status: started\nunit: 230 | areas: watering | pr: 571\n' > "$pr_dir/newpr.txt"
eq "and a pr: alone never lets a unit that was not started through" "1" "$(pr_run --dry-run "$pr_dir/newpr.txt" >/dev/null; echo $?)"
: > "$pr_dir/inprog"; : > "$pr_dir/comments"
. "$root/scripts/drive/areas-lib.sh"
eq "running_units names each unit of the latest started round still in progress, with its areas" "300,301	watering,frost" "$(running_units "$(printf '%s\n' 'x <!-- sipnship-proposal {"status":"started","units":[{"issues":[1],"areas":["seeds"]}],"held":[]} -->' 'y <!-- sipnship-proposal {"status":"started","units":[{"issues":[300,301],"whyTogether":"a ] in words","areas":["watering","frost"]},{"issues":[302],"areas":["seeds"],"pr":9}],"held":[{"issues":[303],"waitsOn":[300],"areas":["seeds"]}]} -->')" "$(printf '301\n303\n1\n')")"
eq "running_units says nothing when no round was started" "" "$(running_units 'a comment' '301')"
# A unit is running only while it has evidence (#2451): FREED names an issue this same look already found no
# evidence for, so it counts as not In progress here whatever the label still says.
eq "an issue the look already freed does not keep its unit running" "" "$(RUNNING_FREED=301 running_units "$(printf '%s\n' 'x <!-- sipnship-proposal {"status":"started","units":[{"issues":[1],"areas":["seeds"]}],"held":[]} -->' 'y <!-- sipnship-proposal {"status":"started","units":[{"issues":[300,301],"whyTogether":"a ] in words","areas":["watering","frost"]},{"issues":[302],"areas":["seeds"],"pr":9}],"held":[{"issues":[303],"waitsOn":[300],"areas":["seeds"]}]} -->')" "$(printf '301\n303\n1\n')")"
ru_cm=$(printf '%s' 'x <!-- sipnship-proposal {"status":"started","units":[{"issues":[302],"areas":["work"],"pr":9}],"held":[]} -->')
eq "a unit whose issues show another State still runs while its pull request is open" "302	work" "$(running_units "$ru_cm" '' "$(printf '9\n12\n')")"
eq "and stops running once its pull request is not open" "" "$(running_units "$ru_cm" '' '12')"
eq "freed names an issue of no unit here without changing anything" "302	work" "$(RUNNING_FREED=301 running_units "$ru_cm" '' "$(printf '9\n12\n')")"
eq "plan.sh hands the open pull requests to running_units" "1" "$(grep -c 'running_units .*pr_list' "$root/scripts/drive/plan.sh")"
eq "the drive's skill says feedback during a round is filed, not dispatched" "yes" "$(grep -q 'files it as a ready issue' "$root/skills/project-drive/SKILL.md" && grep -q 'files it as a ready issue' "$root/skills/handoff/SKILL.md" && echo yes)"
eq "a line it does not know is refused" "The round was not published: a line this script does not know: garden: beds." "$(printf 'unit: 1 | areas: seeds\ngarden: beds\n' > "$pr_dir/odd.txt"; pr_run --dry-run "$pr_dir/odd.txt")"
eq "the skill tells the drive to publish its rounds" "yes" "$(grep -q 'publish-round.sh' "$root/skills/project-drive/SKILL.md" && echo yes)"
printf 'status: proposed\nunit: 240 | areas: seeds\nwaits: the seed catalog to "open", about 9 AM\n' > "$pr_dir/waits.txt"
pr_waits=$(pr_run --dry-run "$pr_dir/waits.txt")
eq "what a proposed round waits for is a plain line and a field in the marker" "- Waits on: the seed catalog to \"open\", about 9 AM|1" "$(printf '%s\n' "$pr_waits" | grep '^- Waits on' )|$(printf '%s\n' "$pr_waits" | grep -cF '"held":[],"waits":"the seed catalog to \"open\", about 9 AM"} -->')"
printf 'status: proposed\nunit: 240 | areas: seeds\nwaits: the bed map design to be read\nwaits-after: 223, 224\n' > "$pr_dir/waitsafter.txt"
eq "the issues a round's waiting words name are a field of the marker, so the tab reads them afresh (#2898)" "1" "$(pr_run --dry-run "$pr_dir/waitsafter.txt" | grep -cF '"waits":"the bed map design to be read","waitsAfter":[223,224]}')"
eq "waits-after names issue numbers only" "The round was not published: waits-after names issue numbers: waits-after: garden." "$(printf 'unit: 1 | areas: seeds\nwaits: x\nwaits-after: garden\n' > "$pr_dir/wa2.txt"; pr_run --dry-run "$pr_dir/wa2.txt")"
# A run that starts nothing says why: each held issue carries its reason and what it names, and the round when the drive looked.
printf 'unit: 214 | areas: watering\nhold: 223 | after: 240 | why: Waits on your read of the bed map design | pr: 560 | areas: seeds\nlooked: 2026-11-06T19:00:00-08:00\n' > "$pr_dir/why.txt"
pr_why=$(pr_run --dry-run "$pr_dir/why.txt")
eq "a held issue's reason and the pull request it names are a plain line and fields of the marker" "- Waiting: #223: Waits on your read of the bed map design (pull request #560)|1" "$(printf '%s\n' "$pr_why" | grep '^- Waiting')|$(printf '%s\n' "$pr_why" | grep -cF '"looked":"2026-11-06T19:00:00-08:00","held":[{"issues":[223],"waitsOn":[240],"areas":["seeds"],"why":"Waits on your read of the bed map design","pr":560}]} -->')"
printf 'hold: 223 | why: Your drive held it back: its spec still asks a question | areas: seeds\n' > "$pr_dir/nothing.txt"
eq "a proposed round of holds only is published, saying nothing starts yet" "Proposed next round: nothing starts yet, 1 held back.|1" "$(pr_run --dry-run "$pr_dir/nothing.txt" | sed -n 1p)|$(pr_run --dry-run "$pr_dir/nothing.txt" | grep -c '"units":\[\],"looked":"[0-9-]*T[0-9:]*Z","held":\[{"issues":\[223\]')"
eq "a started round still needs a unit" "The round was not published: the round has no unit line." "$(printf 'status: started\n' | cat - "$pr_dir/nothing.txt" > "$pr_dir/started-nothing.txt"; pr_run --dry-run "$pr_dir/started-nothing.txt")"
eq "a look time without its zone is refused" "The round was not published: looked is a time with its zone, as 2026-11-06T19:00:00-08:00: looked: 7 PM." "$(printf 'unit: 214 | areas: watering\nlooked: 7 PM\n' > "$pr_dir/badlook.txt"; pr_run --dry-run "$pr_dir/badlook.txt")"
eq "a started round carries no look time" "0" "$(pr_run --dry-run "$pr_started" | grep -c '"looked"')"
# The drive looks again and the round is the same but for the look: the comment it posted is updated, never a new one.
printf '555\tProposed next round: 1 agent. <!-- sipnship-proposal {"status":"proposed","units":[{"issues":[214],"areas":["watering"]}],"looked":"2026-11-06T18:40:00-08:00","held":[{"issues":[223],"waitsOn":[240],"areas":["seeds"],"why":"Waits on your read of the bed map design","pr":560}]} -->\n' > "$pr_dir/comments"
: > "$pr_dir/log"
eq "the same round looked at again updates its comment in place" "Updated the round on #99: the same round, looked at again.|1|0" "$(pr_run "$pr_dir/why.txt")|$(grep -c '^api -X PATCH repos/{owner}/{repo}/issues/comments/555 -F body=@' "$pr_dir/log")|$(grep -c -- '-X POST' "$pr_dir/log")"
: > "$pr_dir/log"
eq "a round that changed is posted as a new comment" "1|0" "$(pr_run "$pr_dir/nothing.txt" > /dev/null; grep -c -- '-X POST' "$pr_dir/log")|$(grep -c -- '-X PATCH' "$pr_dir/log")"
# #3110: the issues a round names are what counts, not its wording. The same set of unit and hold issues
# as the latest proposed round edits that comment in place however the why, a pull request, or an "after"
# changed; a different set of issues earns a fresh comment; and a started round always posts fresh, since
# dispatching is itself worth a new line, even when it names the very issues the last proposal did.
printf '555\tProposed next round: 1 agent. <!-- sipnship-proposal {"status":"proposed","units":[{"issues":[214],"areas":["watering"]}],"looked":"2026-11-06T18:40:00-08:00","held":[{"issues":[223],"waitsOn":[240],"areas":["seeds"],"why":"Waits on your read of the bed map design","pr":560}]} -->\n' > "$pr_dir/comments"
printf 'unit: 214 | why: a brand new reason entirely | areas: watering\nhold: 223 | after: 999 | why: A totally different reason now | areas: seeds\n' > "$pr_dir/reworded.txt"
: > "$pr_dir/log"
eq "the same issue sets with all new wording still edits the comment in place" "Updated the round on #99: the same round, looked at again.|1|0" "$(pr_run "$pr_dir/reworded.txt")|$(grep -c '^api -X PATCH repos/{owner}/{repo}/issues/comments/555 -F body=@' "$pr_dir/log")|$(grep -c -- '-X POST' "$pr_dir/log")"
printf 'unit: 215 | areas: watering\nhold: 223 | after: 999 | why: A totally different reason now | areas: seeds\n' > "$pr_dir/newissue.txt"
: > "$pr_dir/log"
eq "a different unit issue posts fresh even though the hold is unchanged" "1|0" "$(pr_run "$pr_dir/newissue.txt" > /dev/null; grep -c -- '-X POST' "$pr_dir/log")|$(grep -c -- '-X PATCH' "$pr_dir/log")"
printf 'status: started\nunit: 214 | areas: watering\n' > "$pr_dir/started-match.txt"
: > "$pr_dir/log"
eq "a started round posts fresh even when its issues match the latest proposed round" "1|0" "$(pr_run --no-labels "$pr_dir/started-match.txt" > /dev/null; grep -c -- '-X POST' "$pr_dir/log")|$(grep -c -- '-X PATCH' "$pr_dir/log")"
: > "$pr_dir/comments"

printf 'status: proposed
sized: 5 runners online, 4 free for agents
unit: 214 | areas: watering
hold: 16 | why: The limit of 4 agents a round is reached | areas: frost
' > "$pr_dir/sized.txt"
rd_out=$(pr_run --dry-run --issue 12 "$pr_dir/sized.txt")
eq "the marker carries the sized words and the hold with its reason" "1 1" "$(printf '%s
' "$rd_out" | grep -c '"sized":"5 runners online, 4 free for agents"') $(printf '%s
' "$rd_out" | grep -c '"why":"The limit of 4 agents a round is reached"')"

# A claim the run holds makes its own In progress no other session's (#5217), and a unit carried from the running
# round is set In progress only while somebody is on it (#5223). The stand-in: claims.N is issue N's claim
# comments, labels.N its labels, branches what git lists for any name.
cat > "$pr_dir/bin/gh" <<'FAKE'
#!/bin/sh
printf '%s\n' "$*" >> "$PR_DIR/log"
case "$*" in
  *labels=drive*) echo 99 ;;
  *-X\ POST*comments*) ;;
  *comments\?per_page=100\&page=*) n=${2#*/issues/}; n=${n%%/*}; if [ "$n" = 99 ]; then cat "$PR_DIR/comments" 2>/dev/null; else cat "$PR_DIR/claims.$n" 2>/dev/null; fi ;;
  *comments\?*) cat "$PR_DIR/comments" 2>/dev/null ;;
  *issues\?state=open\&labels=state:in-progress*) cat "$PR_DIR/inprog" 2>/dev/null ;;
  *issues/*/labels\ --jq*) n=${2#*/issues/}; cat "$PR_DIR/labels.${n%%/*}" 2>/dev/null ;;
esac
exit 0
FAKE
pr_git=$(command -v git)
cat > "$pr_dir/bin/git" <<FAKE
#!/bin/sh
case "\$1 \$2" in
  "ls-remote --heads") cat "\$PR_DIR/branches" 2>/dev/null ;;
  "branch --list") ;;
  *) exec "$pr_git" "\$@" ;;
esac
FAKE
chmod +x "$pr_dir/bin/gh" "$pr_dir/bin/git"
pr_claim() { printf '1\t%s\tClaim: %s\t\n' "$(date +%s)" "$2" > "$pr_dir/claims.$1"; }
pr_posts() { grep -c 'POST repos/{owner}/{repo}/issues/99/comments' "$pr_dir/log"; }
printf 'state:in-progress\n' > "$pr_dir/labels.214"; printf 'state:in-progress\n' > "$pr_dir/labels.226"
: > "$pr_dir/comments"; : > "$pr_dir/inprog"
printf 'status: started\nunit: 214 226 | why: both change the watering schedule | areas: watering\n' > "$pr_dir/own.txt"
pr_claim 214 mine-1; pr_claim 226 mine-1
: > "$pr_dir/log"
CLAIM_HOLD_OFF=1 pr_run --claim mine-1 "$pr_dir/own.txt" > "$pr_dir/own.out"
eq "a tick holding the claims publishes its round though its issues are already In progress (#5217)" "1" "$(pr_posts)"
pr_claim 226 theirs-2
: > "$pr_dir/log"
pr_theirs=$(CLAIM_HOLD_OFF=1 pr_run --claim mine-1 "$pr_dir/own.txt"; echo "rc=$?")
eq "and is still refused when another starter's claim holds one of them" "0 1" "$(pr_posts) $(printf '%s\n' "$pr_theirs" | grep -c 'rc=3')"
printf '<!-- sipnship-proposal {"status":"started","units":[{"issues":[300],"areas":["seeds"]},{"issues":[301],"areas":["frost"]}],"held":[]} -->\n' > "$pr_dir/comments"
printf '300\n301\n' > "$pr_dir/inprog"
printf 'state:ready\n' > "$pr_dir/labels.214"; printf 'state:ready\n' > "$pr_dir/labels.226"
printf 'state:ready\n' > "$pr_dir/labels.300"; printf 'state:ready\n' > "$pr_dir/labels.301"
: > "$pr_dir/claims.214"; : > "$pr_dir/claims.226"; pr_claim 301 other-3
: > "$pr_dir/log"
CLAIM_HOLD_OFF=1 pr_run "$pr_dir/own.txt" > /dev/null
eq "a carried unit is still in the round's marker" "1" "$(CLAIM_HOLD_OFF=1 pr_run --dry-run "$pr_dir/own.txt" | grep -c '"issues":\[300\]')"
eq "a carried unit with nobody on it keeps its State; one with a claim and the given unit are set In progress (#5223)" "214 226 301" "$(grep 'labels -f' "$pr_dir/log" | sed 's#.*/issues/##; s#/.*##' | tr '\n' ' ' | sed 's/ $//')"
printf 'abc\trefs/heads/issue-300\n' > "$pr_dir/branches"; : > "$pr_dir/claims.301"
eq "a carried unit whose branch is there is set In progress" "(would set In progress: 214,226,300)" "$(CLAIM_HOLD_OFF=1 pr_run --dry-run "$pr_dir/own.txt" | tail -n 1 | sed 's/,301//')"
# A next piece of a unit already started: the round is an update, yet its Ready issue this run claimed is set In progress (#6619).
rm -f "$pr_dir/branches"
printf '<!-- sipnship-proposal {"status":"started","units":[{"issues":[214,226],"whyTogether":"the first piece of the watering schedule","areas":["watering"]}],"held":[]} -->\n' > "$pr_dir/comments"
: > "$pr_dir/inprog"; printf 'state:ready\n' > "$pr_dir/labels.214"; printf 'state:in-progress\n' > "$pr_dir/labels.226"
pr_claim 214 mine-1; pr_claim 226 mine-1
: > "$pr_dir/log"
CLAIM_HOLD_OFF=1 pr_run --claim mine-1 "$pr_dir/own.txt" > /dev/null
eq "an update of the started round sets In progress a Ready issue this run claimed, and leaves the rest" "214" "$(grep 'labels -f' "$pr_dir/log" | sed 's#.*/issues/##; s#/.*##' | tr '\n' ' ' | sed 's/ $//')"
: > "$pr_dir/log"; pr_claim 214 theirs-2
CLAIM_HOLD_OFF=1 pr_run --claim mine-1 "$pr_dir/own.txt" > /dev/null
eq "and not one another starter's claim holds" "0" "$(grep -c 'labels -f' "$pr_dir/log")"
