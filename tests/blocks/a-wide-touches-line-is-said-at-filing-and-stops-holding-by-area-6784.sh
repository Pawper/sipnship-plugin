section 'a wide Touches line is said at filing and stops holding by area (6784)'
. "$root/scripts/drive/areas-lib.sh"
. "$root/scripts/drive/area-plan-lib.sh"
. "$root/scripts/drive/bundle-lib.sh"
. "$root/scripts/drive/guess-lib.sh"
. "$root/scripts/drive/fit-lib.sh"
. "$root/scripts/drive/clash-lib.sh"
. "$root/scripts/drive/running-files-lib.sh"
. "$root/scripts/drive/hold-reasons-lib.sh"
. "$root/scripts/drive/open-change-lib.sh"
wt=$(printf '\t')
wt_dir=$(mktemp -d); mkdir -p "$wt_dir/bin" "$wt_dir/work"
cat > "$wt_dir/bin/gh" <<'FAKE'
#!/bin/sh
case "$*" in
  *"-X POST"*) printf '8\thttps://example.test/8\n' ;;
  *) exit 1 ;;
esac
FAKE
chmod +x "$wt_dir/bin/gh"
# Filing says a whole package or top folder, and files it anyway.
wt_file() { printf '%s\n\nbody\n' "$1" > "$wt_dir/work/body.md"; (cd "$wt_dir/work" && PATH="$wt_dir/bin:$PATH" ISSUE_OPEN_OWN=1 sh "$root/templates/scripts/issue-open.sh" "Water the beds" body.md state:ready 2>"$wt_dir/err"); }
eq "a wide line is filed all the same" "Filed issue #8: https://example.test/8" "$(wt_file 'Touches: specs/020-design-flow, packages/web/src/tabs, packages/service plugin/')"
eq "and the folders it names whole are said, with what to name instead" "The Touches line names a whole package or top folder (packages/service, plugin/), so rounds hold other work near it until this lands. Name the real files or a narrower folder if you can; it is filed as written." "$(cat "$wt_dir/err")"
wt_file 'Touches: packages/service/src/api.ts src/water/ docs/plan.md then the packages/core part' > /dev/null
eq "real files and narrower folders say nothing" "" "$(cat "$wt_dir/err")"
# The two holds of one morning, both behind a unit whose line named three whole folders.
wt_list='queue packages/core/src/queue- packages/core/src/runner-line specs/009-queue-requests/ packages/service/src/queue-
tabs packages/web/src/tabs/ packages/service/src/tabs/
mote packages/service/src/mote-
work packages/service/src/work-
asks packages/service/src/ask
cost packages/service/src/cost-
delivery packages/service/src/deploy-
jobs .github/'
wt_started='x	maya	<!-- sipnship-proposal {"status":"started","units":[{"issues":[47],"areas":["queue","tabs","mote","work","asks","cost","delivery"]},{"issues":[5],"areas":["jobs"]}],"held":[]} -->'
open_changes() { printf '83\taaa\t47\tissue-47-map\tno\tMap\t-\n'; }
change_file_line() { printf '%s\t.github/jobs.txt\n' "$1"; }
wt_narrow=$(wide_running "$wt_list" "$wt_started")
eq "a wide unit with an open pull request owns the areas of its files" "47${wt}jobs" "$wt_narrow"
eq "a unit of a few areas is left as published, with nothing read" "" "$(open_changes() { echo read >&2; }; wide_running "$wt_list" 'x	maya	<!-- sipnship-proposal {"status":"started","units":[{"issues":[5],"areas":["jobs"]}],"held":[]} -->' 2>&1)"
eq "a list that cannot be read keeps what was published" "" "$(change_file_line() { printf '%s\t\n' "$1"; }; wide_running "$wt_list" "$wt_started")"
eq "running units are read with it" "47${wt}jobs
5${wt}jobs" "$(RUNNING_NARROWED=$wt_narrow running_units "$wt_started" "$(printf '47\n5\n')")"
eq "and so are the changes of the round" "83${wt}47${wt}jobs" "$(RUNNING_NARROWED=$wt_narrow round_changes "$wt_started" 83 "83${wt}no${wt}47")"
# Case one: where check parts run, held behind the map by area.
wt_units="unit${wt}72${wt}Parts${wt}${wt}packages/core/src/runner-line-kind.ts"
wt_titles="47${wt}Map
72${wt}Parts"
wt_area_held() { area_units "$wt_list" "$wt_units" "$(RUNNING_NARROWED=$1 running_units "$wt_started" 47)" "$wt_titles" | cut -f1,2; }
eq "before its pull request is open it is held" "hold${wt}72" "$(wt_area_held '')"
eq "with the pull request open it is not" "unit${wt}72" "$(wt_area_held "$wt_narrow")"
# Case two: one test file on no area, held as an area not known.
wt_one="unit${wt}82${wt}Days${wt}${wt}packages/service/test/days.test.ts"
wt_unplaced() { PLAN_LISTED=82 UNPLACED_OPEN=$1 unplaced_holds "$wt_one" "82${wt}Days${wt}packages/service/test/days.test.ts" "47${wt}queue" "$wt_titles" "" "$wt_list" | cut -f1,2; }
eq "before the pull request is open it waits" "hold${wt}82" "$(wt_unplaced '')"
eq "once it is open the file is compared, so it starts" "unit${wt}82" "$(wt_unplaced 47)"
eq "a file named without its folder still waits" "hold${wt}82" "$(PLAN_LISTED=82 UNPLACED_OPEN=47 unplaced_holds "unit${wt}82${wt}Days${wt}${wt}days.test.ts" "82${wt}Days${wt}days.test.ts" "47${wt}queue" "$wt_titles" "" "$wt_list" | cut -f1,2)"
# The round says which issue holds the most others.
wt_round="hold 72${wt}Parts${wt}After: Map [area: queue] (after: 47)
hold 82${wt}Days${wt}Its area is not known: no area holds it, and \"Map\" is running (after: 47)
hold 90${wt}Beds${wt}After: a change that has not landed yet [pull request #83, area jobs] (after: 5)
hold 91${wt}Taps${wt}After: Map [shares: a.ts] (after: 47)"
eq "the widest hold is named once, with its count" '"Map" (#47) holds the most others by area: 2' "$(widest_hold "$wt_round" "$wt_titles" "$(printf '47\n5\n')")"
eq "and that its pull request's files have taken over" '"Map" (#47) holds the most others by area: 2; it is compared by the files of its open pull request now' "$(widest_hold "$wt_round" "$wt_titles" 47 "47${wt}jobs")"
eq "said even when nothing waits any more" '"Map" (#47) is compared by the files of its open pull request now' "$(widest_hold "dispatch 72" "$wt_titles" 47 "47${wt}jobs")"
eq "nothing to say says nothing" "" "$(widest_hold "dispatch 72" "$wt_titles" 47)"
printf 'queue packages/core/src/queue-\n' > "$wt_dir/work/areas.txt"
printf 'status: proposed\nunit: 72 | areas: queue\n' > "$wt_dir/work/round.txt"; printf 'widest: "Map" (#47) holds the most others by area: 2\n' >> "$wt_dir/work/round.txt"
eq "the round's note carries it" '- Holding the most: "Map" (#47) holds the most others by area: 2' "$(cd "$wt_dir/work" && PATH="$wt_dir/bin:$PATH" sh "$root/scripts/drive/publish-round.sh" --dry-run --areas areas.txt round.txt 2>/dev/null | grep '^- Holding')"
rm -rf "$wt_dir"
