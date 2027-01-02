section 'a hold the plan works out fresh is never carried from the last round (drive)'
. "$root/scripts/drive/held-round-lib.sh"; . "$root/scripts/drive/area-plan-lib.sh"; . "$root/scripts/drive/bundle-lib.sh"; . "$root/scripts/drive/guess-lib.sh"; . "$root/scripts/drive/hold-reasons-lib.sh"; . "$root/scripts/drive/propose-lib.sh"; . "$root/scripts/drive/hold-reasons-lib.sh"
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
eq "the plan hands the running unit's issue number on" "1" "$(grep -cF 'print "U\t" title "\t" g "\t" num' "$root/scripts/drive/plan-ready-lib.sh")"
# An issue that says it is not to start before a day is held until that day (#5310).
. "$root/scripts/drive/plan-holds-lib.sh"
nb_facts=$(printf 'issue\t70\tOrder the frost cloth\tstate:ready\t\t\nissue\t71\tPaint the planters\tstate:ready\t\t\nissue\t72\tPlan the spring beds\tstate:in-progress\t\t\n')
nb_dates=$(printf '70\t2026-12-28\tMonday 2026-12-28\n72\t2026-12-28\t2026-12-28\n')
eq "before the day, the Ready issue that names it is held, saying so plainly; others are not" "hold${fh_t}70${fh_t}Order the frost cloth${fh_t}Not to start before Monday 2026-12-28, as the issue says" "$(not_before_holds "$nb_facts" "$nb_dates" 2026-12-27)"
eq "on the day itself it is planned like any other" "" "$(not_before_holds "$nb_facts" "$nb_dates" 2026-12-28)"
eq "the plan reads the hold from the issues' own text, on this machine's day" "hold 70" "$(gh() { printf '70\t2999-01-04\tFriday 2999-01-04\n'; }; not_before_ready_holds "$nb_facts" | awk -F'\t' '{ print $1, $2 }')"
eq "a read that fails holds nothing" "" "$(gh() { return 1; }; not_before_ready_holds "$nb_facts")"
eq "a hold on a date is never carried into a later round" "" "$(published_holds "2026-11-21T12:23:01Z${fh_t}sipnship[bot]${fh_t}"'<!-- sipnship-proposal {"status":"proposed","units":[],"held":[{"issues":[3000],"waitsOn":[],"areas":[],"why":"Not to start before Monday 2026-12-28, as the issue says"}]} -->' "$fh_facts" '' '1' '')"
eq "the plan asks for it with every other hold" "1" "$(grep -c 'not_before_ready_holds "$facts"' "$root/scripts/drive/plan-reasons-lib.sh")"
# The date an agent gave as it released holds the issue too, and a look short of time still holds (#6189).
eq "a date from a release note holds, and says who said it" "hold${fh_t}71${fh_t}Paint the planters${fh_t}Not to start before 2026-12-28, as the agent that was started on it said" "$(not_before_holds "$nb_facts" "$(printf '71\t2026-12-28\t2026-12-28\tnote\n')" 2026-12-27)"
nb_stub() { case "$*" in *search/issues*) printf '71\n' ;; *issues/71/comments*) printf '71\t2999-02-01\t2999-02-01\tnote\n' ;; *) return 0 ;; esac; }
nb_kept=$(mktemp -d)/dates.tsv
eq "the plan reads the release note of a Ready issue" "hold 71" "$(gh() { nb_stub "$@"; }; PLAN_DATES_KEPT=$nb_kept; not_before_ready_holds "$nb_facts" | awk -F'\t' '{ print $1, $2 }')"
eq "a look with no time to read holds from what was kept" "hold 71" "$(PLAN_DATES_KEPT=$nb_kept; not_before_kept_holds "$nb_facts" | awk -F'\t' '{ print $1, $2 }')"
eq "and so does a read that fails" "hold 71" "$(gh() { return 1; }; PLAN_DATES_KEPT=$nb_kept; not_before_ready_holds "$nb_facts" | awk -F'\t' '{ print $1, $2 }')"
eq "past the soft deadline the kept holds are taken" "kept x" "$(plan_time_short() { echo yes; }; plan_elapsed() { :; }; plan_soft_deadline() { :; }; k() { echo "kept $1"; }; f() { echo "full $1"; }; plan_hold_read_or k f x)"
sg_facts=$(printf 'issue\t80\tWater the rooftop beds\tstate:ready\t\t\nissue\t81\tPlan the spring beds\tstate:ready\t\t\nissue\t82\tOrder the frost cloth\tstate:ready\t\t\n')
sg_marks=$(printf '80\twait\tthe watering alert on the roof\n81\twait\tthe frost banner\n81\tclear\t\n')
eq "an issue whose last line says it waits to be seen live is held with that reason and takes no slot; others are not" "hold${fh_t}80${fh_t}Water the rooftop beds${fh_t}Built; only waits to be seen live (the watering alert on the roof), so nothing is started on it" "$(sighting_holds "$sg_facts" "$sg_marks")"
eq "a later line that it was seen or failed puts it back" "" "$(sighting_holds "$sg_facts" "$(printf '80\twait\tthe watering alert\n80\tclear\t\n')")"
eq "a sighting asked for again after it was seen holds again" "hold 80" "$(sighting_holds "$sg_facts" "$(printf '80\twait\tx\n80\tclear\t\n80\twait\ty\n')" | awk -F'\t' '{ print $1, $2 }')"
eq "a read that fails holds nothing" "" "$(gh() { return 1; }; sighting_ready_holds "$sg_facts")"
# The comments are read newest first for a bounded time, and what was read when the time ran out still counts (#5635).
sg_stub() { case "$*" in *issues/comments*) echo "$PLAN_GH_SECONDS" > "$sg_seen"; printf '%b' "$sg_comments_out"; return "$sg_rc_out" ;; *) return 0 ;; esac; }
sg_seen=$(mktemp); sg_rc_out=124
sg_comments_out='2026-12-23T01:00:00Z\t402\t80\twait\tthe watering alert\n2026-12-22T01:00:00Z\t401\t81\twait\tthe frost banner\n'
eq "a read stopped by its time still holds what it read" "hold 80 hold 81" "$(gh() { sg_stub "$@"; }; sighting_ready_holds "$sg_facts" | awk -F'\t' '{ printf "%s%s %s", (NR > 1 ? " " : ""), $1, $2 }')"
eq "the read is given its own short time, not the plan's whole bound" "30" "$(cat "$sg_seen")"
sg_comments_out='2026-12-23T01:00:00Z\t402\t80\tclear\t\n2026-12-22T01:00:00Z\t401\t80\twait\tthe watering alert\n'
eq "read newest first, a later line that it was seen puts the issue back, whatever order the lines came in" "" "$(gh() { sg_stub "$@"; }; sighting_ready_holds "$sg_facts")"
sg_rc_out=1
eq "a read that fails for any other reason holds nothing" "" "$(gh() { sg_stub "$@"; }; sighting_ready_holds "$sg_facts")"
eq "the read asks for the newest comments first" "1" "$(grep -c 'sort=updated&direction=desc' "$root/scripts/drive/plan-holds-lib.sh")"
eq "the plan asks for it with every other hold" "1" "$(grep -c 'sighting_ready_holds "$facts"' "$root/scripts/drive/plan-reasons-lib.sh")"
# What was read is kept with the time its read began, so the next look reads only what was written or edited since (#5702).
sg_cache=$(mktemp -d)/marks.tsv; sg_asked=$(mktemp)
sg_kept_stub() { case "$*" in *issues/comments*) printf '%s\n' "$*" | sed -n 's/.*since=\([^&]*\)&.*/\1/p' > "$sg_asked"; printf '%b' "$sg_comments_out"; return "$sg_rc_out" ;; *) return 0 ;; esac; }
sg_look() { (gh() { sg_kept_stub "$@"; }; PLAN_SIGHTING_CACHE=$sg_cache; sighting_ready_holds "$sg_facts") | awk -F'\t' '{ printf "%s%s %s", (NR > 1 ? " " : ""), $1, $2 }'; }
sg_now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
sg_rc_out=0; sg_comments_out="$sg_now"'\t501\t80\twait\tthe watering alert\n'"$sg_now"'\t502\t81\twait\tthe frost banner\n'
eq "a first look reads the window and keeps what it read" "hold 80 hold 81" "$(sg_look)"
sg_first=$(awk -F'\t' 'NR == 1 { print $2 }' "$sg_cache")
sg_comments_out=""
eq "a later look holds from what was kept, with nothing new to read" "hold 80 hold 81" "$(sg_look)"
eq "and asks only for what changed since the look before" "$sg_first" "$(cat "$sg_asked")"
sg_comments_out="$sg_now"'\t501\t80\tseen\t\n'
eq "a comment edited since replaces what was kept of it" "hold 81" "$(sg_look)"
sg_comments_out="$sg_now"'\t503\t81\tclear\t\n'
eq "a later comment that it was seen puts the issue back" "" "$(sg_look)"
printf '@\t2026-01-01T00:00:00Z\n%s\t502\t81\twait\tthe frost banner\n' "$sg_now" > "$sg_cache"; sg_rc_out=1; sg_comments_out=""
eq "a time older than the window starts afresh, and a failed first read holds nothing" "" "$(sg_look)"
printf '@\t%s\n%s\t502\t81\twait\tthe frost banner\n' "$sg_now" "$sg_now" > "$sg_cache"
eq "a read that fails holds from what was kept" "hold 81" "$(sg_look)"
sg_rc_out=124
eq "a later read cut short still holds what was kept" "hold 81" "$(sg_look)"
eq "and does not move the time on, so what it missed is read again" "$sg_now" "$(awk -F'\t' 'NR == 1 { print $2 }' "$sg_cache")"
eq "the plan keeps the marks between looks" "1" "$(grep -c 'PLAN_SIGHTING_CACHE=.scratch/drive/sighting-marks.tsv' "$root/scripts/drive/plan-reasons-lib.sh")"
# A dispatch already recorded done is held while its issue is unchanged, and forgotten once it changes (#5272).
dh_facts=$(printf 'issue\t90\tWater the rooftop beds\tstate:ready\t2026-12-21T09:00:00Z\tTouches: src/water.ts\nissue\t91\tShade the seedlings\tstate:ready\t2026-12-21T09:00:00Z\t\nissue\t92\tOrder the frost cloth\tstate:in-progress\t2026-12-21T09:00:00Z\t\n')
dh_done=$(printf 'dispatch 90 Water the rooftop beds\ndispatch 91\tShade the seedlings\ndispatch 92\nmerge 400\n')
dh_why="An agent was already sent for it and found nothing to start; it is proposed again when the issue changes"
eq "a Ready issue whose dispatch is recorded done is held, in plain words; one at work is left to its own lines" "hold${fh_t}90${fh_t}Water the rooftop beds${fh_t}${dh_why}
hold${fh_t}91${fh_t}Shade the seedlings${fh_t}${dh_why}" "$(done_holds "$dh_facts" "$dh_done" "$(printf '90\t2026-12-21T10:00:00Z\n91\t2026-12-21T10:00:00Z\n')" '')"
eq "an issue changed since the record is forgotten, not held" "forget${fh_t}dispatch 90 Water the rooftop beds
hold 91" "$(done_holds "$dh_facts" "$dh_done" "$(printf '90\t2026-12-21T08:00:00Z\n91\t2026-12-21T10:00:00Z\n')" '' | awk -F'\t' '$1 == "hold" { print $1, $2; next } { print }')"
eq "a record with no time of its own reads the file's time" "hold 90 hold 91" "$(done_holds "$dh_facts" "$dh_done" '' 2026-12-21T10:00:00Z | awk -F'\t' '{ printf "%s%s %s", (n++ ? " " : ""), $1, $2 }')"
. "$root/tests/plan-ready-case.sh"
dh_board=$(printf '%s\n%s\n' "$(prc_row 90 'Water the rooftop beds' 'Change the timer.' 'src/water.ts')" "$(prc_row 93 'Water the planters' 'Same timer.' 'src/water.ts')")
eq "the held issue takes no place in the round and holds nothing behind it: the one sharing its file is planned" "93" "$(plan_case "$dh_board" '' '' "$(printf 'hold\t90\tWater the rooftop beds\t%s\n' "$dh_why")" | awk -F'\t' '$1 != "hold" { print $1 }')"
dh_dir=$(mktemp -d); mkdir -p "$dh_dir/.scratch/drive"; printf '%s\n' "$dh_done" > "$dh_dir/.scratch/drive/done.tsv"; printf '90\t2026-12-21T08:00:00Z\n91\t2026-12-21T10:00:00Z\n' > "$dh_dir/.scratch/drive/done-at.tsv"
eq "a dry run changes no record" "hold 91|1" "$(cd "$dh_dir" && PLAN_PUBLISH=no done_ready_holds "$dh_facts" | cut -f1,2 | tr '\t' ' ')|$(grep -c '^dispatch 90' "$dh_dir/.scratch/drive/done.tsv")"
eq "the plan forgets a changed record, so the approval does not drop what it proposes" "hold 91|0|1" "$(cd "$dh_dir" && done_ready_holds "$dh_facts" | cut -f1,2 | tr '\t' ' ')|$(grep -c '^dispatch 90' "$dh_dir/.scratch/drive/done.tsv")|$(grep -c '^merge 400' "$dh_dir/.scratch/drive/done.tsv")"
rm -rf "$dh_dir"
dh_dir=$(mktemp -d); (cd "$dh_dir" && sh "$root/scripts/drive/goal-done.sh" "$(printf 'dispatch 90 91 Water 3 beds')" >/dev/null)
eq "goal-done.sh records when, for each issue of a dispatch and no title word" "90 91" "$(cut -f1 "$dh_dir/.scratch/drive/done-at.tsv" | tr '\n' ' ' | sed 's/ $//')"
rm -rf "$dh_dir"
eq "the plan asks for it with every other hold" "1" "$(grep -c 'done_ready_holds "$facts"' "$root/scripts/drive/plan-reasons-lib.sh")"
# A look short of time holds what it could not read: claims, and the wait to be seen live (#6814).
. "$root/scripts/drive/claimed-lib.sh"; . "$root/scripts/drive/taken-lib.sh"
lt_dir=$(mktemp -d); lt_now=$(date +%s)
lt_facts=$(printf 'issue\t90\tWater the rooftop beds\tstate:ready\t\t\nissue\t91\tPlan the spring beds\tstate:ready\t\t\n')
printf '\n90\t5\t%s\tClaim: abc\t\n' "$lt_now" > "$lt_dir/claims.tsv"
eq "a look short of time holds an issue a kept live claim holds" "hold 90" "$(PLAN_CLAIMED_KEPT=$lt_dir/claims.tsv; claimed_kept_holds "$lt_facts" | awk -F'\t' '{ print $1, $2 }')"
eq "with no claims kept it holds nothing" "" "$(PLAN_CLAIMED_KEPT=$lt_dir/none.tsv; claimed_kept_holds "$lt_facts")"
lt_claims_gh() { case "$*" in *issues/comments*) printf '91\t6\t%s\tClaim: def\t\n' "$lt_now" ;; *) return 0 ;; esac; }
eq "a good read of the claims keeps them for the next look" "hold 91" "$(gh() { lt_claims_gh "$@"; }; PLAN_CLAIMED_KEPT=$lt_dir/claims.tsv; claimed_ready_holds "$lt_facts" >/dev/null; claimed_kept_holds "$lt_facts" | awk -F'\t' '{ print $1, $2 }')"
printf '90\twait\tthe watering alert on the roof\n' > "$lt_dir/bodies.tsv"
eq "a look short of time holds an issue kept as waiting to be seen live" "hold 90" "$(PLAN_SIGHTING_BODY_KEPT=$lt_dir/bodies.tsv; PLAN_SIGHTING_CACHE=$lt_dir/none-cache.tsv; sighting_kept_holds "$lt_facts" | awk -F'\t' '{ print $1, $2 }')"
printf '@\t2026-12-01T00:00:00Z\n2026-12-02T00:00:00Z\t9\t90\tclear\t\n' > "$lt_dir/cache.tsv"
eq "a kept later mark that it was seen puts it back" "" "$(PLAN_SIGHTING_BODY_KEPT=$lt_dir/bodies.tsv; PLAN_SIGHTING_CACHE=$lt_dir/cache.tsv; sighting_kept_holds "$lt_facts")"
eq "a read of the bodies that fails holds from what was kept" "hold 90" "$(gh() { return 1; }; PLAN_SIGHTING_BODY_KEPT=$lt_dir/bodies.tsv; PLAN_SIGHTING_CACHE=$lt_dir/none-cache.tsv; sighting_ready_holds "$lt_facts" | awk -F'\t' '{ print $1, $2 }')"
eq "the plan takes the kept claims, the kept sightings and the unread branches when it is short of time" "3" "$(grep -o 'claimed_kept_holds\|sighting_kept_holds\|BRANCH_HOLD_UNREAD=yes' "$root/scripts/drive/plan-reasons-lib.sh" | wc -l | tr -d ' ')"
rm -rf "$lt_dir"
# Publishing reads the drive issue afresh (#7381): another look may have posted a round while this one planned, and
# editing an older comment left the approval reading the other look's round and refusing every goal of this one.
pf_dir=$(mktemp -d); mkdir -p "$pf_dir/cache/b-issue-99" "$pf_dir/cache/b-lists"
printf 'status: proposed\n' > "$pf_dir/round.txt"; printf 'beds src/beds/\n' > "$pf_dir/areas.txt"
( SIPNSHIP_LOOK_CACHE="$pf_dir/cache" sh "$root/scripts/drive/publish-round.sh" --dry-run --issue 99 --areas "$pf_dir/areas.txt" "$pf_dir/round.txt" >/dev/null 2>&1 )
eq "publishing a round drops what the look kept of the drive issue, and only that" "b-lists" "$(ls "$pf_dir/cache" 2>/dev/null | grep '^b-' | tr '\n' ' ' | sed 's/ $//')"
rm -rf "$pf_dir"
