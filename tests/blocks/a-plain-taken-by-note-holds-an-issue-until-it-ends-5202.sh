section 'a plain "Taken by" note holds an issue until it ends (drive, #5202)'
# Maya's rooftop-garden app: a session said in a plain comment that it had taken the watering schedule, and the drive still
# read the issue as free and put it in a round. The note is now read by the claim check and by the plan, says why it holds,
# and ends with a "No longer taken" comment or by itself after a day.
tn_dir=$(mktemp -d); mkdir -p "$tn_dir/bin"
cat > "$tn_dir/bin/gh" <<'GHEOF'
#!/bin/sh
# A stand-in for gh api: an issue's comments are $FAKE/comments (ID, epoch, first line, run).
[ "$1" = auth ] && exit 0
shift; method=GET; url=
while [ $# -gt 0 ]; do case "$1" in -X) method=$2; shift ;; -f|-F) shift ;; --jq) shift ;; repos/*|search/*) url=$1 ;; esac; shift; done
case "$method $url" in
  "GET repos/{owner}/{repo}/issues/comments?since="*) cat "$FAKE/recent" ;;
  "GET search/issues?"*) cat "$FAKE/found" 2>/dev/null || : ;;
  "GET repos/{owner}/{repo}/issues/"[0-9]*"/comments"*) cat "$FAKE/comments" ;;
  "GET repos/{owner}/{repo}/issues/"[0-9]*) echo open ;;
  "GET repos/{owner}/{repo}/pulls"*) : ;;
  "POST "*) echo "$method $url" >> "$FAKE/writes"; echo 990 ;;
esac
GHEOF
chmod +x "$tn_dir/bin/gh"
tn_claim() { (cd "$tn_dir" && FAKE="$tn_dir" CLAIM_HOLD_OFF=1 CLAIM_SEE_SECONDS=0 PATH="$tn_dir/bin:$PATH" sh "$root/scripts/drive/claim.sh" "$@" 2>/dev/null); }
tn_now=$(date +%s)
tn_note="Taken by the coordinator's session."
tn_last="Taken by the coordinator's session; no round should start this."
tn_why="Marked as taken: \"$tn_note\" It ends with a comment that starts \"No longer taken\", or by itself in 23 hours"
printf '901\t%s\t%s\t\n' "$(( tn_now - 3600 ))" "$tn_note" > "$tn_dir/comments"
eq "a check on a noted issue says it is taken, why, and how the note ends" "taken: $tn_why" "$(tn_claim 217 check)"
eq "a claim on it is refused the same way" "taken: $tn_why" "$(tn_claim 217 claim drive-1)"
eq "and nothing is posted on the issue" "no" "$([ -f "$tn_dir/writes" ] && echo yes || echo no)"
printf '902\t%s\tClaim: coord-1\t\n' "$(( tn_now - 60 ))" >> "$tn_dir/comments"
eq "the agent whose own claim holds the issue passes its check" "free" "$(tn_claim 217 check coord-1)"
printf '901\t%s\t%s\t\n902\t%s\tNo longer taken: the session is done.\t\n' "$(( tn_now - 3600 ))" "$tn_note" "$(( tn_now - 60 ))" > "$tn_dir/comments"
eq "a later release line frees the issue" "free" "$(tn_claim 217 check)"
printf '901\t%s\t%s\t\n' "$(( tn_now - 90000 ))" "$tn_note" > "$tn_dir/comments"
eq "a note older than a day holds nothing" "free" "$(tn_claim 217 check)"

# A note that says no round should start the issue does not run out (#5766): the work on it must happen once.
tn_stays="Marked as taken: \"$tn_last\" It stays held until a comment that starts \"No longer taken\""
printf '901\t%s\t%s\t\n' "$(( tn_now - 900000 ))" "$tn_last" > "$tn_dir/comments"
eq "a note that says no round should start it still holds days later" "taken: $tn_stays" "$(tn_claim 217 check)"
printf '901\t%s\t%s\t\n902\t%s\tTaken by Maya\t\n' "$(( tn_now - 900000 ))" "$tn_last" "$(( tn_now - 800000 ))" > "$tn_dir/comments"
eq "a later plain note does not let it run out" "taken: $tn_stays" "$(tn_claim 217 check)"
printf '901\t%s\t%s\t\n902\t%s\tNo longer taken\t\n' "$(( tn_now - 900000 ))" "$tn_last" "$(( tn_now - 60 ))" > "$tn_dir/comments"
eq "only the release line ends it" "free" "$(tn_claim 217 check)"

