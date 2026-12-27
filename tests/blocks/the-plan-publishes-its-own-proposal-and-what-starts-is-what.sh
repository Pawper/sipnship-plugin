section 'the plan publishes its own proposal, and what starts is what it proposed (drive)'
. "$root/scripts/drive/round-sizing-lib.sh"
. "$root/scripts/drive/areas-lib.sh"
. "$root/scripts/drive/asked-lib.sh"
. "$root/scripts/drive/wake-lib.sh"
. "$root/scripts/drive/bundle-lib.sh"; . "$root/scripts/drive/guess-lib.sh"
. "$root/scripts/drive/propose-lib.sh"
pp_t=$(printf '\t')
# The plan's lines for Maya's rooftop-garden app: a bundle, a loose issue, a drain, a held issue, a held pull request's own line, a hold behind running work, and one unit the limit left out.
pp_round=$(printf '1. dispatch 212 214\tFrost alerts | Frost night reminder\tWhy together: both change the frost alerts area\n2. dispatch 217\tCompost bins show when they were last turned\n3. drain 41 42\nhold 233\tCompost reminders repeat until done\tWaits on your read of the bed photos (after: 240)\nhold 41\tSeed list\tIts pull request is held for your read; nothing is sent to it\nhold 236\tWatering log	After: Water the beds (after: 301)\nhold 239\tBed labels\tHeld in the last proposed round: Waits on the label printer; it takes no slot until that changes\ndefer 1 unit(s): the limit of 2 agents a round is reached (#238)\nstop: proposal ready for approval\n')
pp_units=$(printf 'unit\t212 214\tFrost alerts | Frost night reminder\tboth change the frost alerts area\tsrc/frost/alerts.ts,src/frost/night.ts\nunit\t217\tCompost bins\t\tsrc/compost/bins.ts\nunit\t238\tSeed catalog\t\tdocs/readme.md\n')
pp_areas=$(printf 'frost src/frost/\ncompost src/compost/\n')
pp_issues=$(printf '212\n214\n217\n233\n236\n238\n239\n240\n')
pp_file=$(round_file "$pp_round" "$pp_units" "$pp_areas" "$pp_issues" "4 ready units free of conflict, 2 started; the limit of 2 agents a round held 1")
eq "the round file names the plan's units, bundle first, each held issue with its reason, and how it was sized" "status: proposed
unit: 212 214 | why: both change the frost alerts area | areas: frost
unit: 217 | areas: compost
hold: 233 | why: Waits on your read of the bed photos | after: 240 | areas: none
hold: 236 | why: Waits for \"Water the beds\" to land first, since it changes the same files | after: 301 | areas: none
hold: 239 | why: Waits on the label printer | areas: none
sized: 4 ready units free of conflict, 2 started; the limit of 2 agents a round held 1
hold: 238 | why: The limit of 2 agents a round is reached; it starts as soon as one finishes | areas: none" "$pp_file"
eq "a pull request's own hold line is never read as an issue's" "0" "$(printf '%s\n' "$pp_file" | grep -c '^hold: 41 ')"
eq "the plan's units and the round file's units are the same" "$(printf '%s\n' "$pp_round" | sed -n 's/^[0-9]*\. dispatch \([0-9 ]*\)\t.*/\1/p')" "$(printf '%s\n' "$pp_file" | sed -n 's/^unit: \([0-9 ]*\) |.*/\1/p')"
eq "with no areas list a unit's own files stand for its areas, and a unit with none says none" "unit: 5 | areas: src/a.ts, src/b.ts
unit: 6 | areas: none" "$(round_file "$(printf 'dispatch 5\tA\ndispatch 6\tB\n')" "$(printf 'unit\t5\tA\t\tsrc/a.ts,src/b.ts\nunit\t6\tB\t\t\n')" "" "$(printf '5\n6\n')" "" | grep '^unit')"
eq "an issue is named once, in its unit before any hold" "unit: 7 | areas: none" "$(round_file "$(printf 'dispatch 7\tA\nhold 7	A	After: B (after: 3)
')" "" "" 7 "" | grep -v '^status')"
eq "round_areas reads none as no area of the list" "unit: 7 | areas:" "$(round_areas "$pp_areas" 'unit: 7 | areas: none')"
# A round that holds every ready issue with runners free carries the stall words to the Work tab (#2047).
ps_say='stall: every ready issue is held (2), and nothing in it waits on you'
eq "the round file carries the stall words, without the plan's own prefix" "stall: every ready issue is held (2), and nothing in it waits on you" "$(round_file "$(printf 'hold 7	A	After: B (after: 3)
')" "" "" 7 "" "$ps_say" | grep '^stall:')"
eq "a round with no stall carries no stall line" "0" "$(round_file "$(printf 'hold 7	A	After: B (after: 3)
')" "" "" 7 "" "" | grep -c '^stall:')"
ps_dir=$(mktemp -d); echo "none none" > "$ps_dir/areas.txt"
round_file "$(printf 'hold 7	A	After: B (after: 3)
')" "" "" 7 "" "$ps_say" > "$ps_dir/round.txt"
eq "the published marker holds the stall, and the comment names it" "1 1" "$(sh "$root/scripts/drive/publish-round.sh" --dry-run --areas "$ps_dir/areas.txt" "$ps_dir/round.txt" | grep -c '"stall":"every ready issue is held (2), and nothing in it waits on you"') $(sh "$root/scripts/drive/publish-round.sh" --dry-run --areas "$ps_dir/areas.txt" "$ps_dir/round.txt" | grep -c 'Stalled: every ready issue is held')"
eq "plan.sh hands the stall words to the published round" "1" "$(grep -c 'publish_proposal .*"\$stall_said"' "$root/scripts/drive/plan.sh")"
pp_dir=$(mktemp -d); mkdir -p "$pp_dir/bin" "$pp_dir/work/.claude"
printf '%s\n' "$pp_areas" > "$pp_dir/work/.claude/areas.txt"
cat > "$pp_dir/bin/gh" <<'FAKE'
#!/bin/sh
printf '%s\n' "$*" >> "$PP_DIR/log"
case "$*" in
  *labels=drive*) printf '99\t1\n' ;;
  *-X\ POST*comments*) for a in "$@"; do case "$a" in body=@*) cp "${a#body=@}" "$PP_DIR/comment" ;; esac; done ;;
  *-X\ PATCH*) for a in "$@"; do case "$a" in body=@*) cp "${a#body=@}" "$PP_DIR/comment" ;; esac; done ;;
  *comments\?*) [ -f "$PP_DIR/comments" ] && cat "$PP_DIR/comments" ;;
