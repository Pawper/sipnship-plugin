section 'the claim comment itself, and the rolled-over issue, are posted by the app too (#3324)'
# Maya's rooftop-garden app: the claim's own creation and its lost-race edit, and the rolled-over
# issue's own opening and what it carries, go to the service to be posted as the app; her own sign-in
# takes over only where the service cannot, the same fallback every other note already has.
cc_d=$(mktemp -d); mkdir -p "$cc_d/bin" "$cc_d/repo/scripts/ci" "$cc_d/repo"
: > "$cc_d/repo/scripts/ci/service-auth.sh"
command git init -q "$cc_d/repo"
cat > "$cc_d/bin/curl" <<'FAKECURL'
#!/bin/sh
printf '%s\n' "$*" >> "$CC_LOG"
cat >> "$CC_LOG"
printf '%s' "$CC_REPLY"
FAKECURL
cat > "$cc_d/bin/gh" <<'FAKEGH'
#!/bin/sh
printf 'gh %s\n' "$*" >> "$CC_LOG"
case "$*" in
  *"--jq .id"*) echo 55 ;;
  *) echo "https://github.com/maya/rooftop/issues/5#issuecomment-9" ;;
esac
FAKEGH
chmod +x "$cc_d/bin/curl" "$cc_d/bin/gh"
cc_run() {
  ( cd "$cc_d/repo" || exit 1
    PATH="$cc_d/bin:$PATH"; CC_LOG="$cc_d/log"; export CC_LOG CC_REPLY
    QUEUE_SERVICE_AUTH_LOADED=1
    service_sign_in() { if [ "$CC_SIGNED_IN" = yes ]; then sv_token=t; sv_id=77; return 0; fi; return 1; }
    git() { if [ "$*" = "remote get-url origin" ]; then echo "https://github.com/maya/rooftop.git"; else command git "$@"; fi; }
    app_here="$root/scripts/drive"  # the caller says where its helpers sit; a plain sh (dash) cannot tell from BASH_SOURCE
    . "$root/scripts/drive/app-post-lib.sh"
    cc_claim_create() { app_post_claim_text "$1" "$2"; }
    cc_claim_patch() { app_patch_claim_text "$1" "$2" "$3"; echo "rc=$?"; }
    cc_rollover_open() { app_post_rollover_open "$1" "$2" "$3"; }
    cc_rollover_carry() { app_post_rollover_comment "$1" "$2"; echo "rc=$?"; }
    "$@"
  )
}
: > "$cc_d/log"
eq "the claim is posted as the app, and answers its own comment number and the road it took" "909	service 1 0" "$(CC_SIGNED_IN=yes CC_REPLY='{"id":909}
201' cc_run cc_claim_create 5 "Claim: drive-1") $(grep -c '/v1/repos/77/claim-comment' "$cc_d/log") $(grep -c '^gh ' "$cc_d/log")"
: > "$cc_d/log"
CC_SIGNED_IN=yes CC_REPLY='{"code":"comment_refused"}
502' cc_run cc_claim_create 5 "Claim: drive-1" >/dev/null
eq "the service refuses the claim: her own sign-in posts it instead" "1" "$(grep -c '^gh api -X POST repos/{owner}/{repo}/issues/5/comments -F body=@' "$cc_d/log")"
: > "$cc_d/log"
eq "a lost race is edited in place through the service, the same way it was made" "rc=0 1 0" "$(CC_SIGNED_IN=yes CC_REPLY='200' cc_run cc_claim_patch 909 "Claim released: drive-1" service) $(grep -c '/v1/repos/77/claim-comment/909' "$cc_d/log") $(grep -c '^gh ' "$cc_d/log")"
: > "$cc_d/log"
eq "a claim made with her own sign-in is edited back the same way, with no call to the service" "rc=0 0" "$(CC_SIGNED_IN=yes CC_REPLY='' cc_run cc_claim_patch 909 "Claim released: drive-1" gh) $(grep -c '/v1/repos/' "$cc_d/log")"
: > "$cc_d/log"
eq "the rolled-over issue itself is opened as the app, and answers its own number" "501 1 0" "$(CC_SIGNED_IN=yes CC_REPLY='{"number":501}
201' cc_run cc_rollover_open Drive "Continues #40." drive) $(grep -c '/v1/repos/77/rollover-issue' "$cc_d/log") $(grep -c '^gh ' "$cc_d/log")"
: > "$cc_d/log"
eq "a carried comment goes to the service too, verbatim" "rc=0 1" "$(CC_SIGNED_IN=yes CC_REPLY='201' cc_run cc_rollover_carry 501 "Round 9: starting #214.") $(grep -c '/v1/repos/77/rollover-comment' "$cc_d/log")"
eq "a project the service never served opens nothing itself, leaving the new issue to the caller's own sign-in" "" "$(CC_SIGNED_IN=no CC_REPLY='' cc_run cc_rollover_open Drive "" "" || true)"
