section 'the runner watch posts its note as the app when connected'
# Maya's rooftop-garden app: one of her runners goes offline, and the watch says so on her audit issue (#5236).
rn_d=$(mktemp -d); mkdir -p "$rn_d/bin" "$rn_d/repo/scripts/ci" "$rn_d/home"
# Copied without the watchdog, so the whole watch runs here and ends nothing on this machine.
for rn_f in runner-watch.sh run-lib.sh pool-lib.sh machine-offline-lib.sh log-post-lib.sh service-auth.sh; do
  cp "$root/templates/scripts/ci/$rn_f" "$rn_d/repo/scripts/ci/$rn_f"
done
cat > "$rn_d/bin/curl" <<'FAKECURL'
#!/bin/sh
cat > /dev/null
printf 'curl %s\n' "$*" >> "$RN_LOG"
printf '%s' "$RN_REPLY"
FAKECURL
cat > "$rn_d/bin/gh" <<'FAKEGH'
#!/bin/sh
printf 'gh %s\n' "$*" >> "$RN_LOG"
case "$*" in
  "repo view"*) echo maya/rooftop ;;
  *actions/runners*) printf 'garden-1\toffline\tfalse\tself-hosted,windows\ngarden-2\tonline\tfalse\tself-hosted,windows\n' ;;
  *issues\?labels=audit*) echo 5 ;;
  */comments*) echo "https://github.com/maya/rooftop/issues/5#issuecomment-9" ;;
esac
FAKEGH
printf '#!/bin/sh\necho https://github.com/maya/rooftop.git\n' > "$rn_d/bin/git"
chmod +x "$rn_d/bin/curl" "$rn_d/bin/gh" "$rn_d/bin/git"
rn_run() {  # TOKEN: the connected machine's, or empty; prints what the watch said. Each run starts with no memory.
  : > "$rn_d/log"
  ( cd "$rn_d/repo" || exit 1
    unset ACTIONS_ID_TOKEN_REQUEST_URL ACTIONS_ID_TOKEN_REQUEST_TOKEN QUEUE_SERVICE_AUTH_LOADED
    rn_home=$(mktemp -d "$rn_d/home/run.XXXXXX")
    PATH="$rn_d/bin:$PATH" WINDIR= HOME="$rn_home" SIPNSHIP_HOME="$rn_home" SIPNSHIP_REPO_TOKEN="$1" SIPNSHIP_REPO_ID=77 \
      RN_LOG="$rn_d/log" RN_REPLY="$RN_REPLY" sh scripts/ci/runner-watch.sh 2>&1 )
}
RN_REPLY='{"issue":5}
201'
rn_said=$(rn_run garden-token)
eq "connected: the watch finds the runner offline" "1" "$(printf '%s\n' "$rn_said" | grep -c 'garden-1 is offline')"
eq "connected: the note goes to the service once, as the audit's line" "1" "$(grep -c '"kind":"audit".*/v1/repos/77/log-comment' "$rn_d/log")"
eq "connected: no comment is made with gh" "0" "$(grep -c '^gh .*/comments' "$rn_d/log")"
rn_run '' >/dev/null
eq "not connected: the note is posted on the audit issue with the builder's sign-in, as before" "0 1" "$(grep -c '^curl ' "$rn_d/log") $(grep -c '^gh api -X POST repos/{owner}/{repo}/issues/5/comments -F body=@' "$rn_d/log")"
RN_REPLY='{"code":"comment_refused"}
500'
rn_said=$(rn_run garden-token)
eq "the service refuses: the note is not lost, and the watch says so" "1 1" "$(grep -c '^gh api -X POST repos/{owner}/{repo}/issues/5/comments' "$rn_d/log") $(printf '%s\n' "$rn_said" | grep -c 'The service did not take the log line')"
# Two of her projects share one computer: each watch keeps its own runners' names (#5724).
cat > "$rn_d/bin/powershell" <<'FAKEPS'
#!/bin/sh
case "$*" in
  *actions.runner.maya-rooftop.*) printf 'garden-1\ngarden-2\n' ;;
  *actions.runner.maya-seeds.*) printf 'seed-1\n' ;;
esac
FAKEPS
chmod +x "$rn_d/bin/powershell"
mkdir -p "$rn_d/shared"
for rn_p in rooftop seeds; do
  printf '#!/bin/sh\ncase "$*" in "repo view"*) echo maya/%s ;; esac\n' "$rn_p" > "$rn_d/bin/gh"
  ( cd "$rn_d/repo" && PATH="$rn_d/bin:$PATH" WINDIR=x HOME="$rn_d/shared" SIPNSHIP_HOME="$rn_d/shared" SIPNSHIP_REPO_TOKEN= RN_LOG="$rn_d/log" sh scripts/ci/runner-watch.sh >/dev/null 2>&1 )
done
eq "two projects on one computer: each keeps only its own runners' names" "garden-1 garden-2 |seed-1 " "$(tr '\n' ' ' < "$rn_d/shared/runner-watch/maya-rooftop.names.tsv")|$(tr '\n' ' ' < "$rn_d/shared/runner-watch/maya-seeds.names.tsv")"
mv "$rn_d" "$rn_d.done" 2>/dev/null || true