esac
exit 0
FAKE
chmod +x "$pp_dir/bin/gh"
pp_pub() { (cd "$pp_dir/work" && here="$root/scripts/drive" PP_DIR="$pp_dir" PATH="$pp_dir/bin:$PATH" publish_proposal "$@"); }
eq "a dry run writes the round file and says it published nothing" "not published: this run was told not to publish (a dry run); the round is in .scratch/drive/round.txt|$pp_file" "$(PLAN_PUBLISH=no pp_pub "$pp_round" "$pp_units" "$pp_areas" "$(printf 'issue\t212\nissue\t214\nissue\t217\nissue\t233\nissue\t236\nissue\t238\nissue\t239\n')" "4 ready units free of conflict, 2 started; the limit of 2 agents a round held 1")|$(cat "$pp_dir/work/.scratch/drive/round.txt")"
pp_facts=$(printf 'issue\t212\nissue\t214\nissue\t217\nissue\t233\nissue\t236\nissue\t238\nissue\t239\n')
eq "the plan publishes the round itself and says so in one line" "published: Published the round on #99: 2 agents, proposed." "$(pp_pub "$pp_round" "$pp_units" "$pp_areas" "$pp_facts" "4 ready units free of conflict, 2 started; the limit of 2 agents a round held 1")"
eq "the published marker carries the same units, the holds with their reasons, and when it looked" "1 1 1" "$(grep -c '"units":\[{"issues":\[212,214\],"whyTogether":"both change the frost alerts area","areas":\["frost"\]},{"issues":\[217\],"areas":\["compost"\]}\],"looked":"' "$pp_dir/comment") $(grep -c '"why":"Waits on your read of the bed photos"' "$pp_dir/comment") $(grep -c '"sized":"4 ready units' "$pp_dir/comment")"
# The next look finds nothing new: the same comment is edited with the new time, never a second comment.
printf '7001\t%s\n' "$(tr '\n' ' ' < "$pp_dir/comment")" > "$pp_dir/comments"
: > "$pp_dir/log"
eq "a look with nothing new still updates when it looked, in place" "published: Updated the round on #99: the same round, looked at again.|1|0" "$(pp_pub "$pp_round" "$pp_units" "$pp_areas" "$pp_facts" "4 ready units free of conflict, 2 started; the limit of 2 agents a round held 1")|$(grep -c 'PATCH repos/{owner}/{repo}/issues/comments/7001' "$pp_dir/log")|$(grep -c 'POST' "$pp_dir/log")"
: > "$pp_dir/comments"
eq "a look that finds no ready work at all still publishes that it looked" "published: Published the round on #99: 0 agents, proposed.|Proposed next round: nothing to start; your drive looked and found no ready work.|1" "$(pp_pub "$(printf 'stop: nothing to propose\n')" "" "$pp_areas" "" "")|$(sed -n 1p "$pp_dir/comment")|$(grep -c '"units":\[\],"looked":"' "$pp_dir/comment")"
mkdir -p "$pp_dir/nobin"; printf '#!/bin/sh\nexit 0\n' > "$pp_dir/nobin/gh"; chmod +x "$pp_dir/nobin/gh"
eq "a publish that cannot go through is said, never passed over" "not published: The round was not published: no open issue is labeled drive. Pass --issue N to name the drive issue." "$(cd "$pp_dir/work" && here="$root/scripts/drive" PATH="$pp_dir/nobin:$PATH" publish_proposal "$pp_round" "$pp_units" "$pp_areas" "$pp_facts" "")"
eq "plan.sh publishes at its end, a dry run skips it, and a stopped run says it did not" "1 1 3" "$(grep -c '^publish_proposal "\$round" "\$units" "\$areas_text" "\$facts" "\$sized_said"' "$root/scripts/drive/plan.sh") $(grep -c -- '--dry-run) PLAN_PUBLISH=no' "$root/scripts/drive/plan.sh") $(( $(grep -c 'echo "not published: ' "$root/scripts/drive/plan.sh") + $(grep -c "printf 'not published: the plan did not finish" "$root/scripts/drive/plan-bound-lib.sh") ))"
# A guess can place a unit in an area its own area_units check never saw (its files resolve to more, or
# fewer, areas once read back the way publish-round.sh reads them): the unit publish-round.sh would refuse
# for a running unit's area still reached round_file as a plain dispatch, and the whole round was refused for
# it, including the units free of any conflict (#2820). round_areas_safe reads the round back through the
# same round_areas and area_problem publish-round.sh itself calls, and holds that one unit behind the
# running unit instead, in the shape area_problem already suggests, so the rest of the round still goes out.
rs_list=$(printf 'watering src/water/\nbeds src/beds/\n')
rs_round=$(printf 'dispatch 402\tWater the beds on a timer\ndispatch 500\tFix everything\nstop: proposal ready for approval\n')
rs_units=$(printf 'unit\t402\tWater the beds on a timer\t\tsrc/beds/tint.ts\nunit\t500\tFix everything\t\tsrc/water/timer.ts\n')
rs_running=$(printf '301\twatering\n')
rs_titles=$(printf '301\tWater the beds\n')
eq "without the fix, the plain round names an area a running unit owns and is refused" "1" "$(area_problem "$(round_areas "$rs_list" "$(round_file "$rs_round" "$rs_units" "$rs_list" "$(printf '402\n500\n')" "")")" "$rs_running" | grep -c 'is in the area watering, which the running unit')"
eq "a unit a running unit owns becomes a hold behind it; the free unit keeps its own dispatch line" "dispatch 402${pp_t}Water the beds on a timer
hold 500${pp_t}Fix everything${pp_t}After: Water the beds [area: watering] (after: 301)
stop: proposal ready for approval" "$(round_areas_safe "$rs_round" "$rs_units" "$rs_list" "$rs_running" "$rs_titles")"
eq "the round round_areas_safe built passes the very check that refused the plain one" "" "$(area_problem "$(round_areas "$rs_list" "$(round_file "$(round_areas_safe "$rs_round" "$rs_units" "$rs_list" "$rs_running" "$rs_titles")" "$rs_units" "$rs_list" "$(printf '402\n500\n')" "")")" "$rs_running")"
eq "with nothing running, or no areas list, the round passes unchanged" "$rs_round|$rs_round" "$(round_areas_safe "$rs_round" "$rs_units" "$rs_list" '' "$rs_titles")|$(round_areas_safe "$rs_round" "$rs_units" '' "$rs_running" "$rs_titles")"
rs_dir=$(mktemp -d); mkdir -p "$rs_dir/bin" "$rs_dir/work/.claude"
printf '%s\n' "$rs_list" > "$rs_dir/work/.claude/areas.txt"
cat > "$rs_dir/bin/gh" <<'FAKE'
#!/bin/sh
case "$*" in
  *labels=drive*) printf '77\t0\n' ;;
  *-X\ POST*comments*) for a in "$@"; do case "$a" in body=@*) cp "${a#body=@}" "$RS_DIR/comment" ;; esac; done ;;
