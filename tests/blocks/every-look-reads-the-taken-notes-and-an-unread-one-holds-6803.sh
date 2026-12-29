section 'every look reads the "Taken by" notes, and an unread one is never a free issue (drive, #6803)'
# Maya's rooftop-garden app: a session had taken the watering schedule. A timed look held it; a look a runner woke, on a
# fresh checkout and past its time to read, proposed it again. Both now hold it, a failed read holds it, and the claim
# and the approval refuse it even where a proposal lists it.
tu_dir=$(mktemp -d); mkdir -p "$tu_dir/bin" "$tu_dir/kept"
cat > "$tu_dir/bin/gh" <<'GHEOF'
#!/bin/sh
# A stand-in for gh: $FAKE/note is the taken note's line; FAIL names the reads that fail ("recent", "search", "own").
[ "$1" = auth ] && exit 0
url=; for a in "$@"; do case "$a" in repos/*|search/*) url=$a ;; esac; done
case " $* " in *" -X POST "*|*" --method POST "*|*" -f "*) echo "$url" >> "$FAKE/writes"; echo 990; exit 0 ;; esac
fails() { case " $FAIL " in *" $1 "*) exit 1 ;; esac; }
case "$url" in
  "repos/{owner}/{repo}/issues/comments?since="*) fails recent; sed 's/^901/217/' "$FAKE/note" 2>/dev/null ;;
  "search/issues?"*) fails search ;;
  "repos/{owner}/{repo}/issues/"[0-9]*"/comments"*) fails own; case "$url" in */217/*) cat "$FAKE/note" 2>/dev/null ;; esac ;;
  "repos/{owner}/{repo}/issues/"[0-9]*) echo open ;;
esac
GHEOF
chmod +x "$tu_dir/bin/gh"
tu_now=$(date +%s)
tu_note="Taken by the coordinator's session; no round should start this."
tu_why="Marked as taken: \"$tu_note\" It stays held until a comment that starts \"No longer taken\""
printf '901\t%s\t%s\t\n' "$((tu_now - 600))" "$tu_note" > "$tu_dir/note"
tu_tab=$(printf '\t')
tu_facts=$(printf 'issue\t217\tWatering schedule\tstate:ready\t\t\nissue\t218\tShade map\tstate:ready\t\t\n')

# tu_look SOFT LATE [FAIL]: the plan's own hold step for one look, SOFT and LATE its soft deadline and late mark.
tu_look() ( cd "$tu_dir/kept" || exit 1
  PATH="$tu_dir/bin:$PATH"; export PATH; FAKE=$tu_dir; FAIL=${3:-}; export FAKE FAIL; here="$root/scripts/drive"
  for l in $(grep -o 'here/[a-z0-9-]*-lib\.sh' "$here/plan.sh" | sed 's|here/||' | sort -u) plan-reasons-lib.sh; do . "$here/$l"; done
  PLAN_SOFT_SECONDS=$1; ir_dir=$tu_dir; [ -z "$2" ] || ir_late_at=$2
  facts=$tu_facts; held_only=; pull_links=; pull_parts=; drive_comments=; pr_list=; snapshot=; us=$(printf '\037'); asked=
  plan_ready_hold_reasons 2>/dev/null
  printf '%s\n' "$reasons" | awk -F'\t' '$1 == "hold" { print $2 ": " $4 }' )
eq "the timed look holds the taken issue" "217: $tu_why" "$(tu_look 100000 "")"
rm -rf "$tu_dir/kept/.scratch"
eq "so does the woken look, past its time to read and with nothing kept" "217: $tu_why" "$(tu_look 0 0)"
tu_unread='Its "Taken by" notes could not be read, so it is not started; the next look reads them again'
rm -rf "$tu_dir/kept/.scratch"
eq "a failed read of the board's notes holds every ready issue and says so" "217: $tu_unread
218: $tu_unread" "$(tu_look 100000 "" "recent search own")"
rm -rf "$tu_dir/kept/.scratch"
eq "a failed search with nothing kept holds them too, a note that was read keeping its own words" "217: $tu_why
218: $tu_unread" "$(tu_look 100000 "" search)"

# The claim step, for an issue a proposal listed anyway.
tu_claim() { (cd "$tu_dir/kept" && FAKE="$tu_dir" FAIL="${TU_FAIL:-}" CLAIM_HOLD_OFF=1 CLAIM_SEE_SECONDS=0 PATH="$tu_dir/bin:$PATH" sh "$root/scripts/drive/claim.sh" "$@" 2>/dev/null); }
eq "a claim on a taken issue a proposal listed is refused" "taken: $tu_why" "$(tu_claim 217 claim drive-1)"
eq "and so is a unit that holds it" "taken: #217: $tu_why" "$(tu_claim 217,218 claim drive-1 | tail -n 1)"
eq "a claim whose notes cannot be read is refused, saying the read failed" "taken: $tu_unread" "$(TU_FAIL=own tu_claim 217 claim drive-2)"
eq "and so is a check" "taken: $tu_unread" "$(TU_FAIL=own tu_claim 217 check)"
eq "the approval's read names the note" "note$tu_tab$tu_why" "$(tu_claim 217 blocked)"
eq "and names a failed read" "note$tu_tab$tu_unread" "$(TU_FAIL=own tu_claim 218 blocked)"
eq "and says nothing of a free issue" "" "$(tu_claim 218 blocked)"
eq "nothing was posted on any issue" "no" "$([ -f "$tu_dir/writes" ] && echo yes || echo no)"

# The approval leaves a listed, taken issue out and says why.
tu_approval() ( here="$root/scripts/drive"; FAKE=$tu_dir; export FAKE; CLAIM_HOLD_OFF=1; export CLAIM_HOLD_OFF; PATH="$tu_dir/bin:$PATH"; export PATH
  . "$here/claim-holders-lib.sh"; goal_nums() { printf '%s\n' "$1" | grep -o '#[0-9]*' | tr -d '#'; }
  approved='dispatch #217 and #218'; cd "$tu_dir/kept" || exit 1; claim_holders_read
  printf '%s\n' "$approved"; for n in 217 218; do [ -s "$cd_dir/$n" ] && echo "left out: $n"; done; rm -rf "$cd_dir" )
eq "the approval leaves the taken issue out and says why" "dispatch #217 and #218
held: #217: $tu_why
left out: 217" "$(tu_approval)"

# A red change is sent no agent on notes nobody read.
tu_red() ( . "$root/scripts/drive/claim-lib.sh"; . "$root/scripts/drive/taken-lib.sh"
  gh() { return 1; }; us=$(printf '\037')
  plan_red_taken "pr${tu_tab}31${tu_tab}t${tu_tab}red${tu_tab}x${tu_tab}x${tu_tab}0${tu_tab}no" "31$us$us$us$us${us}217" | awk -F'\t' '{ print $11 ": " $15 }' )
eq "a red change whose issue's notes are unread waits, saying so" 'waiting: the "Taken by" notes could not be read, so no agent is sent until a look reads them' "$(tu_red)"
