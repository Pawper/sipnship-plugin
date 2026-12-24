section 'a red main held by a claim the service keeps with no comment is not owed a fix agent, nor is one whose claims cannot be read (#5906)'
# Maya's rooftop-garden app: main is red (issue 61) and an agent holds it by a claim the service keeps, so the issue has
# no comment. The look listed it as owed while the claim refused a second starter.
hm_dir=$(mktemp -d); mkdir -p "$hm_dir/bin" "$hm_dir/repo/scripts/ci"
cat > "$hm_dir/repo/scripts/ci/service-auth.sh" <<'HMAUTH'
service_sign_in() { sv_token=t; sv_id=77; return 0; }
HMAUTH
cat > "$hm_dir/bin/gh" <<'HMGH'
#!/bin/sh
[ "$1" = auth ] && exit 0
case "$*" in
  *labels=ci-red*) printf '61\t1000\n' ;;
  *"issues/61/comments"*) [ ! -f "$FAKE/no-comments" ] || exit 1 ;;
  *"actions/runs/"*) cat "$FAKE/run-status" 2>/dev/null ;;
esac
exit 0
HMGH
cat > "$hm_dir/bin/curl" <<'HMCURL'
#!/bin/sh
cat "$FAKE/held" 2>/dev/null; printf '\n%s' "$(cat "$FAKE/code")"
HMCURL
chmod +x "$hm_dir/bin/gh" "$hm_dir/bin/curl"
hm_look() { (cd "$hm_dir/repo" && unset CLAIM_HOLD_OFF && FAKE="$hm_dir" PATH="$hm_dir/bin:$PATH" SIPNSHIP_SETTLE=0 sh "$root/scripts/drive/fix-main-owed.sh"); }
echo 200 > "$hm_dir/code"
eq "with no claim kept anywhere it is owed one" "fix-main 61" "$(hm_look)"
printf '0\t%s\tClaim: drive-1\t\n' "$(date +%s)" > "$hm_dir/held"
eq "a claim kept with no comment is somebody on it" "" "$(hm_look)"
printf '0\t%s\tClaim: drive-1\t71\n' "$(date +%s)" > "$hm_dir/held"; echo completed > "$hm_dir/run-status"
eq "a kept claim whose run has ended holds nothing" "fix-main 61" "$(hm_look)"
: > "$hm_dir/held"
for hm_code in 000 503; do
  echo "$hm_code" > "$hm_dir/code"
  eq "a service answering $hm_code: who holds it cannot be known, so nothing is owed" "" "$(hm_look)"
done
echo 401 > "$hm_dir/code"
eq "a service that keeps nothing for this caller hides no claim" "fix-main 61" "$(hm_look)"
: > "$hm_dir/no-comments"
eq "comments that cannot be read owe nothing either" "" "$(hm_look)"
rm -rf "$hm_dir"
unset -f hm_look
block_end