esac
exit 0
FAKE
chmod +x "$rs_dir/bin/gh"
rs_pub() { (cd "$rs_dir/work" && here="$root/scripts/drive" RS_DIR="$rs_dir" PATH="$rs_dir/bin:$PATH" publish_proposal "$@"); }
eq "given the round's running units, publish_proposal still publishes the free unit" "published: Published the round on #77: 1 agent, proposed." "$(rs_pub "$rs_round" "$rs_units" "$rs_list" "$(printf 'issue\t402\nissue\t500\n')" "" "" "$rs_running" "$rs_titles")"
eq "the published marker starts only the free issue, and holds the other behind the running one" "1 1" "$(grep -c '\"units\":\[{\"issues\":\[402\],\"areas\":\[\"beds\"\]}\]' "$rs_dir/comment") $(grep -c '\"held\":\[{\"issues\":\[500\],\"waitsOn\":\[301\]' "$rs_dir/comment")"
eq "plan.sh hands the round's own running units and titles to publish_proposal (#2820)" "1" "$(grep -c 'publish_proposal "\$round" "\$units" "\$areas_text" "\$facts" "\$sized_said" "\$stall_said" "\${run_units:-}" "\${issue_titles:-}"' "$root/scripts/drive/plan.sh")"
# A start asked for by name reshapes the proposal before anything starts.
pp_c=$(printf '2026-11-20T21:00:00Z\tmaya\tQueue request: start-now #233 by maya\n2026-11-20T21:01:00Z\tmaya\tQueue request: start-now #217 by maya\n2026-11-20T21:02:00Z\tsipnship[bot]\tQueue answer: start-now #217: started-now\n2026-11-20T21:03:00Z\tmallory\tQueue request: start-now #9 by maya\n')
eq "a Start now on one issue still owed leads the plan; an answered one and one in another's name do not" "233" "$(asked_now "$pp_c")"
# Several issues asked for after a Start round add up, each owed its own answer; an answer with its plain reason spends only its own (#3022).
pp_m=$(printf '2026-11-26T20:47:00Z\tsipnship[bot]\tQueue request: start-round by maya\n2026-11-26T20:48:00Z\tsipnship[bot]\tQueue request: start-now #214 by maya\n2026-11-26T20:48:10Z\tsipnship[bot]\tQueue request: start-now #223 by maya\n2026-11-26T20:48:20Z\tsipnship[bot]\tQueue request: start-now #230 by maya\n')
eq "three Start now presses for three issues are all led, in the order asked" "214 223 230" "$(asked_now "$pp_m")"
eq "and all owed beside the round's own press" "start-round by maya
start-now 214 by maya
start-now 223 by maya
start-now 230 by maya" "$(work_requests "$pp_m" 2026-11-26T00:00:00Z 2026-11-26T00:00:00Z)"
eq "a not-started answer with its reason spends only that issue's request" "start-round by maya
start-now 214 by maya
start-now 230 by maya" "$(work_requests "$pp_m
2026-11-26T21:00:00Z$(printf "	")sipnship[bot]$(printf "	")Queue answer: start-now #223: not-started: it shares the shed list with work in progress" 2026-11-26T00:00:00Z 2026-11-26T00:00:00Z)"
eq "the skill says a Start now that cannot start answers with its reason in plain words" "1" "$(grep -c 'start-now #N: not-started: WORDS' "$root/skills/project-drive/SKILL.md")"
eq "a rushed issue's unit comes first in the plan, so in the published round" "unit	217	Compost bins		src/compost/bins.ts" "$(rush_first "$pp_units" "$(asked_now "$(printf '2026-11-20T21:00:00Z\tmaya\tQueue request: start-now #217 by maya\n')")" | sed -n 1p)"
pp_k=$(printf '2026-11-20T13:00:00Z\tsipnship[bot]\tQueue request: start-next #212 by maya\n2026-11-20T13:05:00Z\tsipnship[bot]\tQueue answer: start-next #212: started-next\n2026-11-20T14:00:00Z\tsipnship[bot]\tQueue request: start-next #217 by maya\n2026-11-20T14:10:00Z\tsipnship[bot]\tQueue answer: start-next #217: cancelled\n')
eq "a request stands after its answer, until the builder cancels it" "212" "$(asked_cancelled "$pp_k" "$(asked_issues "$pp_k")")"
eq "a new press after a cancel asks again" "212 217" "$(asked_cancelled "$pp_k
2026-11-20T15:00:00Z${pp_t}sipnship[bot]${pp_t}Queue request: start-next #217 by maya" "212 217")"
eq "plan.sh reads cancels and owed Start now requests (the third is the order a short look plans in, #3876)" "1 3" "$(grep -c 'asked=$(asked_cancelled "$drive_comments"' "$root/scripts/drive/plan.sh") $(grep -c 'asked_now "$drive_comments"' "$root/scripts/drive/plan.sh")"
# A Start this next for an issue outside the round the plan already proposed joins that very round, not only the
# one after it (#2944): the comment is read fresh every look (asked_issues, asked_cancelled), leads the units
# (rush_first) and takes a slot ahead of a bundle nobody asked for (apply_units), the same chain plan.sh runs.
pn_units="unit${pp_t}3 4${pp_t}Water | Tint${pp_t}both change the beds${pp_t}src/beds/
unit${pp_t}5${pp_t}Map${pp_t}${pp_t}src/map/"
pn_comments=$(printf '2026-11-20T21:00:00Z\tmaya\tQueue request: start-next #5 by maya\n')
pn_asked=$(asked_cancelled "$pn_comments" "$(asked_issues "$pn_comments")")
eq "a Start next for an issue outside the round already proposed leads this same round" "dispatch 5${pp_t}Map" "$(apply_units "$(printf 'dispatch 1\ndispatch 2\nstop: x\n')" "$(rush_first "$pn_units" "$pn_asked")" 1 "" "" "$pn_asked" | sed -n 1p)"
# What starts is what the tab shows: the latest proposed round's units are the dispatches, whatever a numbered proposal said.
pa_dir=$(mktemp -d); mkdir -p "$pa_dir/bin"
cat > "$pa_dir/bin/gh" <<'FAKE'
#!/bin/sh
case "$*" in
  "auth status") exit 0 ;;
  *labels=drive*) printf '99\tdrive,drive:auto\t3\n' ;;
  "api user --jq .login") echo maya-drive ;;
  *labels=state:in-progress*) ;;
  *pulls?state=open*) ;;
  *issues/99/comments*) cat "$PA_DIR/comments" ;;
