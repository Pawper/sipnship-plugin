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
while [ $# -gt 0 ]; do case "$1" in -X) method=$2; shift ;; -f|-F) shift ;; --jq) shift ;; repos/*) url=$1 ;; esac; shift; done
case "$method $url" in
  "GET repos/{owner}/{repo}/issues/comments?since="*) cat "$FAKE/recent" ;;
  "GET repos/{owner}/{repo}/issues/"[0-9]*"/comments"*) cat "$FAKE/comments" ;;
  "GET repos/{owner}/{repo}/issues/"[0-9]*) echo open ;;
  "GET repos/{owner}/{repo}/pulls"*) : ;;
  "POST "*) echo "$method $url" >> "$FAKE/writes"; echo 990 ;;
esac
GHEOF
chmod +x "$tn_dir/bin/gh"
tn_claim() { (cd "$tn_dir" && FAKE="$tn_dir" CLAIM_HOLD_OFF=1 CLAIM_SEE_SECONDS=0 PATH="$tn_dir/bin:$PATH" sh "$root/scripts/drive/claim.sh" "$@" 2>/dev/null); }
tn_now=$(date +%s)
tn_note="Taken by the coordinator's session; no round should start this."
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

. "$root/scripts/drive/claim-lib.sh"
tn_tab=$(printf '\t')
tn_facts=$(printf 'issue\t217\tWatering schedule\tstate:ready\t\t\nissue\t218\tShade map\tstate:ready\t\t\nissue\t219\tSeed list\tstate:in-progress\t\t\n')
printf '217\t%s\t%s\n218\t%s\t%s\n218\t%s\tNo longer taken\n219\t%s\t%s\n' "$(( tn_now - 3600 ))" "$tn_note" "$(( tn_now - 3600 ))" "$tn_note" "$(( tn_now - 60 ))" "$(( tn_now - 3600 ))" "$tn_note" > "$tn_dir/recent"
eq "the plan holds the noted Ready issue only, with why" "hold${tn_tab}217${tn_tab}Watering schedule${tn_tab}$tn_why" "$(FAKE="$tn_dir" PATH="$tn_dir/bin:$PATH" taken_ready_holds "$tn_facts")"
eq "a newer note after a release holds again, its day started afresh" "218${tn_tab}24${tn_tab}Taken by Maya" "$(taken_standing "$(printf '218\t%s\tNo longer taken\n218\t%s\tTaken by Maya\n' "$(( tn_now - 60 ))" "$tn_now")" "$tn_now" 86400)"
eq "the plan's hold is read afresh each round, never carried from the last one" "" "$(. "$root/scripts/drive/held-round-lib.sh"; published_holds "$(printf '2026-01-01T00:00:00Z\tsipnship-proposal {"status":"proposed","held":[{"issues":[217],"why":"Marked as taken: \\"Taken by a session, after the running round\\""}]}')" "$tn_facts" "")"
unset -f tn_claim
