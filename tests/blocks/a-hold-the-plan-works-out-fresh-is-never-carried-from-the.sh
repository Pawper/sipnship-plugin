section 'a hold the plan works out fresh is never carried from the last round (drive)'
. "$root/scripts/drive/held-round-lib.sh"; . "$root/scripts/drive/area-plan-lib.sh"; . "$root/scripts/drive/bundle-lib.sh"; . "$root/scripts/drive/guess-lib.sh"; . "$root/scripts/drive/hold-reasons-lib.sh"; . "$root/scripts/drive/propose-lib.sh"
fh_t=$(printf '\t')
# The round published at 2026-11-21T12:23:01Z, in shape: holds that name nothing they wait on, in the words the plan writes fresh each run, naming units whose issues had closed.
fh_c="2026-11-21T12:23:01Z${fh_t}sipnship[bot]${fh_t}"'<!-- sipnship-proposal {"status":"proposed","units":[],"looked":"2026-11-21T12:23:15Z","held":[{"issues":[257],"waitsOn":[],"areas":[],"why":"Its pull request (#2172) is held for your read; no agent is started on it"},{"issues":[2198],"waitsOn":[],"areas":[],"why":"Its area is not known: it names no file, and “Frost alerts show the night low” is running. Name its files or area to place it"},{"issues":[2189],"waitsOn":[],"areas":[],"why":"Waits for “Frost alerts show the night low” to land first, since it changes the same files"},{"issues":[2179],"waitsOn":[],"areas":[],"why":"Waits for “Frost alerts show the night low” to land first, since it changes the same files"},{"issues":[2163],"waitsOn":[],"areas":[],"why":"Waits for “Tint the beds by moisture” to land first, since it changes the same files"}]} -->'
fh_facts="issue${fh_t}257${fh_t}Compost bins${fh_t}state:ready${fh_t}2026-11-01T00:00:00Z
issue${fh_t}2198${fh_t}Water the roof${fh_t}state:ready${fh_t}2026-11-01T00:00:00Z
issue${fh_t}2189${fh_t}Seed order${fh_t}state:ready${fh_t}2026-11-01T00:00:00Z
issue${fh_t}2179${fh_t}Map the beds${fh_t}state:ready${fh_t}2026-11-01T00:00:00Z
issue${fh_t}2163${fh_t}Plant list${fh_t}state:ready${fh_t}2026-11-01T00:00:00Z
issue${fh_t}3000${fh_t}Pot shop${fh_t}state:ready${fh_t}2026-11-01T00:00:00Z"
eq "a round of holds that name nothing and are worked out fresh carries none of them, so machines never sit idle behind a stale wait" "" "$(published_holds "$fh_c" "$fh_facts" "$(printf '2172\n')" '1 2' '')"
fh_named='<!-- sipnship-proposal {"status":"proposed","units":[],"held":[{"issues":[3000],"waitsOn":[2179],"areas":[],"why":"Waits on the seed supplier to confirm"},{"issues":[2189],"waitsOn":[2179],"areas":[],"why":"Waits for “Frost alerts” to land first, since it changes the same files"}]} -->'
fh_c2="2026-11-21T12:23:01Z${fh_t}sipnship[bot]${fh_t}${fh_named}"
eq "a hold the drive wrote that names an open issue is carried; an overlap hold is not, even when it names one" "3000" "$(published_holds "$fh_c2" "$fh_facts" '' '1' '' | cut -f2)"
eq "a hold that names an issue that has closed is not carried" "" "$(published_holds "$fh_c2" "$(printf '%s\n' "$fh_facts" | grep -v "^issue${fh_t}2179")" '' '1' '' | cut -f2)"
# An overlap hold records the unit's issues, whichever way the plan finds it.
fh_list='water src/water/'
fh_units=$(printf 'unit\t41\tWater the roof beds on a timer\t\tsrc/water/timer.ts\n')
fh_held=$(area_units "$fh_list" "$fh_units" "$(printf '31 32\twater\n')" "$(printf '31\tRedesign the irrigation plan\n')")
eq "an issue in the area a running unit owns records that unit's issues" "hold${fh_t}41${fh_t}Water the roof beds on a timer${fh_t}After: Redesign the irrigation plan [area: water] (after: 31 32)" "$fh_held"
eq "an issue touching a running unit's files, with no areas list, records that unit's issue" "hold${fh_t}41${fh_t}Water the roof beds${fh_t}After: Hook fix [shares: plugin/hooks/a.sh] (after: 31)" "$(plan_units "$(printf '41\tWater the roof beds\tplugin/hooks/a.sh\n')" "$(printf 'Hook fix\tplugin/hooks/a.sh\t31\n')")"
eq "an issue with no known area beside a running unit records that unit's issues" "(after: 31 32)" "$(unplaced_holds "$(printf 'unit\t41\tWater the roof beds\t\tnotes/x.txt\n')" "$(printf '41\tWater the roof beds\t\n')" "$(printf '31 32\twater\n')" "$(printf '31\tRedesign\n')" | sed 's/.*it \((after:[^)]*)\)$/\1/')"
fh_round=$(printf 'hold 41\tWater the roof beds\t%s\n' "$(printf '%s' "$fh_held" | cut -f4)")
fh_file=$(round_file "$fh_round" "$(printf 'unit\t41\tWater the roof beds\t\tsrc/water/timer.ts\n')" "$fh_list" 41 "" "" | grep '^hold:')
eq "the round file carries it as after:, so the published hold names what it waits on" "hold: 41 | why: Waits for \"Redesign the irrigation plan\" to land first, since both are in the water area | after: 31 32 | areas: none" "$fh_file"
fh_dir=$(mktemp -d); echo "none none" > "$fh_dir/areas.txt"
printf 'status: proposed\nhold: 41 | why: Waits for “Redesign” to land first, since it changes the same files | areas: none\n' > "$fh_dir/bare.txt"
printf 'status: proposed\nhold: 41 | why: Waits for “Redesign” to land first | after: 31 32 | areas: none\n' > "$fh_dir/named.txt"
eq "publish-round.sh refuses a hold that says it waits and names nothing" "The round was not published: a hold that says it waits for something names it" "$(sh "$root/scripts/drive/publish-round.sh" --dry-run --areas "$fh_dir/areas.txt" "$fh_dir/bare.txt" 2>&1 | cut -c1-77)"
eq "and records the issues in waitsOn when it names them" "1" "$(sh "$root/scripts/drive/publish-round.sh" --dry-run --areas "$fh_dir/areas.txt" "$fh_dir/named.txt" 2>&1 | grep -c '"waitsOn":\[31,32\]')"
# A round that holds every ready issue says so, naming the reason most of them share.
fh_stall=$(printf 'hold 1\tA\tAfter: Frost alerts (after: 9)\nhold 2\tB\tWaits for "Frost alerts" to land first, since it changes the same files\nhold 3\tC\tIts area is not known: it names no file, and "Frost alerts" is running. Name its files or area to place it\n')
eq "a stall names the unit most held issues wait for" "stall: every ready issue is held (3), and nothing in it waits on you; 2 of them wait for \"Frost alerts\" to land, the reason most share" "$(stall_note "$fh_stall" 4)"
eq "a stall with no shared reason says nothing more" "stall: every ready issue is held (2), and nothing in it waits on you" "$(stall_note "$(printf 'hold 1\tA\tAfter: B (after: 1)\nhold 2\tC\tAfter: D (after: 2)\n')" 4)"
# A title an owner writes can hold any character: an accented letter, a curly mark and an em dash
# stay whole through hold_reasons, the round file and the comment publish-round.sh posts, on
# Windows, since this library's own wrapper is a plain ASCII quote and never a command-line
# argument the title's bytes pass through (#2397).
uc_title='Café plan — the “bed map”'
uc_facts=$(printf 'issue\t60\tWaits on something\tstate: ready\t\tafter #61\nissue\t61\t%s\tstate: waiting-on-owner\t\t\n' "$uc_title")
uc_round=$(hold_reasons "$uc_facts" | sed 's/^hold\t\([0-9]*\)\t/hold \1\t/')
eq "hold_reasons wraps the title in a plain quote, keeping the title's own characters whole" "hold 60${fh_t}Waits on something${fh_t}Waits on your answer on \"${uc_title}\" (after: 61)" "$uc_round"
uc_dir=$(mktemp -d); echo "none none" > "$uc_dir/areas.txt"
printf '%s\n' "$(round_file "$uc_round" "" "" "$(printf '60\n')" "")" > "$uc_dir/round.txt"
uc_pub=$(sh "$root/scripts/drive/publish-round.sh" --dry-run --areas "$uc_dir/areas.txt" "$uc_dir/round.txt")
eq "the comment's plain line keeps the title's accented letter, curly mark and em dash whole" "- Waiting: #60: Waits on your answer on \"${uc_title}\"" "$(printf '%s\n' "$uc_pub" | grep '^- Waiting')"
eq "the JSON marker posted to the issue keeps them whole too" "1" "$(printf '%s\n' "$uc_pub" | grep -cF "\"why\":\"Waits on your answer on \\\"${uc_title}\\\"\"")"
eq "plan.sh hands the running unit's issue number to the plan" "1" "$(grep -c 'running="${running}${title}${tab}${g}${tab}${num}' "$root/scripts/drive/plan.sh")"
