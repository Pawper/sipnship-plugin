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
# Where the service does not answer, the claim is a comment, as before.
eq "with no service to answer, claim_hold says nothing and the caller goes on with a comment" "" "$(cd "$kh_dir/repo" && PATH="$kh_dir/bin:$PATH" FAKE="$kh_dir" CLAIM_HOLD_OFF=1 sh -c ". '$root/scripts/drive/claim-lib.sh'; claim_hold take 217 x" || true)"
rm -rf "$kh_dir"
unset -f kh_run
