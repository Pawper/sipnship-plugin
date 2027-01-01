section 'a change dropped from a batch is mended, and every spec folder has an area (drive)'
# #5731: the queue dropped a change as the one that broke a batch. Its own narrower checks stayed green, so every round
# listed it as waiting to land and sent nobody, and a press to send an agent went unanswered.
. "$root/scripts/drive/dropped-lib.sh"
dc_t=$(printf '\t')
dc_held=$(printf '80\tsha80\n81\tsha81\n')
eq "a change held at the head it was proven red at is dropped; a new push clears it" "yes no" "$(dropped_at "$dc_held" 80 sha80) $(dropped_at "$dc_held" 80 sha99)"
eq "one freed because what failed passed when run again is not held" "81${dc_t}sha81" "$(dropped_without "$dc_held" "$(printf '80\tsha80\n')")"

dc_dir=$(mktemp -d); mkdir -p "$dc_dir/bin"
cat > "$dc_dir/bin/gh" <<'DCGH'
#!/bin/sh
case "$*" in
  *matching-refs/queue/redhold/*) printf 'refs/queue/redhold/80\tsha80\n' ;;
  *matching-refs/queue/redfree/*) : ;;
  *graphql*) exit 1 ;;
  *commits/*/check-runs*) printf 'completed\tsuccess\tchecks\n' ;;
  *"pulls?state=open"*) printf '80\037beds\037%s\037\037\0375\037\n' "${DC_HEAD:-sha80}" ;;
  *pulls/80*) printf 'clean\t%s\n' "${DC_HEAD:-sha80}" ;;
  *) exit 1 ;;