esac
exit 0
FAKE
chmod +x "$pa_dir/bin/gh"; mkdir -p "$pa_dir/.claude"; printf '%s\n' "$pp_areas" > "$pa_dir/.claude/areas.txt"  # in the sample project: a round naming other areas is read past (#5850)
pa_run() { printf '%s\n' "$1" > "$pa_dir/comments"; (cd "$pa_dir" && PA_DIR="$pa_dir" WORKTREE_ACCESS_CHECK=off PATH="$pa_dir/bin:$PATH" sh "$root/scripts/drive/approval.sh" 2>&1); }
pa_marker='2026-11-20T21:10:00Z	maya-drive	Proposed next round: 2 agents.\n<!-- sipnship-proposal {"status":"proposed","units":[{"issues":[212,214],"whyTogether":"both change the frost alerts area","areas":["frost"]},{"issues":[217],"areas":["compost"]}],"looked":"2026-11-20T21:10:00Z","held":[]} -->'
eq "a numbered proposal written after the published round starts the published units, and keeps its other goals" "drain 41 42
dispatch 212 214
dispatch 217
approved by Auto Drive" "$(pa_run "$pa_marker
2026-11-20T21:11:00Z	maya-drive	Proposal for Friday\\n1. dispatch 223 Seed packets\\n2. drain 41 42\\nstop: proposal ready for approval")"
eq "a dispatch the proposal wrote for the same unit keeps its First field" "dispatch 212 214
dispatch 217 Compost bins First: A fix for a failure on main
approved by Auto Drive" "$(pa_run "$pa_marker
2026-11-20T21:11:00Z	maya-drive	Proposal for Friday\\n1. dispatch 217 Compost bins First: A fix for a failure on main\\nstop: proposal ready for approval")"
eq "a proposal naming the same units keeps its own lines" "dispatch 212 214 Frost
dispatch 217 Compost
approved by Auto Drive" "$(pa_run "$pa_marker
2026-11-20T21:11:00Z	maya-drive	Proposal for Friday\\n1. dispatch 212 214 Frost\\n2. dispatch 217 Compost\\nstop: proposal ready for approval")"
eq "a published round that proposes nothing starts nothing a numbered proposal named" "nothing: the proposed round has no goal in it, so there is nothing to start" "$(pa_run "2026-11-20T21:11:00Z	maya-drive	Proposal for Friday\\n1. dispatch 223 Seed packets\\nstop: proposal ready for approval
2026-11-20T21:12:00Z	maya-drive	Proposed next round: nothing to start.\\n<!-- sipnship-proposal {\"status\":\"proposed\",\"units\":[],\"looked\":\"2026-11-20T21:12:00Z\",\"held\":[]} -->")"
# Every look, timed or woken, runs the plan first, so the tab is fresh before the approval is read.
pw_dir=$(mktemp -d); mkdir -p "$pw_dir/bin"
printf '#!/bin/sh\necho "proposal for Friday"\necho "published: Published the round on #99: 1 agent, proposed."\n' > "$pw_dir/plan.sh"
printf '#!/bin/sh\nexit 1\n' > "$pw_dir/bin/gh"; chmod +x "$pw_dir/bin/gh"
eq "the wake runs the plan first and says what it published, then reads the approval" "published: Published the round on #99: 1 agent, proposed.
nothing: gh is not available or not signed in|proposal for Friday" "$(cd "$pw_dir" && WAKE_UPDATE=/dev/null WAKE_PREPARE=/dev/null WAKE_PLAN="$pw_dir/plan.sh" PATH="$pw_dir/bin:$PATH" sh "$root/scripts/drive/wake-check.sh")|$(sed -n 1p "$pw_dir/.scratch/drive/plan.txt")"
printf '#!/bin/sh\nprintf "proposal\\000 for Friday\\n"\n' > "$pw_dir/plan-nul.sh"
(cd "$pw_dir" && WAKE_UPDATE=/dev/null WAKE_PREPARE=/dev/null WAKE_PLAN="$pw_dir/plan-nul.sh" PATH="$pw_dir/bin:$PATH" sh "$root/scripts/drive/wake-check.sh" >/dev/null 2>&1)
eq "the plan's saved output never holds a null byte" "0" "$(tr -cd '\000' < "$pw_dir/.scratch/drive/plan.txt" | wc -c | tr -d ' ')"
printf '#!/bin/sh\necho "stop: rate-limited"\n' > "$pw_dir/plan.sh"
eq "a plan that printed no publish line is said as not published" "1" "$(cd "$pw_dir" && WAKE_UPDATE=/dev/null WAKE_PREPARE=/dev/null WAKE_PLAN="$pw_dir/plan.sh" PATH="$pw_dir/bin:$PATH" sh "$root/scripts/drive/wake-check.sh" | grep -c '^not published: ')"
# When the plan's own floor (round-lib.sh, budget_floor_wait) already stopped it reading anything, the rest of
# the tick waits for the same reason too, rather than reading the drive issue and the approval afresh (#2863).
printf '#!/bin/sh\necho "not published: GitHub'"'"'s hourly budget is nearly spent, so this look read nothing fresh; the Work tab still shows the last round it was given."\n' > "$pw_dir/plan.sh"
: > "$pw_dir/approval-called"; rm -f "$pw_dir/approval-called"
printf '#!/bin/sh\necho called >> "%s/approval-called"\n' "$pw_dir" > "$pw_dir/approval.sh"
pw_out=$(cd "$pw_dir" && WAKE_UPDATE=/dev/null WAKE_PREPARE=/dev/null WAKE_PLAN="$pw_dir/plan.sh" WAKE_APPROVAL="$pw_dir/approval.sh" PATH="$pw_dir/bin:$PATH" sh "$root/scripts/drive/wake-check.sh")
eq "a tick whose plan found the floor low says so too and reads no further" "nothing: GitHub's hourly budget is nearly spent; waiting for it to reset before reading anything else" "$(printf '%s\n' "$pw_out" | tail -n 1)"
eq "...and never reads the approval, since the plan already stopped before reading anything" "no" "$([ -f "$pw_dir/approval-called" ] && echo yes || echo no)"
# The installed copy is brought up by script first thing, whoever started the tick, and a release is prepared by script (#2052).
uf_dir=$(mktemp -d)
uf_list() { printf '{\n "plugins": {\n  "sipnship@sipnship": [\n   { "scope": "user", "version": "%s" }\n  ]\n }\n}\n' "$1" > "$uf_dir/list.json"; }
printf '#!/bin/sh\nsed "s/0.43.50/0.43.54/" "$SIPNSHIP_PLUGIN_LIST" > "$SIPNSHIP_PLUGIN_LIST.new" && cat "$SIPNSHIP_PLUGIN_LIST.new" > "$SIPNSHIP_PLUGIN_LIST"\n' > "$uf_dir/up-ok.sh"
printf '#!/bin/sh\necho "network down"\nexit 1\n' > "$uf_dir/up-bad.sh"
uf_run() { SIPNSHIP_PLUGIN_LIST="$uf_dir/list.json" SIPNSHIP_PUBLISHED=$1 UPDATE_INSTALLED="$uf_dir/$2" sh "$root/scripts/release/update-if-behind.sh"; }
uf_list 0.43.50
eq "a copy behind the published version is updated and the line says to which version" "plugin: moved from 0.43.50 to 0.43.54" "$(uf_run 0.43.54 up-ok.sh)"
eq "a copy on the published version is left alone" "plugin: current at 0.43.54" "$(uf_run 0.43.54 up-bad.sh)"
uf_list 0.43.50
eq "an update that fails says why and stops nothing" "plugin: could not update from 0.43.50 to 0.43.54 (network down)" "$(uf_run 0.43.54 up-bad.sh)"
eq "a copy on the newest published version says when a newer release has not been published, and why it cannot update" "plugin: current at 0.43.50, the newest the marketplace has; 0.43.58 is released but not published yet, so it cannot be updated" "$(SIPNSHIP_RELEASED=0.43.58 uf_run 0.43.50 up-bad.sh)"
eq "a release no newer than the published one changes nothing" "plugin: current at 0.43.50" "$(SIPNSHIP_RELEASED=0.43.50 uf_run 0.43.50 up-bad.sh)"
eq "the update never asks what kind of session started it" "0" "$(grep -ci "person's session" "$root/scripts/release/update-if-behind.sh")"
eq "the skill no longer leaves the update to the model's reading of the session" "0 2" "$(grep -c "not a person's session" "$root/skills/project-drive/SKILL.md") $(grep -c 'update-if-behind.sh' "$root/skills/project-drive/SKILL.md")"
# GitHub's tags list is ordered by the git ref's own order, not by version, so a repository with enough
# tags can fill one 30-item page before reaching the true newest; both the published and the released
# lookups must read every page, not just the first page's worth (#3308).
uf_pubbin="$uf_dir/pubbin"; mkdir -p "$uf_pubbin"
printf '#!/bin/sh\ncase "$*" in\n  *"--paginate"*"sipnship-plugin/tags"*) printf "plugin-v0.43.119\\nplugin-v0.43.120\\nplugin-v0.43.121\\nplugin-v0.43.122\\nplugin-v0.43.123\\nplugin-v0.43.179\\n" ;;\n  *"sipnship-plugin/tags"*) printf "plugin-v0.43.119\\nplugin-v0.43.120\\nplugin-v0.43.121\\nplugin-v0.43.122\\nplugin-v0.43.123\\n" ;;\n  *) exit 1 ;;\nesac\n' > "$uf_pubbin/gh"
chmod +x "$uf_pubbin/gh"
uf_list 0.43.50
eq "the newest published version is read from every page of tags, not the first page's worth alone" "plugin: could not update from 0.43.50 to 0.43.179 (network down)" "$(SIPNSHIP_PLUGIN_LIST="$uf_dir/list.json" UPDATE_INSTALLED="$uf_dir/up-bad.sh" PATH="$uf_pubbin:$PATH" sh "$root/scripts/release/update-if-behind.sh")"
uf_relbin="$uf_dir/relbin"; mkdir -p "$uf_relbin"
printf '#!/bin/sh\ncase "$*" in\n  *"--paginate"*"sipnship-plugin/tags"*) printf "plugin-v0.43.60\\n" ;;\n  *"sipnship-plugin/tags"*) printf "plugin-v0.43.60\\n" ;;\n  *"--paginate"*"sipnship/tags"*) printf "plugin-v0.43.119\\nplugin-v0.43.120\\nplugin-v0.43.121\\nplugin-v0.43.122\\nplugin-v0.43.123\\nplugin-v0.43.179\\n" ;;\n  *"sipnship/tags"*) printf "plugin-v0.43.119\\nplugin-v0.43.120\\nplugin-v0.43.121\\nplugin-v0.43.122\\nplugin-v0.43.123\\n" ;;\n  *) exit 1 ;;\nesac\n' > "$uf_relbin/gh"
chmod +x "$uf_relbin/gh"
uf_list 0.43.60
eq "the newest released version is also read from every page, so a stalled publish is still named with the true release, not a page-one stand-in" "plugin: current at 0.43.60, the newest the marketplace has; 0.43.179 is released but not published yet, so it cannot be updated" "$(SIPNSHIP_HOME="$uf_dir/home-rel" SIPNSHIP_PLUGIN_LIST="$uf_dir/list.json" PATH="$uf_relbin:$PATH" sh "$root/scripts/release/update-if-behind.sh")"
# A look every few minutes does not ask GitHub for the two tag lists each time (#5543): the answer of the last ten minutes
# stands while it says the copy is current, and a copy that is behind is always read afresh.
uf_cnt="$uf_dir/count"; : > "$uf_cnt"; mkdir -p "$uf_dir/nobin"; printf '#!/bin/sh\necho x >> "%s"\nexit 1\n' "$uf_cnt" > "$uf_dir/nobin/gh"; chmod +x "$uf_dir/nobin/gh"
uf_kept() { uf_o=$(SIPNSHIP_HOME="$uf_dir/home-rel" SIPNSHIP_PLUGIN_LIST="$uf_dir/list.json" PATH="$uf_dir/nobin:$PATH" sh "$root/scripts/release/update-if-behind.sh"); echo "$uf_o|$(wc -l < "$uf_cnt" | tr -d ' ')"; }
eq "the tag lists read a few minutes ago are used again, not asked for again, and say the same" "plugin: current at 0.43.60, the newest the marketplace has; 0.43.179 is released but not published yet, so it cannot be updated|0" "$(uf_kept)"
eq "...but not once they are older than the limit" "plugin: not checked (the newest published version could not be read)|1" "$(UPDATE_CHECK_SECONDS=0 uf_kept)"
uf_list 0.43.40
eq "a copy behind what was kept is never judged from it: GitHub is asked again" "plugin: could not update from 0.43.40 to 0.43.60 (network down)" "$(SIPNSHIP_HOME="$uf_dir/home-rel" UPDATE_INSTALLED="$uf_dir/up-bad.sh" SIPNSHIP_PLUGIN_LIST="$uf_dir/list.json" PATH="$uf_relbin:$PATH" sh "$root/scripts/release/update-if-behind.sh")"
printf '#!/bin/sh\necho "plugin: moved from 0.43.50 to 0.43.54"\n' > "$pw_dir/up.sh"
printf '#!/bin/sh\necho "release: opened pull request #2151 for 0.43.55 (issue #2150)"\n' > "$pw_dir/prep.sh"
printf '#!/bin/sh\necho "proposal for Friday"\necho "published: Published the round on #99: 1 agent, proposed."\n' > "$pw_dir/plan.sh"
eq "the wake check updates the copy before the plan and prepares a release beside it, and says both" "plugin: moved from 0.43.50 to 0.43.54
published: Published the round on #99: 1 agent, proposed.
release: opened pull request #2151 for 0.43.55 (issue #2150)" "$(cd "$pw_dir" && WAKE_UPDATE="$pw_dir/up.sh" WAKE_PREPARE="$pw_dir/prep.sh" WAKE_PLAN="$pw_dir/plan.sh" PATH="$pw_dir/bin:$PATH" sh "$root/scripts/drive/wake-check.sh" | sed -n 1,3p)"
# The release script, on a small repository with a bare origin; the issue, the bump and the pull request are stand-ins.
pr_dir=$(mktemp -d); pr_gh="$pr_dir/bin"; mkdir -p "$pr_gh" "$pr_dir/origin.git"
printf '#!/bin/sh\ncase "$*" in *tags*) echo plugin-v0.43.54 ;; *) exit 1 ;; esac\n' > "$pr_gh/gh"; chmod +x "$pr_gh/gh"
git init -q --bare "$pr_dir/origin.git"
git init -q -b main "$pr_dir/maya-garden"
(
  cd "$pr_dir/maya-garden" && git config user.email t@t && git config user.name t && git config core.autocrlf false
  mkdir -p plugin/.claude-plugin plugin/scripts/release .scratch
  printf '{\n  "name": "sipnship",\n  "version": "0.43.54"\n}\n' > plugin/.claude-plugin/plugin.json
  printf '#!/bin/sh\ncd "$(dirname "$0")/../../.." || exit 1\nsed "s/\\"version\\": \\"[^\\"]*\\"/\\"version\\": \\"$1\\"/" plugin/.claude-plugin/plugin.json > plugin/.claude-plugin/plugin.json.new && cat plugin/.claude-plugin/plugin.json.new > plugin/.claude-plugin/plugin.json && rm plugin/.claude-plugin/plugin.json.new\n' > plugin/scripts/release/bump.sh
  printf '.scratch/\n' > .gitignore
  git add -A && git commit -q -m "Release the plugin as 0.43.54" && printf 'a\n' > plugin/watering.txt && git add -A && git commit -q -m "A plugin change" && git remote add origin "$pr_dir/origin.git" && git push -q origin main
) >/dev/null 2>&1
printf '#!/bin/sh\ncp "$2" "%s/issue-seen.txt"\necho "Filed issue #501: https://example.test/501"\n' "$pr_dir" > "$pr_dir/issue-open.sh"
printf '#!/bin/sh\ncat .scratch/body.md > "%s/body-seen.txt"\necho "Opened pull request #502: https://example.test/502"\n' "$pr_dir" > "$pr_dir/pr-open.sh"
printf '#!/bin/sh\ncase "$2" in claim) echo "claimed tok" ;; *) echo released ;; esac\n' > "$pr_dir/claim.sh"
: > "$pr_dir/pulls.txt"
pr_run() { (cd "$pr_dir/maya-garden" && PATH="$pr_gh:$PATH" PREPARE_ISSUES="$pr_dir/issues.txt" PREPARE_PULLS="$pr_dir/pulls.txt" PREPARE_CLAIM="$pr_dir/claim.sh" ISSUE_OPEN="$pr_dir/issue-open.sh" PR_OPEN="$pr_dir/pr-open.sh" PREPARE_WORKTREES="$pr_dir/worktrees" sh "$root/scripts/release/prepare.sh" "$@" 2>/dev/null); }
: > "$pr_dir/issues.txt"
eq "a plugin change on main with no release open is announced by a dry run" "release: would prepare 0.43.55 (1 plugin changes unreleased)" "$(pr_run --dry-run)"
printf '600\tRelease the plugin as 0.43.55\n' > "$pr_dir/pulls.txt"
eq "a release already open (a pull request) is named and none is prepared" "release: 0.43.55 is already open (#600)" "$(pr_run)"
: > "$pr_dir/pulls.txt"
eq "with none open the issue is filed, the bump made and the pull request opened" "release: opened pull request #502 for 0.43.55 (issue #501)" "$(pr_run)"
eq "the release branch carries the bump and the body closes the issue" "0.43.55 1" "$(git -C "$pr_dir/worktrees/release-0-43-55" show HEAD:plugin/.claude-plugin/plugin.json | sed -n 's/.*"version": "\(.*\)".*/\1/p') $(grep -c '^Closes #501$' "$pr_dir/body-seen.txt")"
eq "the issue it files opens with a Touches line, so the filing script accepts it" "Touches: plugin/scripts/release/ plugin/.claude-plugin/plugin.json plugin/package.json" "$(sed -n 1p "$pr_dir/issue-seen.txt")"
printf '#!/bin/sh\ncase "$*" in *POST*) printf "501\\thttps://example.test/501\\n" ;; *) exit 1 ;; esac\n' > "$pr_gh/gh"
eq "the body it files is accepted by the real filing script, which refuses a body with no Touches line" "Filed issue #501: https://example.test/501 2" "$(PATH="$pr_gh:$PATH" sh "$root/templates/scripts/issue-open.sh" T "$pr_dir/issue-seen.txt" state:ready 2>&1) $(printf 'Release it\n' > "$pr_dir/bare.md"; PATH="$pr_gh:$PATH" sh "$root/templates/scripts/issue-open.sh" T "$pr_dir/bare.md" state:ready >/dev/null 2>&1; echo $?)"
printf '502\tRelease the plugin as 0.43.55\n' > "$pr_dir/pulls.txt"
eq "a second look finds the pull request and prepares nothing more" "release: 0.43.55 is already open (#502)" "$(pr_run)"
eq "the wake check runs the release script" "1" "$(grep -c 'release/prepare.sh' "$root/scripts/drive/wake-check.sh")"
# The nightly audit names an installed copy more than an hour behind.
ia_dir=$(mktemp -d)
printf '{\n "plugins": {\n  "sipnship@sipnship": [\n   { "scope": "user", "version": "0.43.50" }\n  ]\n }\n}\n' > "$ia_dir/list.json"
ia_run() { SIPNSHIP_PLUGIN_LIST="$ia_dir/list.json" SIPNSHIP_PUBLISHED=$1 SIPNSHIP_PUBLISHED_AT=$2 AUDIT_NOW=$3 sh "$root/templates/scripts/ci/installed-copy-audit.sh"; }
eq "a copy 4 releases and 3 hours behind is named" "The installed plugin copy is on 0.43.50, 4 releases behind 0.43.54, which was published 3 hours ago; the drive updates it first thing in every round, so the update is failing or no round is running. Run sh plugin/scripts/release/update-installed.sh." "$(ia_run 0.43.54 1000000 1010900)"
eq "a copy behind for 30 minutes is not named" "" "$(ia_run 0.43.54 1000000 1001800)"
eq "a current copy is not named" "" "$(ia_run 0.43.50 1000000 1090000)"
eq "the project's copy of the installed-copy audit is the template's, owned, and called by both workflows" "same 1 2" "$(cmp -s "$root/templates/scripts/ci/installed-copy-audit.sh" "$root/../scripts/ci/installed-copy-audit.sh" && echo same || echo differ) $(grep -c '^scripts/ci/installed-copy-audit.sh$' "$root/templates/OWNED.txt") $(grep -c 'installed-copy-audit.sh' "$root/../scripts/ci/nightly-audit.sh" "$root/templates/scripts/ci/nightly-audit.sh" | awk -F: '{ s += ($2 > 0) } END { print s }')"
eq "the builder's answer to an ask wakes the drive" "yes no" "$(wake_event_wanted issue_comment "$(printf 'Maya chose Water at dawn.\nBuilder answer: #233 choice 1 by maya')") $(wake_event_wanted issue_comment 'Builder answers are welcome')"
eq "the wake workflow hears it too, in its look condition and its place in line (#3646)" "2" "$([ -f "$root/../.github/workflows/drive-wake.yml" ] || { echo 1; exit 0; }; grep -c "contains(github.event.comment.body, 'Builder answer: #')" "$root/../.github/workflows/drive-wake.yml")"
eq "the skill leaves publishing to the plan, and starts only the published units" "1 1 0" "$(grep -c 'The plan publishes its own proposal' "$root/skills/project-drive/SKILL.md") $(grep -c 'what starts is the published round' "$root/skills/project-drive/SKILL.md") $(grep -c 'write the round to `.scratch/drive/round.txt`' "$root/skills/project-drive/SKILL.md")"
# The nightly audit names a proposed round over an hour old while ready work waits.
pq_dir=$(mktemp -d); mkdir -p "$pq_dir/bin"
cat > "$pq_dir/bin/gh" <<'FAKE'
#!/bin/sh
case "$*" in
  *labels=drive*) printf '99\t3\n' ;;
  *labels=state:ready*) echo "$PQ_READY" ;;
  *labels=state:%20ready*) echo 0 ;;
  *issues/99/comments*) printf '%s\t%s\n' 1763672160 "$PQ_LOOKED" ;;
