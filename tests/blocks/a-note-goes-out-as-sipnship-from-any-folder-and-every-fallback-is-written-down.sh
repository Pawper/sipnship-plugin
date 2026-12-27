section 'a note goes out as SipNShip from any folder and every fallback is written down (drive)'
# Maya's rooftop-garden app, connected: her repository's own sign-in helper is found from its root, so a note posted
# from a folder deep inside it still goes out as SipNShip; a note or a log line refused for a while is tried again;
# and whatever does go out under her own sign-in is written to the fallback log with its reason (#5234). The service
# and GitHub are stand-ins on the path (curl, gh), and the helpers need node: nothing real is called.
fw_d=$(mktemp -d "${TMPDIR:-/tmp}/fw-XXXXXX"); mkdir -p "$fw_d/bin" "$fw_d/repo/scripts/ci" "$fw_d/repo/garden/beds"
cp "$root/templates/scripts/ci/service-auth.sh" "$fw_d/repo/scripts/ci/service-auth.sh"
git -C "$fw_d/repo" init -q; git -C "$fw_d/repo" remote add origin https://github.com/maya/rooftop.git
cat > "$fw_d/bin/gh" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >> "$FW_DIR/gh"
case "$*" in
  *'labels=drive'*) echo 3 ;;
  *'-X POST'*comments*) echo "https://github.com/maya/rooftop/issues/5#issuecomment-9" ;;
esac
exit 0
EOF
# Each call takes the next status in FW_DIR/answers, the last one repeated; 28 is a timeout.
cat > "$fw_d/bin/curl" <<'EOF'
#!/bin/sh
cat > /dev/null 2>&1 || true
printf '%s\n' "$*" >> "$FW_DIR/curl"
n=$(wc -l < "$FW_DIR/curl" | tr -d ' ')
a=$(sed -n "${n}p" "$FW_DIR/answers"); [ -n "$a" ] || a=$(tail -n 1 "$FW_DIR/answers")
case "$a" in
  28) printf '\n000'; exit 28 ;;
  201) printf '{"issue":3}\n201' ;;
  *) printf '{"say":"nope"}\n%s' "$a" ;;
esac
EOF
chmod +x "$fw_d/bin/gh" "$fw_d/bin/curl"
printf 'Two beds still need a watering plan.\n' > "$fw_d/note.md"
# fw_run "ANSWERS" SCRIPT ARGS...: one drive script, run from a folder two levels down.
fw_run() {
  rm -f "$fw_d/gh" "$fw_d/curl" "$fw_d/fallbacks.log" "$fw_d/repo/.git/sipnship-app-fallback"; : > "$fw_d/gh"; : > "$fw_d/curl"
  printf '%s\n' $1 > "$fw_d/answers"; shift
  ( cd "$fw_d/repo/garden/beds" && FW_DIR=$fw_d PATH="$fw_d/bin:$PATH" SIPNSHIP_REPO_TOKEN=sns_repo_test SIPNSHIP_REPO_ID=77 SIPNSHIP_SETTLE=0 SIPNSHIP_FALLBACK_LOG="$fw_d/fallbacks.log" sh "$@" 2>"$fw_d/err" )
}
fw_counted() { cut -f2,3 "$fw_d/fallbacks.log" 2>/dev/null | tr '\t\n' ': ' | sed 's/ *$//'; }
fw_state() { echo "$(grep -c . "$fw_d/curl") calls, $(grep -c -- '-X POST.*comments' "$fw_d/gh") by gh, log: $(fw_counted)"; }

fw_out=$(fw_run 201 "$root/scripts/drive/comment.sh" 5 "$fw_d/note.md")
eq "from a subfolder the note goes out as SipNShip and no gh comment is made" "https://github.com/maya/rooftop/issues/5|1 calls, 0 by gh, log: " "$fw_out|$(fw_state)"
fw_out=$(fw_run "503 429 201" "$root/scripts/drive/comment.sh" 5 "$fw_d/note.md")
eq "a note refused for a while is tried again, and goes out as SipNShip on the third call" "3 calls, 0 by gh, log: " "$(fw_state)"
fw_out=$(fw_run 503 "$root/scripts/drive/comment.sh" 5 "$fw_d/note.md")
eq "a note the service never takes is tried three times, posted as before and counted" "3 calls, 1 by gh, log: note:busy" "$(fw_state)"
fw_out=$(fw_run 413 "$root/scripts/drive/comment.sh" 5 "$fw_d/note.md")
eq "a note no second try can pass is posted at once and counted" "1 calls, 1 by gh, log: note:too-long" "$(fw_state)"
printf 'Handoff: the watering plan is in review.\n' > "$fw_d/handoff.md"
fw_out=$(fw_run "28 201" "$root/scripts/drive/handoff.sh" post "$fw_d/handoff.md" --issue 3)
eq "a log line that timed out is looked for, then tried again" "2 calls, 0 by gh, log: " "$(fw_state)"
fw_out=$(fw_run 429 "$root/scripts/drive/handoff.sh" post "$fw_d/handoff.md" --issue 3)
eq "a log line the service never takes is posted as before and counted" "3 calls, 1 by gh, log: log:rate-limit" "$(fw_state)"

fw_out=$(fw_run 201 "$root/scripts/drive/wake-passed.sh" runner-wake-busy "Maya's laptop")
eq "a pass the wake did not take is recorded as SipNShip" "1 1 calls, 0 by gh, log: " "$(grep -c '/v1/repos/77/log-comment' "$fw_d/curl") $(fw_state)"
fw_out=$(fw_run 422 "$root/scripts/drive/wake-passed.sh" check-failed "Maya's laptop")
eq "and where the service refuses it, it is still recorded, said and counted" "Recorded on #3: the plugin wake did not take this start (check-failed).|1 calls, 1 by gh, log: log:other|1" "$fw_out|$(fw_state)|$(grep -c 'your own sign-in' "$fw_d/err")"

# The rolled-over issue and each comment carried to it are counted too.
printf '. "$1/scripts/drive/rollover-post-lib.sh"\nrollover_open "Drive log" "$2" drive\nrollover_carry 8 "$2"\nexit 0\n' > "$fw_d/roll.sh"
fw_out=$(fw_run 422 "$fw_d/roll.sh" "$root" "$fw_d/note.md")
eq "a rolled-over issue and a carried comment the service refuses are counted" "rollover:other rollover-comment:other" "$(fw_counted)"

# The line the next note carries says what happened to the earlier one, not always that the service was out of reach (#5843).
fw_line() { fw_run "$1" "$root/scripts/drive/comment.sh" 5 "$fw_d/note.md" >/dev/null 2>&1; ( cd "$fw_d/repo" && sh -c '. "$1/scripts/drive/app-post-lib.sh"; app_fallback_line' sh "$root" ); }
eq "after a busy service the next note says it was busy" 'The earlier note that begins "Two beds still need a watering plan." was posted with your own sign-in, because the service was busy.' "$(fw_line 503)"
eq "after a timeout it says the service took too long" 'The earlier note that begins "Two beds still need a watering plan." was posted with your own sign-in, because the service took too long to answer.' "$(fw_line 28)"
eq "after a refusal it says the service refused it" 'The earlier note that begins "Two beds still need a watering plan." was posted with your own sign-in, because the service refused it.' "$(fw_line 422)"
eq "and only when it was out of reach does it say so" 'The earlier note that begins "Two beds still need a watering plan." was posted with your own sign-in, because the service could not be reached.' "$(fw_line 000)"
rm -rf "$fw_d"
