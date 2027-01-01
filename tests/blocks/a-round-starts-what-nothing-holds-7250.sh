section 'a round starts what nothing holds, and an unread look leaves the round standing (#7250)'
# The sample project is Maya's rooftop-garden app: #12 "Water the beds", #14 "Shade the seedlings" and #16 "Map the
# beds" are proposed as one round.
rs_d="$root/scripts/drive"; rs_dir=$(mktemp -d); mkdir -p "$rs_dir/.scratch/drive"
rs_left() { ( . "$root/hooks/scripts/lib.sh"; . "$rs_d/drive-lib.sh"; . "$rs_d/wake-lib.sh"; . "$rs_d/open-change-lib.sh"; cd "$rs_dir" || exit 1
  open_changes() { :; }; release_issues() { :; }; notes_read() { :; }; nothing_left_to_build() { echo no; }
  plan_holds_keep "$(printf 'hold 14\tShade the seedlings\tAfter: the watering change')"
  approval_left_out "$(printf 'dispatch 12\tWater the beds\ndispatch 14\tShade the seedlings\ndispatch 16\tMap the beds')" ) 2>&1; }
rs_out=$(rs_left)
eq "a round of three with one member held starts the other two" "dispatch 12 dispatch 16" "$(printf '%s\n' "$rs_out" | grep '^dispatch' | cut -f1 | tr '\n' ' ' | sed 's/ $//')"
eq "and names the held one" "1" "$(printf '%s\n' "$rs_out" | grep -c '^held: issue #14 is not started: the newest look holds it')"
eq "the look says each held member in its own lines" "1" "$(grep -c "grep -E '\^(settle|held): '" "$rs_d/wake-check.sh")"

rs_now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
rs_rows="x	maya	<!-- sipnship-proposal {\"status\":\"proposed\",\"units\":[{\"issues\":[12],\"areas\":[\"beds\"]},{\"issues\":[16],\"areas\":[\"map\"]}],\"looked\":\"$rs_now\"} -->"
printf '%s\n' 'hold: 12 | why: Not started: this look could not read what is already being worked on; the next look tries again' > "$rs_dir/.scratch/drive/round.txt"
rs_publish() { ( . "$root/hooks/scripts/lib.sh"; . "$rs_d/publish-round-lib.sh"; cd "$rs_dir" || exit 1
  newer_look_posted() { return 1; }; standing_round_keep() { printf 'unit: 12 | areas: beds\n' > "$2"; }
  : > body; skip_for_newer_look "$1" proposed body 7 "$rs_d" "$rs_dir/.scratch/drive/round.txt"; echo "rc=$?" ) 2>&1; }
rs_said=$(rs_publish "$rs_rows")
eq "a look that read nothing does not replace a round that starts something" "1 1" \
  "$(printf '%s\n' "$rs_said" | grep -c 'stands as it is') $(printf '%s\n' "$rs_said" | grep -c '^rc=0')"
eq "and holds none of that round's members for its own unread look" "0" "$(grep -c 'could not read' "$rs_dir/.scratch/drive/plan-holds.txt" 2>/dev/null)"
printf '%s\n' 'hold: 12 | why: Not started: this look could not read what is already being worked on; the next look tries again' > "$rs_dir/.scratch/drive/round.txt"
eq "with no such round standing, the unread look is published" "rc=1" "$(rs_publish "$(printf '%s' "$rs_rows" | sed 's/"units":\[.*\],"looked"/"units":[],"looked"/')")"

rs_words() { ( . "$rs_d/plan-order-lib.sh"; plan_elapsed() { echo 170; }; plan_late_now() { echo "$1"; }; eval "plan_late_now() { echo $1; }"; plan_unread_stall ); }
eq "a read cut because the plan ran out of time is not said as a failed read" "1 0" \
  "$(rs_words yes | grep -c 'ran short of time before it read') $(rs_words yes | grep -c 'could not read')"
eq "a read that failed with time to spare still says so" "1" "$(rs_words no | grep -c 'could not read')"
rm -rf "$rs_dir"
