section 'a log line is posted as the app when the project is connected, and as the builder when it is not (drive)'
# Maya's rooftop-garden app: the drive's handoff note goes through the service as the app when she has connected, and
# through her own sign-in when she has not or the service refuses it (#2308).
lp_d=$(mktemp -d); mkdir -p "$lp_d/bin" "$lp_d/repo/scripts/ci"
: > "$lp_d/repo/scripts/ci/service-auth.sh"
cat > "$lp_d/bin/curl" <<'FAKECURL'
#!/bin/sh
cat > /dev/null
printf '%s\n' "$*" >> "$LP_LOG"
printf '%s' "$LP_REPLY"
FAKECURL
cat > "$lp_d/bin/gh" <<'FAKEGH'
#!/bin/sh
printf '%s\n' "$*" >> "$LP_LOG"
echo "https://github.com/maya/rooftop/issues/3#issuecomment-9"
FAKEGH
chmod +x "$lp_d/bin/curl" "$lp_d/bin/gh"
printf 'Handoff: the watering plan is in review.\n' > "$lp_d/note.md"
lp_run() {
  : > "$lp_d/log"
  ( cd "$lp_d/repo" || exit 1
    PATH="$lp_d/bin:$PATH"; LP_LOG="$lp_d/log"; export LP_LOG LP_REPLY
    QUEUE_SERVICE_AUTH_LOADED=1
    service_sign_in() { if [ "$LP_SIGNED_IN" = yes ]; then sv_token=t; sv_id=77; return 0; fi; return 1; }
    git() { if [ "$*" = "remote get-url origin" ]; then echo "https://github.com/maya/rooftop.git"; else command git "$@"; fi; }
    . "$root/scripts/drive/log-post-lib.sh"
    log_post drive 3 "$lp_d/note.md" 2>"$lp_d/err"
  )
}
eq "connected: the line goes through the service and names the drive's issue" "https://github.com/maya/rooftop/issues/7" "$(LP_SIGNED_IN=yes LP_REPLY='{"issue":7}
201' lp_run)"
eq "connected: the service gets the kind and the line, and the builder's own sign-in is not used" "1 0" "$(grep -c '/v1/repos/77/log-comment' "$lp_d/log") $(grep -c 'issues/3/comments' "$lp_d/log")"
eq "connected: a log that moved is said in one line" "The drive log now lives on #7, not #3; the line was posted there." "$(cat "$lp_d/err")"
eq "connected: on the issue named, nothing is said, the line simply went" "" "$(LP_SIGNED_IN=yes LP_REPLY='{"issue":3}
201' lp_run >/dev/null; cat "$lp_d/err")"
eq "not connected: the line is posted as before, with the builder's sign-in" "https://github.com/maya/rooftop/issues/3#issuecomment-9" "$(LP_SIGNED_IN=no LP_REPLY='' lp_run)"
eq "not connected: no call reached the service, and nothing is said" "0 0" "$(grep -c 'log-comment' "$lp_d/log") $(wc -c < "$lp_d/err" | tr -d ' ')"
eq "the service refuses: the line is not lost, it is posted as the builder" "https://github.com/maya/rooftop/issues/3#issuecomment-9" "$(LP_SIGNED_IN=yes LP_REPLY='{"code":"comment_refused"}
502' lp_run)"
eq "the service refuses: it says so in one line" "The service did not take the log line, so it is posted with your own sign-in instead." "$(cat "$lp_d/err")"
eq "no answer at all from the service is a refusal too" "yes" "$(LP_SIGNED_IN=yes LP_REPLY='' lp_run >/dev/null; [ "$(wc -l < "$lp_d/err" | tr -d ' ')" = 1 ] && echo yes)"
eq "the handoff and the round's publisher post through the helper" "1 1" "$(grep -c 'log_post drive' "$root/scripts/drive/handoff.sh") $(grep -c 'log_post drive' "$root/scripts/drive/publish-round.sh")"
