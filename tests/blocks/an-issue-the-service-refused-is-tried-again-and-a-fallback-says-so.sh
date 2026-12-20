# An issue an agent writes is meant to be posted as the app. When the service refuses it, the reason decides what happens (#4915):
# a timeout, a rate limit, a sign-in gap and a service briefly down are tried again (bounded at three calls, the same key) before
# any fallback; a body too long, or an answer nobody can pass by waiting, is filed at once. An issue filed with the builder's own
# sign-in says so in plain words under its Touches line, and each fallback is counted by its reason in the fallback log, which
# the session brief reads. Every outside step is a stand-in on the path (gh, curl): nothing real is ever filed.
section 'an issue the service refused is tried again and a fallback says so'
rf_dir=$(mktemp -d "${TMPDIR:-/tmp}/rf-XXXXXX")
mkdir -p "$rf_dir/bin"
cat > "$rf_dir/bin/gh" <<'EOF'
#!/bin/sh
case "$*" in
  *labels?per_page*) printf 'bug\nstate: ready\n'; exit 0 ;;
  *state=all*) echo '[]'; exit 0 ;;
  *"-X POST"*) for a in "$@"; do case "$a" in body=@*) cp "${a#body=@}" "$RF_DIR/posted-body" ;; esac; done
    echo created >> "$RF_DIR/created"; printf '7\thttps://example/7\n'; exit 0 ;;
esac
exit 0
EOF
# The stand-in curl answers each call with the next status in RF_DIR/answers (one per line, the last one repeated); "28" is a timeout.
cat > "$rf_dir/bin/curl" <<'EOF'
#!/bin/sh
cat > /dev/null 2>&1 || true
n=$(cat "$RF_DIR/calls" 2>/dev/null || echo 0); n=$((n + 1)); echo "$n" > "$RF_DIR/calls"
a=$(sed -n "${n}p" "$RF_DIR/answers"); [ -n "$a" ] || a=$(tail -n 1 "$RF_DIR/answers")
case "$a" in
  28) printf '\n000'; exit 28 ;;
  201) printf '{"number":61,"url":"https://github.com/maya/rooftop-garden/issues/61"}\n201' ;;
  *) printf '{"say":"nope"}\n%s' "$a" ;;
esac
exit 0
EOF
chmod +x "$rf_dir/bin/gh" "$rf_dir/bin/curl"
printf 'Touches: scripts/issue-open.sh\nThe herb bed needs water.\n' > "$rf_dir/body.md"
# rf_run ANSWER...: files one issue, the service answering with each ANSWER in turn.
rf_run() {
  rm -f "$rf_dir/calls" "$rf_dir/created" "$rf_dir/posted-body" "$rf_dir/fallbacks.log"
  printf '%s\n' "$@" > "$rf_dir/answers"
  RF_DIR=$rf_dir PATH="$rf_dir/bin:$PATH" SIPNSHIP_REPO_TOKEN=sns_repo_test SIPNSHIP_REPO_ID=7 SIPNSHIP_SETTLE=0 SIPNSHIP_FALLBACK_LOG="$rf_dir/fallbacks.log" SIPNSHIP_AGENT="the build agent" sh "$root/templates/scripts/issue-open.sh" "Water the herb bed" "$rf_dir/body.md" state:ready 2>&1 | tr '\n' ' ' | sed 's/ $//'
}
rf_state() { echo "$(cat "$rf_dir/calls") calls | $([ -f "$rf_dir/created" ] && echo created || echo 'not created') | log: $(cut -f2,3 "$rf_dir/fallbacks.log" 2>/dev/null | tr '\t\n' ': ' | sed 's/ *$//')"; }

