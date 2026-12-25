section 'a red main with a standing "Taken by" note is not owed a fix agent, nor is a red change while the service claims cannot be read (#5914)'
# Maya's rooftop-garden app: main is red (issue 61) and a person took it by hand with a plain note; separately a red change
# closing issue 61 is looked at while the service that keeps claims does not answer.
tk_dir=$(mktemp -d); mkdir -p "$tk_dir/bin" "$tk_dir/repo/scripts/ci"
cat > "$tk_dir/repo/scripts/ci/service-auth.sh" <<'TKAUTH'
service_sign_in() { sv_token=t; sv_id=77; return 0; }
TKAUTH
cat > "$tk_dir/bin/gh" <<'TKGH'
#!/bin/sh
[ "$1" = auth ] && exit 0
us=$(printf '\037')
case "$*" in
  *labels=ci-red*) printf '61\t1000\n' ;;
  *"issues/61/comments"*) cat "$FAKE/comments" 2>/dev/null ;;
  *"pulls?state=open"*) [ ! -f "$FAKE/pull" ] || printf '42%saaa%s%s%s61%s\n' "$us" "$us" "$us" "$us" "$us" ;;
  *"/check-runs"*) printf 'completed\tfailure\tchecks\t71\n' ;;
  *"/commits/"*"/status"*) ;;
  *"/commits/"*) echo 1000 ;;
esac
exit 0
TKGH
cat > "$tk_dir/bin/curl" <<'TKCURL'
#!/bin/sh
printf '\n%s' "$(cat "$FAKE/code")"
TKCURL
chmod +x "$tk_dir/bin/gh" "$tk_dir/bin/curl"
tk_look() { (cd "$tk_dir/repo" && unset CLAIM_HOLD_OFF && FAKE="$tk_dir" PATH="$tk_dir/bin:$PATH" SIPNSHIP_SETTLE=0 sh "$root/scripts/drive/$1"); }
echo 200 > "$tk_dir/code"
eq "a red main nobody holds is owed one" "fix-main 61" "$(tk_look fix-main-owed.sh)"
printf '9\t%s\tTaken by the coordinator.\t\n' "$(date +%s)" > "$tk_dir/comments"
eq "a red main whose issue carries a standing Taken by note is not listed" "" "$(tk_look fix-main-owed.sh)"
: > "$tk_dir/comments"
: > "$tk_dir/pull"
eq "a red change is owed a fix agent when the claims can be read and none is held" "fix-agent 42" "$(tk_look fix-owed.sh | grep '^fix-agent ')"
echo 503 > "$tk_dir/code"
eq "when the service's claims cannot be read no red change is owed one" "" "$(tk_look fix-owed.sh | grep '^fix-agent ')"
rm -rf "$tk_dir"
unset -f tk_look
block_end
