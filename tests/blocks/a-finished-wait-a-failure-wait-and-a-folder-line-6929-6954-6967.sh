section 'a later wait still holds, a failure wait survives the drive own writes, and a folder or a held design holds nobody (drive)'
. "$root/tests/plan-ready-case.sh"
. "$root/scripts/drive/hold-reasons-lib.sh"
. "$root/scripts/drive/fit-lib.sh"
. "$root/scripts/drive/clash-lib.sh"
. "$root/scripts/drive/running-files-lib.sh"
. "$root/scripts/drive/folder-lib.sh"
fw=$(printf '\t')
# A first wait that has ended hides no later one.
fw_two() { printf 'issue\t61\tShow each screen\tstate:ready\t2026-12-04T09:00:00Z\tIt waits on #62 until the design is read. It waits on #63 until that is read into main.\t\t\n'; }
fw_open=$(printf 'issue\t63\tRead the screens\tstate:ready\t2026-12-04T09:00:00Z\tx\t\t\n')
eq "an open issue named second holds the first" "hold${fw}61${fw}Show each screen${fw}Waits for \"Read the screens\" to land (after: 63)" "$(hold_reasons "$(fw_two)
$fw_open")"
eq "once it closes the issue is planned as usual" "" "$(hold_reasons "$(fw_two)")"

# A wait for a new failure: the updated time moves with the drive own writes and lifts nothing.
fw_dir=$(mktemp -d)
fw_fact() { printf 'issue\t51\tWatering page fails once a week\tstate:ready\t%s\t%s\t\t\n' "$1" "$2"; }
fw_note='Nothing was built here: waits for a new failure\n<built-at 2026-12-04T09:00:00Z>'
fw_plan() { (cd "$fw_dir" && plan_case "$(fw_fact "$1" "$2")" '' "$fw_note" | cut -f1); }
eq "an unchanged issue updated hours later is held, not proposed" "hold" "$(fw_plan 2026-12-04T20:00:00Z 'A check failed once.')"
eq "and on the next look too" "hold" "$(fw_plan 2026-12-05T20:00:00Z 'A check failed once.')"
fw_unread() (cd "$fw_dir" && gh() { return 1; }; reasons=""; plan_first=""; plan_owner_asks=" "; sent_back=""; asked=""; held_only=""; idle=""; mocks_text=""; areas_text=""; past=""; pr_list=""; plan_soft=""; left_reads=0
  plan_ready "$(fw_fact 2026-12-05T20:00:00Z 'A check failed once.')"; printf '%s%s\n' "$guesses" "$reasons" | sed '/^$/d' | cut -f1)
eq "a look that cannot read the comments keeps it held" "hold" "$(fw_unread)"
eq "an edit of the issue text proposes it again" "51" "$(fw_plan 2026-12-06T20:00:00Z 'A check failed once. Its trace is attached now.')"
eq "and it stays proposed" "51" "$(fw_plan 2026-12-06T21:00:00Z 'A check failed once. Its trace is attached now.')"

# A folder named whole on a first line holds nobody behind it.
fw_areas='drive plugin/scripts/drive/
web packages/web/src/'
fw_units="unit${fw}1${fw}Repos${fw}${fw}plugin/,packages/web/src/
unit${fw}2${fw}Beds${fw}${fw}plugin/scripts/drive/plan.sh"
fw_round="dispatch 1${fw}Repos
dispatch 2${fw}Beds
stop: end"
eq "a dispatch whose line names folders holds no other dispatch" "$fw_round" "$(PLAN_LISTED='1 2' dispatch_area_holds "$fw_round" "$fw_units" "$fw_areas")"
eq "one that shares a named file still does" "hold 2" "$(PLAN_LISTED='1 2' dispatch_area_holds "$fw_round" "unit${fw}1${fw}Repos${fw}${fw}plugin/,plugin/scripts/drive/plan.sh
unit${fw}2${fw}Beds${fw}${fw}plugin/scripts/drive/plan.sh" "$fw_areas" | sed -n 2p | cut -f1)"
change_file_line() { printf '%s\tpackages/web/src/repos.ts\n' "$1"; }
fw_running="Repos${fw}plugin/,specs/030-watering/${fw}1"
eq "an issue at work holds by its open change own files" "Repos${fw}specs/030-watering/,packages/web/src/repos.ts${fw}1" "$(holding_rows "$fw_running" '1' "40${fw}no${fw}1")"
eq "a held change adds none" "Repos${fw}specs/030-watering/${fw}1" "$(holding_rows "$fw_running" '1' "40${fw}yes${fw}1")"
eq "so a ready issue under the folder is still proposed" "unit${fw}2" "$(PLAN_LISTED='1 2' plan_units "2${fw}Beds${fw}plugin/scripts/drive/plan.sh" "$(holding_rows "$fw_running" '1' '' | cut -f1,2)${fw}1" | cut -f1,2)"

# A design held for a read is not running work, though it only says "Part of".
fw_part="40${fw}yes${fw}7"
eq "an issue whose only change is a held design is not at work" "7" "$(held_only_building '' "$fw_part" '')"
eq "while its unit has no change open yet an agent is building" "" "$(held_only_building '' "$fw_part" "${fw}7")"
eq "an open change that edits code counts" "" "$(held_only_building "41${fw}no${fw}7" "$fw_part" '')"

# A wide unit of the round with no change yet owns the areas of the files it names.
fw_list='queue packages/core/src/queue-
tabs packages/web/src/tabs/
mote packages/service/src/mote-
work packages/service/src/work-
asks packages/service/src/ask
cost packages/service/src/cost-
jobs .github/'
fw_started='x	maya	<!-- sipnship-proposal {"status":"started","units":[{"issues":[47],"areas":["queue","tabs","mote","work","asks","cost","jobs"]}],"held":[]} -->'
fw_narrow=$(open_changes() { :; }; unit_files() { echo 'packages/,.github/x.yml'; }; wide_running "$fw_list" "$fw_started")
eq "it is narrowed to them" "47${fw}jobs${fw}folder" "$fw_narrow"
eq "and nothing is said of a pull request it does not have" "" "$(widest_hold 'dispatch 72' "47${fw}Map" 47 "$fw_narrow")"

# The round says which issue would hold, or holds, the others.
fw_titles="1${fw}Repos
2${fw}Beds"
fw_guesses="2${fw}Beds${fw}plugin/scripts/drive/plan.sh
3${fw}Taps${fw}plugin/scripts/drive/rank-lib.sh"
eq "the note names a folder line and what it would hold back" '"Repos" (#1) names a whole folder, so it would hold back 2 others; name the files' "$(folder_note "$fw_guesses" "Repos${fw}plugin/${fw}1" '1 2 3' "$fw_titles")"
eq "a line of real files says nothing" "" "$(folder_note "$fw_guesses" "Repos${fw}docs/a.md${fw}1" '1 2 3' "$fw_titles")"
fw_held="hold 2${fw}Beds${fw}Waits for \"Repos\" to land (after: 1)
hold 3${fw}Taps${fw}After: Repos [shares: a] (after: 1)
hold 4${fw}Pots${fw}After: Repos [area: drive] (after: 1)"
eq "three waiting are not said" "" "$(many_held "$fw_held" "$fw_titles")"
eq "more than a few are" '"Repos" (#1) is holding back 4 issues' "$(many_held "$fw_held
hold 5${fw}Pans${fw}After: Repos (after: 1)" "$fw_titles")"
rm -rf "$fw_dir"