esac
DCGH
chmod +x "$dc_dir/bin/gh"
dc_plan() { (cd "$dc_dir" && PATH="$dc_dir/bin:$PATH" SIPNSHIP_HOME="$dc_dir/home" sh -c '
  root=$1; here=$root/scripts/drive; . "$root/hooks/scripts/lib.sh"; . "$root/hooks/scripts/board-checks-lib.sh"
  for f in drive-lib round-lib round-words-lib plan-read-lib plan-green-lib look-cache-lib claim-lib held-running-lib dropped-lib pr-read-lib; do . "$here/$f.sh"; done
  service_plan_reads() { :; }; main_finished_checks() { :; }
  tab=$(printf "\t"); us=$(printf "\037")
  snapshot=$(printf "pr\t80\tBeds\tgreen\tmergeable\tapp\n")
  read_open_pull_requests >/dev/null 2>&1; propose_round "$snapshot" 2 4 2' sh "$root"); }
dc_out=$(dc_plan)
eq "the plan lists a green change the queue dropped for repair, and never as waiting to land" "1 0" "$(printf '%s\n' "$dc_out" | grep -c '^fix-pr 80.*dropped it from a batch') $(printf '%s\n' "$dc_out" | grep -c '^merge')"
dc_out=$(DC_HEAD=sha90 dc_plan)
eq "a newer push clears it: the change waits to land again" "0 1" "$(printf '%s\n' "$dc_out" | grep -c '^fix-pr') $(printf '%s\n' "$dc_out" | grep -c '^merge 80')"
eq "the look for agents owed reads the same hold" "1" "$(grep -c 'dropped_at "$drop_heads"' "$root/scripts/drive/fix-owed.sh")"

# A press to send an agent names its one change, so it is answered even when the plan did not finish. Other requests wait
# for a plan, which turns them into units.
printf '#!/bin/sh\necho "stop: plan did not finish"\n' > "$dc_dir/plan.sh"
printf '#!/bin/sh\nprintf "send-agent 80 by maya\\nstart-next 12 by maya\\n"\n' > "$dc_dir/asked.sh"
printf '#!/bin/sh\nexit 0\n' > "$dc_dir/none.sh"
printf '#!/bin/sh\nexit 1\n' > "$dc_dir/bin/gh"
eq "a press to send an agent starts a tick on the next look, though the plan did not finish" "start: 1 request" "$(cd "$dc_dir" && WAKE_FIX_OWED="$dc_dir/none.sh" WAKE_FIX_MAIN_OWED="$dc_dir/none.sh" WAKE_UPDATE=/dev/null WAKE_PREPARE=/dev/null WAKE_PLAN="$dc_dir/plan.sh" WAKE_APPROVAL="$dc_dir/none.sh" WAKE_REQUESTS="$dc_dir/asked.sh" PATH="$dc_dir/bin:$PATH" sh "$root/scripts/drive/wake-check.sh" 2>/dev/null | grep '^start:')"

# #5743: a design's build names its spec folder and no other file; no line of the areas file held that folder, so it was
# proposed every round and never started.
. "$root/scripts/drive/areas-lib.sh"
mkdir -p "$dc_dir/specs/001-watering" "$dc_dir/specs/002-bed-map" "$dc_dir/specs/003-seeds" "$dc_dir/.claude"
printf '# name  paths\nwatering  specs/001-watering/ src/water/\n002-bed-map  src/map/\nseeds  specs/003-seeds/spec.md\n' > "$dc_dir/.claude/areas.txt"
dc_list=$(cd "$dc_dir" && areas_read .claude/areas.txt)
eq "a spec folder no line holds has an area of its own; a held one, or one partly held, gets none" "spec-002-bed-map specs/002-bed-map/" "$(printf '%s\n' "$dc_list" | sed -n '5,$p')"
eq "so a build that names only its spec folder is on an area, and publishes" "unit: 7 | areas: spec-002-bed-map" "$(round_areas "$dc_list" 'unit: 7 | areas: specs/002-bed-map/')"
eq "a project that keeps no list is not given one" "" "$(cd "$dc_dir" && areas_read .claude/none.txt)"
eq "the plan and the publish read the list the same way" "1 1" "$(grep -c 'areas_read .claude/areas.txt' "$root/scripts/drive/plan.sh") $(grep -c 'areas_read "$areas_file"' "$root/scripts/drive/publish-round.sh")"

# #6895: a file named whole that no line holds is an area of its own for the look, so nobody edits the list to place it.
. "$root/scripts/drive/unlisted-lib.sh"; . "$root/scripts/drive/area-plan-lib.sh"; . "$root/scripts/drive/propose-lib.sh"
mkdir -p "$dc_dir/notes" && : > "$dc_dir/notes/beds.txt" && : > "$dc_dir/README.md"
dc_own=$(cd "$dc_dir" && areas_own "$dc_list" "notes/beds.txt,src/water/timer.ts ./notes/beds.txt notes/gone.txt README.md")
eq "only a whole path that exists and no line holds gets a line, once" "notes/beds.txt notes/beds.txt" "$(printf '%s\n' "$dc_own" | sed -n '6,$p')"
eq "a project that keeps no list is given none" "" "$(cd "$dc_dir" && areas_own "" "notes/beds.txt")"
dc_units=$(printf 'unit\t41\tWater the beds\t\tsrc/water/timer.ts,notes/beds.txt\n')
dc_file=$(PLAN_LISTED=41 round_file "$(printf 'dispatch 41\tWater the beds\nstop: x\n')" "$dc_units" "$dc_own" 41 "")
eq "a unit with one held file and one unheld one says nothing about the list" "unit: 41 | areas: watering, notes/beds.txt | listed: yes" "$(printf '%s\n' "$dc_file" | grep '^unit:')"
dc_two=$(printf 'unit: 7 | areas: notes/beds.txt\nunit: 8 | areas: notes/beds.txt\n')
eq "two units naming the same unheld file are refused side by side" "1" "$(area_problem "$(round_areas "$dc_own" "$dc_two")" "" | grep -c 'are two units in one area, notes/beds.txt')"
eq "one waits behind the running unit that owns the file" "hold${dc_t}8${dc_t}Label the beds${dc_t}After: Water the beds [area: notes/beds.txt] (after: 41)" "$(area_units "$dc_own" "$(printf 'unit\t8\tLabel the beds\t\tnotes/beds.txt\n')" "$(printf '41\tnotes/beds.txt\n')" "$(printf '41\tWater the beds\n')")"
dc_round='<!-- sipnship-proposal {"status":"started","units":[{"issues":[41],"areas":["notes/beds.txt"]}],"held":[]} -->'
eq "a round on such a file alone is not read past as a sample" "$dc_round" "$(without_sample_rounds "$dc_list" "$dc_round")"
eq "the areas a round names are read from a published round and from a round file" '"notes/beds.txt"| watering, notes/beds.txt|' "$(areas_named "$(printf '%s\nunit: 7 | areas: watering, notes/beds.txt\n' "$dc_round")" | tr '\n' '|')"
printf '%s\n' "$dc_file" > "$dc_dir/round.txt"
eq "publishing accepts the round" "0" "$(cd "$dc_dir" && PATH="$dc_dir/bin:$PATH" sh "$root/scripts/drive/publish-round.sh" --dry-run round.txt >/dev/null 2>&1; echo $?)"
eq "the look reads the list with the files it names" "1" "$(grep -c 'areas_own "$areas_text"' "$root/scripts/drive/plan.sh")"

# #7190: a path that does not exist is said to be missing, never only "not an area".
eq "a path that does not exist is said so, not only called no area" "1" "$(round_areas "$dc_list" 'unit: 7 | areas: garden/zz-none/beds.txt' | grep -c 'does not exist in this project')"
eq "a name that is no area and no path keeps the older wording" "1" "$(round_areas "$dc_list" 'unit: 7 | areas: zzbeds' | grep -c 'is not an area')"
