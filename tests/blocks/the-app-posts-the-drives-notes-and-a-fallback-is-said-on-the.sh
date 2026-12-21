section 'the app posts the drive'"'"'s notes, and a fallback is said on the next one (drive, #3320)'
# Maya's rooftop-garden app: every note the drive writes goes to the service to be posted as the app, from any folder of
# her checkout; her own sign-in posts one only where the service cannot take it, and the next note says so in one line.
. "$root/scripts/drive/app-post-lib.sh"
ap_d=$(mktemp -d); mkdir -p "$ap_d/bin" "$ap_d/repo/scripts/ci" "$ap_d/repo"
: > "$ap_d/repo/scripts/ci/service-auth.sh"
command git init -q "$ap_d/repo"
cat > "$ap_d/bin/curl" <<'FAKECURL'
#!/bin/sh
printf '%s\n' "$*" >> "$AP_LOG"
cat >> "$AP_LOG"
printf '%s' "$AP_REPLY"
FAKECURL
cat > "$ap_d/bin/gh" <<'FAKEGH'
#!/bin/sh
printf 'gh %s\n' "$*" >> "$AP_LOG"
for a in "$@"; do case "$a" in body=@*) { printf 'GHBODY: '; tr '\n' ' ' < "${a#body=@}"; echo; } >> "$AP_LOG" ;; esac; done
echo "https://github.com/maya/rooftop/issues/5#issuecomment-9"
FAKEGH
chmod +x "$ap_d/bin/curl" "$ap_d/bin/gh"
printf 'Two beds still need a watering plan.\n' > "$ap_d/note.md"
ap_run() {
  ( cd "$ap_d/repo" || exit 1
    PATH="$ap_d/bin:$PATH"; AP_LOG="$ap_d/log"; export AP_LOG AP_REPLY
    QUEUE_SERVICE_AUTH_LOADED=1
    service_sign_in() { if [ "$AP_SIGNED_IN" = yes ]; then sv_token=t; sv_id=77; return 0; fi; return 1; }
    git() { if [ "$*" = "remote get-url origin" ]; then echo "https://github.com/maya/rooftop.git"; else command git "$@"; fi; }
    . "$root/scripts/drive/note-post-lib.sh"
    note_post 5 "$ap_d/note.md" 2>"$ap_d/err"
  )
}
: > "$ap_d/log"
eq "from her checkout the service takes the note and the builder's own sign-in is not used" "https://github.com/maya/rooftop/issues/5 1 0" "$(AP_SIGNED_IN=yes AP_REPLY='{"issue":5}
201' ap_run) $(grep -c '/v1/repos/77/issue-note' "$ap_d/log") $(grep -c '^gh ' "$ap_d/log")"
eq "nothing is remembered while the service takes every note" "no" "$([ -f "$ap_d/repo/.git/sipnship-app-fallback" ] && echo yes || echo no)"
: > "$ap_d/log"
AP_SIGNED_IN=yes AP_REPLY='{"code":"note_refused"}
502' ap_run >/dev/null
eq "the service refuses: the builder's sign-in posts it, and the fallback is remembered" "1 yes" "$(grep -c '^gh api -X POST repos/{owner}/{repo}/issues/5/comments' "$ap_d/log") $([ -f "$ap_d/repo/.git/sipnship-app-fallback" ] && echo yes || echo no)"
: > "$ap_d/log"
AP_SIGNED_IN=yes AP_REPLY='{"issue":5}
201' ap_run >/dev/null
eq "the next note says in one line that the one before went out under her own sign-in" "1 no" "$(grep -c 'The earlier note that begins .*Two beds still need a watering plan' "$ap_d/log") $([ -f "$ap_d/repo/.git/sipnship-app-fallback" ] && echo yes || echo no)"
: > "$ap_d/log"
AP_SIGNED_IN=yes AP_REPLY='{"issue":5}
201' ap_run >/dev/null
eq "and the note after that does not say it again" "0" "$(grep -c 'The earlier note that begins' "$ap_d/log")"
: > "$ap_d/log"
AP_SIGNED_IN=no AP_REPLY='' ap_run >/dev/null
eq "a project the service never served leaves no fallback to say" "no" "$([ -f "$ap_d/repo/.git/sipnship-app-fallback" ] && echo yes || echo no)"
eq "the drive's own scripts post no note with the builder's own sign-in: the wake count, the stale question, the side fix, the claim notes" "0" "$(cd "$root/scripts/drive" && cat wake-check.sh stale-lib.sh fix-side.sh claim-stale.sh claim.sh | grep 'POST "repos/{owner}/{repo}/issues/[$a-z_]*/comments" -f' | grep -vc 'body=Claim: ')"
# A note that is only a hidden marker carries no orphan sentence (#4247): the line waits for the next visible note.
ap_m=$(mktemp -d); command git init -q "$ap_m/repo"
printf '%s\n' '<!-- sipnship:proposal -->' > "$ap_m/marker.md"
printf '%s\n' 'Two beds still need a watering plan.' > "$ap_m/visible.md"
eq "a hidden-marker note is posted as it is, and the line waits for the next visible note" "$ap_m/marker.md yes" "$(cd "$ap_m/repo" && . "$root/scripts/drive/app-post-lib.sh" && date +%s > "$(app_fallback_file)"; printf '%s %s' "$(app_note_file "$ap_m/marker.md")" "$([ -f "$(app_fallback_file)" ] && echo yes || echo no)")"
eq "the next visible note carries the line, naming the earlier note by its words" "1" "$(cd "$ap_m/repo" && . "$root/scripts/drive/app-post-lib.sh" && { date +%s; echo 'Proposed next round'; } > "$(app_fallback_file)"; grep -c 'The earlier note that begins "Proposed next round" was posted with your own sign-in' "$(app_note_file "$ap_m/visible.md")")"
# #3999: a note says the one before it fell back only when this note itself went through the app, and counts a run of them.
rm -f "$ap_d/repo/.git/sipnship-app-fallback"
: > "$ap_d/log"
AP_SIGNED_IN=yes AP_REPLY='{"code":"note_refused"}
502' ap_run >/dev/null
AP_SIGNED_IN=yes AP_REPLY='{"code":"note_refused"}
502' ap_run >/dev/null
eq "two notes in a row that the service refuses carry no line about an earlier note, even though both went out under her own sign-in" "0 2 2" "$(grep '^GHBODY' "$ap_d/log" | grep -c 'earlier note') $(grep -c '^GHBODY: Two beds' "$ap_d/log") $(grep -c '^gh api -X POST' "$ap_d/log")"
: > "$ap_d/log"
AP_SIGNED_IN=yes AP_REPLY='{"issue":5}
201' ap_run >/dev/null
eq "the third, taken by the service, says how many before it used her own sign-in" "1 no" "$(grep -c '2 earlier notes were posted with your own sign-in' "$ap_d/log") $([ -f "$ap_d/repo/.git/sipnship-app-fallback" ] && echo yes || echo no)"
