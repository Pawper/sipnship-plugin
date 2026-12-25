section 'a build waits for its design to land and a left note for what it names; the suite posts nothing and prints no false count (#5869, #6019, #5885, #6069)'
. "$root/tests/plan-ready-case.sh"
. "$root/scripts/drive/hold-reasons-lib.sh"
wn_t=$(printf '\t'); wn_u=$(printf '\037')
wn_dir="$SUITE_TMP_ROOT/waits-named"; mkdir -p "$wn_dir"
# Maya's rooftop-garden app: the frost warning is built after its design (issue 12) lands.
wn_row=$(prc_row 7 "Warn of frost on the bed board" "Build the warning. The design is issue 12. This build starts only after its design has landed." "packages/web/src/beds.ts")
wn_design=$(printf 'issue\t12\tDraw the frost warning\tstate:in-progress\tx\tShort.\t\t\n')
wn_case() { (cd "$wn_dir" && plan_case "$1" "${2:-}" "${3:-}"); }
wn_held() { printf '%s\n' "$1" | grep -c "^hold${wn_t}7${wn_t}.*$2"; }
eq "a build that says it starts after its design lands waits while the design is open" "1" "$(wn_held "$(wn_case "$(printf '%s\n%s' "$wn_row" "$wn_design")")" 'Its design (#12) has not landed yet')"
wn_prs="31${wn_u}design/frost${wn_u}abc${wn_u}${wn_u}Queue: hold${wn_u}12${wn_u}"
eq "...and waits on the read while the design is held" "1" "$(wn_held "$(wn_case "$(printf '%s\n%s' "$wn_row" "$wn_design")" "$wn_prs")" 'waiting for your read (#31)')"
eq "...and is planned once the design has landed" "0" "$(wn_held "$(wn_case "$wn_row")" '')"
wn_plain=$(prc_row 7 "Warn of frost on the bed board" "Build the warning." "packages/web/src/beds.ts")
wn_said='Nothing was built here: the design (issue 12) is not landed; PR 31 still open'
wn_prs="31${wn_u}frost-words${wn_u}abc${wn_u}${wn_u}${wn_u}${wn_u}"
eq "a nothing-built note that says the design has not landed holds it" "1" "$(wn_held "$(wn_case "$wn_plain" "$wn_prs" "$wn_said")" 'has not landed yet')"
eq "...until what it names is gone" "0" "$(wn_held "$(wn_case "$wn_plain" "" "$wn_said")" 'has not landed yet')"
wn_long=$(printf 'issue\t7\tWarn of frost\tstate:ready\tx\t%s The build starts once the design in issue 12 has landed.\t\t\n' "$(printf 'The frost list is long. %.0s' 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15)")
eq "a wait past the body's first words is kept" "1" "$(board_body_facts "$wn_long" | grep -c 'built after the design in #12 has landed')"
wn_own=$(prc_row 7 "Draw the frost warning" "Draw it. Once this design lands, issue 12 can start. After the design lands, #12 is built." "specs/frost.md")
eq "a design that says what follows its own landing is not held by it" "0" "$(wn_held "$(wn_case "$(printf '%s\n%s' "$wn_own" "$wn_design")")" 'has not landed')"

# A newest left note that names an open issue it waits on.
wn_row=$(prc_row 71 "Draw the soil page" "Draw it." "packages/web/src/soil.ts")
wn_dep=$(printf 'issue\t70\tMove the planter list\tstate:in-progress\tx\tShort.\t\t\n')
wn_said='Nothing was built here: the rest waits\nLeft: the soil page, and it waits on #70'
wn_out=$(wn_case "$(printf '%s\n%s' "$wn_row" "$wn_dep")" "" "$wn_said")
eq "a left note that names an open issue holds, in the words a wait in the body gets" "1" "$(printf '%s\n' "$wn_out" | grep -c "^hold${wn_t}71${wn_t}.*Waits for \"Move the planter list\" to land (after: 70)")"
eq "...and is kept for a look that does not read the comments" "1" "$(grep -c "^71${wn_t}.*A70," "$wn_dir/.scratch/drive/read-waits.tsv")"
eq "...and ends by itself when that issue closes" "0" "$(wn_case "$wn_row" "" "$wn_said" | grep -c '^hold')"

# No test run posts a real note: gh has no sign-in either, since a refused service call falls back to it.
eq "the suite points every real gh at a host that cannot exist" "github.invalid" "$GH_HOST"
eq "...where it has no sign-in" "none" "$(if command -v gh >/dev/null 2>&1 && gh auth token >/dev/null 2>&1; then echo signed; else echo none; fi)"
wn_env=$( GH_ENTERPRISE_TOKEN=e SIPNSHIP_DRIVE_TOKEN=d GH_HOST=github.com; export GH_ENTERPRISE_TOKEN SIPNSHIP_DRIVE_TOKEN GH_HOST
  suite_no_service "$wn_dir/ns"; echo "${GH_HOST}:${GH_ENTERPRISE_TOKEN:-}${SIPNSHIP_DRIVE_TOKEN:-}" )
eq "...and forgets the tokens a script would hand it" "github.invalid:" "$wn_env"

# A process count is printed only where the ids count up one a start.
eq "on Windows a block says nothing about processes" "" "$(OSTYPE=msys; block_pid)"
eq "elsewhere it reads the next number" "1" "$(OSTYPE=linux-gnu; block_pid | grep -c '^[0-9][0-9]*$')"
. "$root/templates/scripts/ci/queue/overlaps.sh"
eq "on Windows the queue's reading says its seconds alone" "1" "$(OSTYPE=msys; reading_cost "$(reading_mark)" "$(date +%s)" | grep -c '^[0-9][0-9]* seconds$')"
eq "elsewhere it says the processes too" "1" "$(OSTYPE=linux-gnu; wn_m=$(reading_mark); ( : ); reading_cost "$wn_m" "$(date +%s)" | grep -c '^[0-9][0-9]* processes in [0-9]* seconds$')"