rf_out=$(rf_run 429 201)
eq "a rate limit is asked again and the issue the service opens is taken, nothing counted" "Filed issue #61: https://github.com/maya/rooftop-garden/issues/61 | 2 calls | not created | log: " "$rf_out | $(rf_state)"
rf_out=$(rf_run 401 201)
eq "a sign-in gap is asked again" "Filed issue #61: https://github.com/maya/rooftop-garden/issues/61 | 2 calls | not created | log: " "$rf_out | $(rf_state)"
rf_out=$(rf_run 503 503 201)
eq "a service briefly down is asked up to three times" "Filed issue #61: https://github.com/maya/rooftop-garden/issues/61 | 3 calls | not created | log: " "$rf_out | $(rf_state)"
rf_out=$(rf_run 28 28 28)
eq "a timeout on every try falls back after three calls, saying why, and counts it as a timeout" "The service could not open this issue (it did not answer in time), so it is filed with your own sign-in instead. Filed issue #7: https://example/7 | 3 calls | created | log: issue:timeout" "$rf_out | $(rf_state)"
rf_out=$(rf_run 429)
eq "a rate limit that never lifts falls back after three calls and is counted as a rate limit" "3 calls | created | log: issue:rate-limit" "$(rf_state)"
rf_out=$(rf_run 401)
eq "signed out on every try is counted as signed out" "3 calls | created | log: issue:signed-out" "$(rf_state)"
rf_out=$(rf_run 413)
eq "a body too long is not asked again: filed at once, counted as too long" "1 calls | created | log: issue:too-long" "$(rf_state)"
rf_out=$(rf_run 422)
eq "an answer waiting cannot change is filed at once, counted as other" "1 calls | created | log: issue:other" "$(rf_state)"
# What the builder reads: the line sits under the Touches line, which stays first for the plan.
eq "the issue filed with the builder's sign-in opens with its Touches line, then says an agent wrote it" "Touches: scripts/issue-open.sh |  | An agent wrote this. It was posted with your sign-in because SipNShip could not post it. |  | The herb bed needs water." "$(sed -n '1,5p' "$rf_dir/posted-body" | tr '\n' '|' | sed 's/|/ | /g; s/ | $//')"
# The service taking it leaves no line and no count.
rf_out=$(rf_run 201)
eq "an issue the service opens carries no line and counts nothing" "1 calls | not created | log: " "$(rf_state)"

# The reasons themselves, one for each.
. "$root/templates/scripts/ci/service-auth.sh"
eq "the reasons, one word each" "timeout unreachable signed-out signed-out rate-limit too-long busy other" "$(service_reason 28 ''; ) $(service_reason 7 000) $(service_reason 0 401) $(service_reason 0 403) $(service_reason 0 429) $(service_reason 0 413) $(service_reason 0 503) $(service_reason 0 422)"
eq "only a reason a second try can pass is tried again" "yes yes yes yes yes no no" "$(for c in '28 ' '0 429' '0 401' '0 503' '7 000' '0 413' '0 422'; do service_retryable $c && printf 'yes ' || printf 'no '; done | sed 's/ $//')"

# The claim comment is tried again the same way, and a fallback is counted.
cp_work=$(mktemp -d "${TMPDIR:-/tmp}/rfc-XXXXXX")
mkdir -p "$cp_work/scripts/ci"; cp "$root/templates/scripts/ci/service-auth.sh" "$cp_work/scripts/ci/service-auth.sh"
printf 'Claimed by the build agent.\n' > "$cp_work/claim.md"
rf_claim() {
  rm -f "$rf_dir/calls" "$rf_dir/fallbacks.log"; printf '%s\n' "$@" > "$rf_dir/answers"
  ( cd "$cp_work" && RF_DIR=$rf_dir PATH="$rf_dir/bin:$PATH" SIPNSHIP_REPO_TOKEN=sns_repo_test SIPNSHIP_REPO_ID=7 SIPNSHIP_SETTLE=0 SIPNSHIP_FALLBACK_LOG="$rf_dir/fallbacks.log" sh -c '. "$1/scripts/drive/claim-post-lib.sh"; cp_via_service 12 claim.md; echo "rc=$? id=$cp_id"' sh "$root" 2>/dev/null | tail -n 1 )
}
rf_out=$(rf_claim 429 201)
eq "a claim comment refused for a rate limit is asked again" "2 calls" "$(cat "$rf_dir/calls") calls"
rf_out=$(rf_claim 503)
eq "a claim comment the service never takes is tried three times and counted by its reason" "3 calls | claim:busy" "$(cat "$rf_dir/calls") calls | $(cut -f2,3 "$rf_dir/fallbacks.log" | tr '\t' ':')"
rm -rf "$rf_dir" "$cp_work"
