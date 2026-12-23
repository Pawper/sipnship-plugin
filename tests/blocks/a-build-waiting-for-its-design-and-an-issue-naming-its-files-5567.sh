section 'a build that waits for its design is never started, and an issue naming its files is planned by them (#5567, #5658, #5569)'
. "$root/tests/plan-ready-case.sh"
pw_t=$(printf '\t')
# Maya's rooftop-garden app: the frost warning is built only after its design, held for her read, lands.
pw_facts=$(prc_row 7 "Warn of frost on the bed board" "Build the warning." "packages/web/src/beds.ts"
  prc_row 8 "Fix the watering count" "The count is one short." "packages/web/src/water.ts")
pw_prs=$(printf '31\037design/frost\037sha31\037\037Queue: hold the design is read first\03712\037')
pw_note='<!-- sipnship-status -->\n<!-- sipnship-entry Dec 3, 6:29 AM -->\nWaits on the read of #12: the design is held for the builder'"'"'s read (pull request #31). Start this build only after that design lands.'
hr_rows_was=${hr_rows:-}
pw_out=$(held_rows_of() { hr_rows=$(printf '31\037design/frost\03712\n'); }; plan_case "$pw_facts" "$pw_prs" "$pw_note")
eq "a build whose own note says it waits for a design's read is held" "1" "$(printf '%s\n' "$pw_out" | grep -c "^hold${pw_t}7${pw_t}.*Its design is waiting for your read")"
pw_old='<!-- sipnship-status -->\n<!-- sipnship-entry Dec 3, 6:29 AM -->\nOne piece is left.\n\n<!-- sipnship-earlier -->\nWaits on the read of #12.'
pw_out=$(held_rows_of() { hr_rows=$(printf '31\037design/frost\03712\n'); }; plan_case "$pw_facts" "$pw_prs" "$pw_old")
eq "an earlier, folded note holds nothing" "0" "$(printf '%s\n' "$pw_out" | grep -c '^hold')"
hr_rows=$hr_rows_was

# A bundle too wide to place is taken apart: the issue that lists its files keeps its place, the wide one alone is held.
pw_areas=$(printf 'beds packages/web/src/beds.ts\nwater packages/web/src/water.ts\nsoil packages/web/src/soil.ts\nfrost packages/web/src/frost.ts\nseed packages/web/src/seed.ts\npots packages/web/src/pots.ts\nsun packages/web/src/sun.ts\nrain packages/web/src/rain.ts\n')
pw_wide='packages/web/src/beds.ts,packages/web/src/water.ts,packages/web/src/soil.ts,packages/web/src/frost.ts,packages/web/src/seed.ts,packages/web/src/pots.ts,packages/web/src/sun.ts,packages/web/src/rain.ts'
pw_guesses=$(printf '1\tName the beds\tpackages/web/src/beds.ts\n2\tRework the garden\t%s\n' "$pw_wide")
pw_units=$(printf 'unit\t1 2\tName the beds | Rework the garden\tboth change beds\tpackages/web/src/beds.ts,%s\n' "$pw_wide")
pw_out=$(PLAN_LISTED=" 1" area_units "$pw_areas" "$pw_units" "" "" "$pw_guesses")
eq "the issue that lists its files is its own unit, with its own files" "1" "$(printf '%s\n' "$pw_out" | grep -c "^unit${pw_t}1${pw_t}Name the beds${pw_t}${pw_t}packages/web/src/beds.ts\$")"
eq "...and is never said to name none" "0" "$(printf '%s\n' "$pw_out" | grep -c "^hold${pw_t}1${pw_t}")"
eq "the wide one alone is held" "1" "$(printf '%s\n' "$pw_out" | grep -c "^hold${pw_t}2${pw_t}.*Its files are not known")"
. "$root/scripts/drive/name-files-lib.sh"
pw_round=$(printf '%s\n' "$pw_out" | awk -F'\t' '$1 == "hold" { print "hold " $2 "\t" $3 "\t" $4 }')
eq "an agent to name files is proposed only for the issue that names none" "name-files 2" "$(name_files_goals "$pw_round" 4 0 "" "" | grep '^name-files' | cut -f1)"
pw_facts=$(prc_row 9 "Tidy the shed" "See the spec." "see the spec."
  prc_row 10 "Label the pots" "Short." "packages/web/src/pots.ts")
eq "only a first line that names a file counts as listing files" "10" "$(gh() { :; }; reasons=""; plan_first=""; plan_owner_asks=" "; sent_back=""; asked=""; held_only=""; idle=""; mocks_text=""; areas_text=""; past=""; pr_list=""; plan_soft=""; left_reads=0; plan_ready "$pw_facts"; printf '%s' "$plan_listed" | tr -d ' ')"

# A dry run of the plan changes no issue: the whole plan against the stand-in gh, with an issue In progress that nobody works.
pw_dir=$(mktemp -d); mkdir -p "$pw_dir/bin" "$pw_dir/proj"; : > "$pw_dir/log"
cp "$root/tests/fixtures/look-count/gh" "$pw_dir/bin/gh"; chmod +x "$pw_dir/bin/gh"
printf 'issue\t5\tWater the north bed\tstate:in-progress\t2026-11-01T09:00:00Z\tShort.\t\t\n' > "$pw_dir/facts"
( cd "$pw_dir/proj" && git init -q -b main 2>/dev/null ) >/dev/null 2>&1
pw_out=$(cd "$pw_dir/proj" && HOME="$pw_dir" SIPNSHIP_HOME="$pw_dir/.sipnship" LOOK_LOG="$pw_dir/log" LOOK_FIXTURES="$root/tests/fixtures/look-count" PATH="$pw_dir/bin:$PATH" timeout 200 sh "$root/scripts/drive/plan.sh" --dry-run --fast --facts "$pw_dir/facts" 2>/dev/null)
eq "a dry run says what it would set right" "1 1" "$(printf '%s\n' "$pw_out" | grep -c '^stale: #5 ') $(printf '%s\n' "$pw_out" | grep -c '^stale: this is a dry run')"
eq "...and writes nothing" "0" "$(awk -F'\t' '$2 != "GET" && $3 != "graphql"' "$pw_dir/log" | wc -l | tr -d ' ')"