. "$root/scripts/drive/claim-lib.sh"
. "$root/scripts/drive/taken-lib.sh"
tn_tab=$(printf '\t')
tn_facts=$(printf 'issue\t217\tWatering schedule\tstate:ready\t\t\nissue\t218\tShade map\tstate:ready\t\t\nissue\t219\tSeed list\tstate:in-progress\t\t\n')
printf '217\t%s\t%s\n218\t%s\t%s\n218\t%s\tNo longer taken\n219\t%s\t%s\n' "$(( tn_now - 3600 ))" "$tn_note" "$(( tn_now - 3600 ))" "$tn_note" "$(( tn_now - 60 ))" "$(( tn_now - 3600 ))" "$tn_note" > "$tn_dir/recent"
eq "the plan holds the noted Ready issue only, with why" "hold${tn_tab}217${tn_tab}Watering schedule${tn_tab}$tn_why" "$(FAKE="$tn_dir" PATH="$tn_dir/bin:$PATH" taken_ready_holds "$tn_facts")"
eq "a newer note after a release holds again, its day started afresh" "218${tn_tab}24${tn_tab}Taken by Maya" "$(taken_standing "$(printf '218\t%s\tNo longer taken\n218\t%s\tTaken by Maya\n' "$(( tn_now - 60 ))" "$tn_now")" "$tn_now" 86400)"
eq "the plan's hold is read afresh each round, never carried from the last one" "" "$(. "$root/scripts/drive/held-round-lib.sh"; published_holds "$(printf '2026-01-01T00:00:00Z\tsipnship-proposal {"status":"proposed","held":[{"issues":[217],"why":"Marked as taken: \\"Taken by a session, after the running round\\""}]}')" "$tn_facts" "")"
# A lasting note older than the day the plan reads is found by a search, and that issue's own notes are read.
: > "$tn_dir/recent"; echo 217 > "$tn_dir/found"
printf '217\t%s\t%s\n' "$(( tn_now - 900000 ))" "$tn_last" > "$tn_dir/comments"
tn_want="hold${tn_tab}217${tn_tab}Watering schedule${tn_tab}$tn_stays"
eq "the plan holds a lasting note days old" "$tn_want" "$(FAKE="$tn_dir" PATH="$tn_dir/bin:$PATH" taken_ready_holds "$tn_facts")"
printf '217\t%s\t%s\n217\t%s\tNo longer taken\n' "$(( tn_now - 900000 ))" "$tn_last" "$(( tn_now - 800000 ))" > "$tn_dir/comments"
eq "and not once a release line followed it" "" "$(FAKE="$tn_dir" PATH="$tn_dir/bin:$PATH" taken_ready_holds "$tn_facts")"
# What stands is kept, so a look short of time or a failed read still holds it (#6189).
tn_kept=$(mktemp -d)/taken.tsv; tn_far=$(($(date +%s) + 7200))
printf '217\t0\tTaken by hand; no round should start this.\n' > "$tn_kept"
eq "a look with no time to read holds a kept lasting note" "hold 217" "$(PLAN_TAKEN_KEPT=$tn_kept; taken_kept_holds "$tn_facts" | awk -F'\t' '{ print $1, $2 }')"
eq "and so does a look whose reads fail, holding the rest as unread (#6803)" "hold 217
hold 218" "$(gh() { return 1; }; PLAN_TAKEN_KEPT=$tn_kept; taken_ready_holds "$tn_facts" | awk -F'\t' '{ print $1, $2 }')"
printf '217\t%s\tTaken by hand\n' "$tn_far" > "$tn_kept"
eq "a kept note that runs out holds until it does" "hold 217" "$(PLAN_TAKEN_KEPT=$tn_kept; taken_kept_holds "$tn_facts" | awk -F'\t' '{ print $1, $2 }')"
printf '217\t1\tTaken by hand\n' > "$tn_kept"
eq "and not after" "" "$(PLAN_TAKEN_KEPT=$tn_kept; taken_kept_holds "$tn_facts")"
eq "a good read replaces what was kept" "" "$(gh() { :; }; PLAN_TAKEN_KEPT=$tn_kept; taken_ready_holds "$tn_facts"; taken_kept_holds "$tn_facts")"
unset -f tn_claim

# A held issue never keeps other ready work in its files waiting (#5766).
. "$root/tests/plan-ready-case.sh"
tn_two=$(prc_row 217 "Watering schedule" "Beds." src/beds.ts; prc_row 218 "Shade map" "Beds." src/beds.ts)
tn_placed=$(plan_case "$tn_two" "" "" "$(printf 'hold\t217\tWatering schedule\tMarked as taken')")
eq "the other ready issue in the same file is still placed, and the held one is only held" "218 hold" "$(printf '%s\n' "$tn_placed" | awk -F'\t' '$1 == "hold" { print "hold"; next } NF { print $1 }' | tr '\n' ' ' | sed 's/ $//')"
