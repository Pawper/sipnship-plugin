section 'a claim is kept by the service with no comment of its own, and two looks racing for one issue cannot both start it (#4930)'
# Maya's rooftop-garden app: every claim the drive posted as a comment was mail to her. Where her project is connected the
# service keeps the claim itself, in a line of its own, and answers who holds the issue; the claim is a comment only where
# the service cannot keep it. The stand-in service below holds one list and answers one caller at a time, as the real one does.
kh_dir=$(mktemp -d); mkdir -p "$kh_dir/bin" "$kh_dir/repo/scripts/ci"
cat > "$kh_dir/repo/scripts/ci/service-auth.sh" <<'AUTHEOF'
service_sign_in() { sv_token=t; sv_id=77; return 0; }
AUTHEOF
cat > "$kh_dir/bin/gh" <<'GHEOF'
#!/bin/sh
# An open issue with no comments, no branch and no pull request.
case "$*" in
  *"issues/"[0-9]*"/comments"*) : ;;
  *"repos/{owner}/{repo}/issues/"[0-9]*) echo open ;;
esac
exit 0
GHEOF
cat > "$kh_dir/bin/curl" <<'CURLEOF'
#!/bin/sh
data=; url=; method=GET
while [ $# -gt 0 ]; do case "$1" in -X) method=$2; shift ;; --data) data=$2; shift ;; http*) url=$1 ;; esac; shift; done
echo "$method $url" >> "$FAKE/calls"
# "down" holds the status the service answers with while it cannot say who holds anything.
if [ -f "$FAKE/down" ]; then printf '\n%s' "$(cat "$FAKE/down")"; exit 0; fi
case "$method $url" in
  "POST "*"/claim-hold")
    act=$(printf '%s' "$data" | sed 's/.*"action":"\([a-z]*\)".*/\1/'); tok=$(printf '%s' "$data" | sed 's/.*"token":"\([^"]*\)".*/\1/')
    if [ "$act" = take ]; then
      cur=$(grep -v '^$' "$FAKE/held" 2>/dev/null | awk -F'\t' '{ t = $3; sub(/^Claim: /, "", t); print t }' | head -n 1)
      if [ -n "$cur" ] && [ "$cur" != "$tok" ]; then printf '{"took":false,"holder":"%s"}\n200' "$cur"
      else [ "$cur" = "$tok" ] || printf '0\t%s\tClaim: %s\t\n' "$(date +%s)" "$tok" >> "$FAKE/held"; printf '{"took":true}\n200'; fi
    else
      if grep -q "Claim: $tok" "$FAKE/held" 2>/dev/null; then grep -v "Claim: $tok" "$FAKE/held" > "$FAKE/held.new"; mv "$FAKE/held.new" "$FAKE/held"; printf '{"released":true}\n200'
      else printf '{"code":"not_quiet"}\n404'; fi
    fi ;;
  "GET "*"/claim-lines/"*) cat "$FAKE/held"; printf '\n200' ;;
esac
CURLEOF
chmod +x "$kh_dir/bin/gh" "$kh_dir/bin/curl"
kh_run() { ( cd "$kh_dir/repo" || exit 1; FAKE="$kh_dir"; export FAKE; PATH="$kh_dir/bin:$PATH"; CLAIM_SEE_SECONDS=0; export CLAIM_SEE_SECONDS; sh "$root/scripts/drive/claim.sh" "$@" 2>&1 | tail -n 1 ); }
: > "$kh_dir/held"; : > "$kh_dir/calls"
eq "the first look holds the issue" "claimed drive-1" "$(kh_run 217 claim drive-1)"
eq "a second look is told who holds it, and cannot start the issue" "taken: another starter claimed it (drive-1)" "$(kh_run 217 claim wake-2)"
eq "the holder's own check still reads free" "free" "$(kh_run 217 check drive-1)"
eq "another starter's check reads it taken" "taken: another starter claimed it (drive-1)" "$(kh_run 217 check wake-2)"
eq "the claim the service keeps is read back as the plugin reads a claim comment" "drive-1	" "$(cd "$kh_dir/repo" && FAKE="$kh_dir" PATH="$kh_dir/bin:$PATH" sh -c ". '$root/scripts/drive/claim-lib.sh'; claim_held_lines 217" | cut -f3 | sed 's/^Claim: //' | tr '\n' '	')"
eq "the release ends it with no comment, and the issue is free for the next look" "released drive-1|claimed wake-2" "$(kh_run 217 release drive-1)|$(kh_run 217 claim wake-2)"
eq "no claim was posted as a comment through the service" "0" "$(grep -c 'claim-comment' "$kh_dir/calls" | tr -d ' ')"
# A second look that cannot read the service does not know the issue is held, so it must not claim it (#5496).
kh_run 217 release wake-2 >/dev/null; kh_run 217 claim drive-1 >/dev/null
kh_unread="the service that keeps claims did not answer, so who holds this issue cannot be known; try again at the next look"
SIPNSHIP_SETTLE=0; export SIPNSHIP_SETTLE
for kh_code in 000 503; do
  echo "$kh_code" > "$kh_dir/down"; : > "$kh_dir/calls"
  eq "a service answering $kh_code: a second look claims nothing" "taken: $kh_unread" "$(kh_run 217 claim wake-2)"
  eq "a service answering $kh_code: a look with no claim of its own reads taken" "taken: $kh_unread" "$(kh_run 217 check)"
  eq "a service answering $kh_code: a unit of two issues claims neither" "taken: #217: $kh_unread" "$(kh_run 217,218 claim wake-2)"
  eq "a service answering $kh_code: no claim comment is posted" "0" "$(grep -c 'claim-comment' "$kh_dir/calls" | tr -d ' ')"
done
eq "the holder's agent, given its token, is not stopped by the silence" "free" "$(kh_run 217 check drive-1)"
echo 401 > "$kh_dir/down"
eq "a service that keeps nothing for this caller hides no claim" "0" "$(cd "$kh_dir/repo" && FAKE="$kh_dir" PATH="$kh_dir/bin:$PATH" sh -c ". '$root/scripts/drive/claim-lib.sh'; claim_held_lines 217 >/dev/null; echo \$?")"
rm -f "$kh_dir/down"; unset SIPNSHIP_SETTLE
eq "once it answers again the second look is told who holds the issue" "taken: another starter claimed it (drive-1)" "$(kh_run 217 claim wake-2)"
# Where the service is turned off there is nothing to take, and the claim is a comment as before.
eq "with no service to answer, claim_hold says nothing and the caller goes on with a comment" "" "$(cd "$kh_dir/repo" && PATH="$kh_dir/bin:$PATH" FAKE="$kh_dir" CLAIM_HOLD_OFF=1 sh -c ". '$root/scripts/drive/claim-lib.sh'; claim_hold take 217 x" || true)"
rm -rf "$kh_dir"
unset -f kh_run