esac
exit 0
FAKE
chmod +x "$pq_dir/bin/gh"
pq_run() { PQ_READY=$1 PQ_LOOKED=$2 NOW=$3 GH_REPO=maya/rooftop-garden PATH="$pq_dir/bin:$PATH" sh "$root/templates/scripts/ci/proposal-audit.sh"; }
eq "a proposed round three hours old with ready work is named" "The proposed round on #99 is 3 hours old while 4 ready issue(s) wait: the drive has not looked, or looked and did not publish. Its round report says why on a \"not published:\" line." "$(pq_run 4 '' $((1763672160 + 3 * 3600 + 60)))"
eq "a fresh look, or no ready work, says nothing" "|" "$(pq_run 4 '' $((1763672160 + 1800)))|$(pq_run 0 '' $((1763672160 + 3 * 3600)))"
eq "the look's own time counts over the comment's" "" "$(pq_run 4 "$(date -u -d @$((1763672160 + 3 * 3600 - 600)) +%Y-%m-%dT%H:%M:%SZ)" $((1763672160 + 3 * 3600)))"
eq "the audit workflow runs it and the plugin owns it" "1 1" "$(grep -c 'looks=$(sh scripts/ci/proposal-audit.sh' "$root/templates/scripts/ci/nightly-audit.sh") $(grep -c '^scripts/ci/proposal-audit.sh$' "$root/templates/OWNED.txt")"
block_end
