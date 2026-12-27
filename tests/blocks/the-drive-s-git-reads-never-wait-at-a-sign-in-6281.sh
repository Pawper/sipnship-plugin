section 'the reads of the remote in a look never wait at a sign-in question (drive, #6281)'
# A git with no saved sign-in asks at the terminal. Run in the background under a time limit, that stops the whole
# group, the limit with it, so the look never ends. Each read of the remote must tell git not to ask.
gq_d=$(mktemp -d); mkdir -p "$gq_d/bin"
cat > "$gq_d/bin/git" <<'FAKE'
#!/bin/sh
case "$1" in
  remote) echo https://example.invalid/maya/rooftop.git ;;
  fetch|ls-remote) echo "$1 ${GIT_TERMINAL_PROMPT:-asks} ${GCM_INTERACTIVE:-asks}" >> "$GQ_LOG"; exit 128 ;;
  rev-parse) echo 1111111111111111111111111111111111111111 ;;
  rev-list) echo 0 ;;
esac
exit 0
FAKE
chmod +x "$gq_d/bin/git"
gq_run() { ( : > "$gq_d/log"; unset GIT_TERMINAL_PROMPT GCM_INTERACTIVE RELEASE_REF; PATH=$gq_d/bin:$PATH; GQ_LOG=$gq_d/log; export PATH GQ_LOG; "$@" >/dev/null 2>&1; cat "$gq_d/log" ); }
. "$root/scripts/drive/release-lib.sh"; . "$root/scripts/drive/checkout-lib.sh"
eq "the release's fetch of main does not ask" "fetch 0 never" "$(gq_run release_ref)"
eq "the checkout's look for newer work does not ask" "fetch 0 never" "$(gq_run checkout_behind_main)"
. "$root/scripts/drive/deploy-goal-lib.sh"
mkdir -p "$gq_d/repo/.claude" "$gq_d/repo/scripts/ci"; printf '{"path": "runner"}\n' > "$gq_d/repo/.claude/deploy.json"
printf 'json_string() { echo runner; }\njson_words() { :; }\n' > "$gq_d/repo/scripts/ci/deploy-lib.sh"
printf '#!/bin/sh\n' > "$gq_d/bin/gh"; chmod +x "$gq_d/bin/gh"
gq_deploy() { cd "$gq_d/repo" && RELEASE_REF=origin/main deploy_proposal; }
gq_deploy_run() { ( : > "$gq_d/log"; unset GIT_TERMINAL_PROMPT GCM_INTERACTIVE; PATH=$gq_d/bin:$PATH; GQ_LOG=$gq_d/log; export PATH GQ_LOG; gq_deploy >/dev/null 2>&1; cat "$gq_d/log" ); }
eq "the read of what is live does not ask" "ls-remote 0 never" "$(gq_deploy_run)"
rm -rf "$gq_d"
