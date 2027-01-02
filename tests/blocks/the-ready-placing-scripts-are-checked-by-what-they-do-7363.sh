section 'the ready-placing scripts are checked by what they do, not by their text (#7363)'
# Step 5 of specs/046: these checks hold whatever language places the ready issues, since they run it and read the result.
. "$root/tests/plan-ready-case.sh"
. "$root/scripts/drive/plan-reasons-lib.sh"
rp_t=$(printf '\t')
rp_dir=$(mktemp -d); : > "$rp_dir/paused-lib.sh"; : > "$rp_dir/plan-holds-lib.sh"
# rp_reasons SHORT: the numbers the gathered reasons name, every source of a hold standing in with one number of its
# own. SHORT is yes for a look short of time.
rp_reasons() (
  RP_SHORT=$1; here=$rp_dir; us=$(printf '\037'); facts="issue${rp_t}1"; snapshot=""; pr_list=""; pull_links=""; pull_parts=""; held_only=""; drive_comments=""; asked=""
  rp_hold() { printf 'hold\t%s\tMaya\t%s\n' "$1" "$2"; }
  hold_reasons() { rp_hold 11 after; }
  sent_back_issues() { echo 7; }
  carried_holds() { rp_hold 12 "carried, sent back $3"; }
  started_ready_holds() { rp_hold 13 started; }
  paused_ready_holds() { rp_hold 14 paused; }
  taken_ready_holds() { rp_hold 15 taken; }
  plan_hold_read_or() { if [ "$RP_SHORT" = yes ]; then "$1" "$3"; else "$2" "$3"; fi; }
  plan_hold_read() { "$1" "$2"; }
  claimed_ready_holds() { rp_hold 16 claimed; }
  claimed_kept_holds() { rp_hold 26 "claim kept"; }
  release_issue_holds() { rp_hold 17 release; }
  not_before_ready_holds() { rp_hold 18 day; }
  not_before_kept_holds() { rp_hold 28 "day kept"; }
  leftover_ready_holds() { rp_hold 19 leftover; }
  sighting_ready_holds() { rp_hold 20 "seen $PLAN_SIGHTING_CACHE"; }
  sighting_kept_holds() { rp_hold 30 "sighting kept"; }
  done_ready_holds() { rp_hold 21 done; }
  loosening_ready_holds() { rp_hold 22 loosening; }
  gitb() { :; }
  plan_is_late_by_soft() { echo "$RP_SHORT"; }
  branched_facts() { printf '%s\n' "$1"; }
  branch_ready_holds() { rp_hold 23 "branch ${BRANCH_HOLD_UNREAD:-read}"; }
  plan_running() { :; }
  published_holds() { rp_hold 24 published; rp_hold 11 "published again"; }
  plan_ready_hold_reasons
  printf '%s\n' "$reasons"
  echo "published $published_count, sent back $sent_back"
)
rp_full=$(rp_reasons no)
eq "every source of a hold reaches the round, once for each issue" "11 12 13 14 15 16 17 18 19 20 21 22 23 24" "$(printf '%s\n' "$rp_full" | awk -F'\t' '$1 == "hold" { print $2 }' | sort -n | tr '\n' ' ' | sed 's/ $//')"
eq "an issue the last round held and another reason names is not held twice" "published 1, sent back 7" "$(printf '%s\n' "$rp_full" | tail -n 1)"
eq "a sent-back issue is handed to the carried holds" "1" "$(printf '%s\n' "$rp_full" | grep -c 'carried, sent back 7')"
eq "the marks of what waits to be seen are kept between looks" "1" "$(printf '%s\n' "$rp_full" | grep -c 'seen .scratch/drive/sighting-marks.tsv')"
rp_short=$(rp_reasons yes)
eq "a look short of time holds from the kept claims, days, sightings and unread branches" "26 28 30 1" "$(printf '%s\n' "$rp_short" | awk -F'\t' '$2 == 26 || $2 == 28 || $2 == 30 { print $2 }' | tr '\n' ' ')$(printf '%s\n' "$rp_short" | grep -c 'branch yes')"

# The one program that places the ready issues.
rp_row=$(prc_row 51 'Water log' 'Keep it.' 'src/water/log.ts')
eq "an issue's own file line places it" "51${rp_t}Water log${rp_t}src/water/log.ts" "$(plan_case "$rp_row")"
eq "a title and the start of a body place an issue by area" "src/beds/" "$(PRC_AREAS='beds src/beds/' plan_case "$(prc_row 52 'Beds: show the dry ones' 'Beds that are dry.')" | cut -f3)"
eq "a failing-check issue takes no slot, and neither does the drive's own" "" "$(plan_case "$(printf 'issue\t53\tMain is red\tci-red,state:ready\t\tsrc/a.ts\t\t\nissue\t54\tDrive\tdrive,state:ready\t\tsrc/b.ts\t\t\n')")"
rp_running=$(reasons=""; plan_first=""; plan_owner_asks=" "; sent_back=""; asked=""; held_only=""; idle=""; mocks_text=""; areas_text=""; past=""; pr_list=""; plan_soft=""; left_reads=0; gh() { :; }; plan_ready "$(printf 'issue\t55\tPump\tstate:in-progress\t\t\t\tsrc/pump.ts\n')"; printf '%s' "$running")
eq "an issue at work is handed on with its number and files" "Pump${rp_t}src/pump.ts${rp_t}55" "$rp_running"
eq "a note saying what is left is what the issue is planned from" "1" "$(plan_case "$rp_row" '' 'Left: the weekly total' | grep -cF 'Water log (left: the weekly total)')"
rp_answered=$(reasons=""; plan_first=""; plan_owner_asks=" "; sent_back=""; asked=""; held_only=""; idle=""; mocks_text=""; areas_text=""; past=""; pr_list=""; plan_soft=""; left_reads=0; gh() { printf 'Builder answer: #51 choice 1\n'; }; plan_ready "$rp_row"; printf '%s|%s' "$(echo $answer_led)" "$(printf '%s' "$answer_led_notes" | grep -c '^answered: 51 ')")
eq "an answered issue leads the next round with no second press" "51|1" "$rp_answered"
rp_read=$(reasons=""; plan_first=""; plan_owner_asks=" "; sent_back=""; asked=""; held_only=""; idle=""; mocks_text=""; areas_text=""; past=""; pr_list=""; plan_soft=""; left_reads=0; gh() { :; }; reads_held() { :; }; plan_ready "$(prc_row 56 'Terms' 'Change them.' 'specs/021-beds/')"; echo $read_issues)
eq "a change the builder will read is told apart from one that needs no read" "56 " "$rp_read $(reasons=""; plan_first=""; plan_owner_asks=" "; sent_back=""; asked=""; held_only=""; idle=""; mocks_text=""; areas_text=""; past=""; pr_list=""; plan_soft=""; left_reads=0; gh() { :; }; plan_ready "$rp_row"; echo $read_issues)"

# The newest comments are read first, so a read stopped by its time keeps the newest marks.
rp_asked=$(mktemp)
(gh() { printf '%s\n' "$*" >> "$rp_asked"; }; sg_jq=empty; sighting_comment_marks 2026-12-01T00:00:00Z >/dev/null 2>&1) || :
eq "the read asks for the newest comments first" "1" "$(grep -c 'sort=updated&direction=desc' "$rp_asked")"
