# Where the project is connected to the service, pr-open.sh asks it to open the pull request, so the builder is not its
# author (#5238); where the service cannot, the builder's own sign-in opens it, says so and counts it, as issue-open.sh
# does for an issue; where the project is not connected, nothing changes. Labels and the hold go on either way. Every
# outside step is a stand-in on the path (gh, curl): nothing real is ever opened.
section 'a connected project opens its pull request as the app'
po=$(mktemp -d "${TMPDIR:-/tmp}/po-XXXXXX")
mkdir -p "$po/bin" "$po/home" "$po/work/scripts/ci"
cp "$root/templates/scripts/pr-open.sh" "$root/templates/scripts/pr-lib.sh" "$po/work/scripts/"
cp "$root/templates/scripts/ci/service-auth.sh" "$po/work/scripts/ci/"
printf 'note_post() { echo "$2" >> "$PO_DIR/notes"; }\n' > "$po/work/scripts/ci/note-post-lib.sh"
git init -q --bare "$po/remote.git"
git init -q "$po/work"
git -C "$po/work" -c user.name=t -c user.email=t@example.test commit -q --allow-empty -m start
git -C "$po/work" remote add origin "$po/remote.git"
git -C "$po/work" push -q origin HEAD:refs/heads/water-beds 2>/dev/null
# The stand-in gh: the Nth look for an open pull request answers list-N (none when there is no such file).
cat > "$po/bin/gh" <<'EOF'
#!/bin/sh
case "$*" in
  *"pulls?head="*) n=$(cat "$PO_DIR/looks" 2>/dev/null || echo 0); n=$((n + 1)); echo "$n" > "$PO_DIR/looks"
    cat "$PO_DIR/list-$n" 2>/dev/null; exit 0 ;;
  *"/labels"*) for a in "$@"; do case "$a" in 'labels[]='*) echo "${a#*=}" >> "$PO_DIR/labels" ;; esac; done; exit 0 ;;
  *"-X POST"*/pulls\ *) for a in "$@"; do case "$a" in body=@*) cp "${a#body=@}" "$PO_DIR/own-body" ;; esac; done
    if [ -f "$PO_DIR/already" ]; then echo 'A pull request already exists for maya:water-beds.'; exit 1; fi
    printf '7\thttps://example/7\n'; exit 0 ;;
esac
exit 0
EOF
# The stand-in curl answers each call with the next status in PO_DIR/answers (the last one repeated); "28" is a timeout.
cat > "$po/bin/curl" <<'EOF'
#!/bin/sh
cat > /dev/null 2>&1 || true
n=$(cat "$PO_DIR/calls" 2>/dev/null || echo 0); n=$((n + 1)); echo "$n" > "$PO_DIR/calls"
for a in "$@"; do case "$a" in @-) ;; @*) cp "${a#@}" "$PO_DIR/sent" ;; http*) echo "$a" > "$PO_DIR/url" ;; esac; done
a=$(sed -n "${n}p" "$PO_DIR/answers"); [ -n "$a" ] || a=$(tail -n 1 "$PO_DIR/answers")
case "$a" in
  28) printf '\n000'; exit 28 ;;
  201) printf '{"number":61,"url":"https://github.com/maya/rooftop-garden/pull/61"}\n201' ;;
  *) printf '{"say":"nope"}\n%s' "$a" ;;
esac
exit 0
EOF
chmod +x "$po/bin/gh" "$po/bin/curl"
printf 'Water the beds twice a day.\n\nCloses #12\n\nQueue: hold\n' > "$po/body.md"
po_clear() { rm -f "$po"/calls "$po"/looks "$po"/list-* "$po"/labels "$po"/notes "$po"/own-body "$po"/sent "$po"/url "$po"/already "$po"/fallbacks.log; }
# po_run TOKEN ANSWER...: opens one pull request, connected when TOKEN is not empty.
po_run() {
  po_token=$1; shift
  printf '%s\n' "$@" > "$po/answers"
  ( cd "$po/work" && PO_DIR=$po PATH="$po/bin:$PATH" SIPNSHIP_REPO_TOKEN=$po_token SIPNSHIP_REPO_ID=7 SIPNSHIP_HOME="$po/home" ACTIONS_ID_TOKEN_REQUEST_URL= SIPNSHIP_URL=https://service.example.test SIPNSHIP_SETTLE=0 SIPNSHIP_FALLBACK_LOG="$po/fallbacks.log" SIPNSHIP_AGENT="the build agent" PR_LABELS=ci:full sh scripts/pr-open.sh "Water the beds twice" "$po/body.md" main water-beds 2>&1 ) | tr '\n' ' ' | sed 's/ $//'
}
po_labels() { cat "$po/labels" 2>/dev/null | tr '\n' ' ' | sed 's/ $//'; }
po_state() { echo "$(cat "$po/calls" 2>/dev/null || echo 0) calls | $([ -f "$po/own-body" ] && echo 'own sign-in' || echo 'no own call') | labels: $(po_labels) | log: $(cut -f2,3 "$po/fallbacks.log" 2>/dev/null | tr '\t\n' ': ' | sed 's/ *$//')"; }
po_held='Its body says Queue: hold, so queue:hold is on it and the queue will not land it unread.'

po_clear; po_out=$(po_run sns_repo_test 201)
eq "a connected project's pull request is opened by the service, labelled and held" "$po_held Opened pull request #61: https://github.com/maya/rooftop-garden/pull/61 | 1 calls | no own call | labels: ci:full queue:hold | log: " "$po_out | $(po_state)"
eq "the service is asked for a pull request with its title, branches, body and agent" 'https://service.example.test/v1/repos/7/thing-open pull|Water the beds twice|main|water-beds|the build agent|yes|yes' "$(cat "$po/url") $(node -e 'const j = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8")); console.log([j.kind, j.title, j.base, j.head, j.agent, j.body.includes("Closes #12") ? "yes" : "no", j.key ? "yes" : "no"].join("|"))' "$po/sent")"
eq "the hold is recorded on it" "61" "$(cat "$po/notes")"

po_clear; po_out=$(po_run sns_repo_test 503)
eq "a service that will not open it: the builder's sign-in does, saying why, counted, still labelled and held" "The service could not open this pull request (it answered 503: nope), so it is opened with your own sign-in instead. $po_held Opened pull request #7: https://example/7 | 3 calls | own sign-in | labels: ci:full queue:hold | log: pull:busy" "$po_out | $(po_state)"
eq "the pull request opened with the builder's sign-in says so at its foot" "An agent wrote this. It was posted with your sign-in because SipNShip could not post it." "$(tail -n 1 "$po/own-body")"

po_clear; po_out=$(po_run '' 201)
eq "a project that is not connected is unchanged" "$po_held Opened pull request #7: https://example/7 | 0 calls | own sign-in | labels: ci:full queue:hold | log: " "$po_out | $(po_state)"
eq "and its body is sent as written" "same" "$(cmp -s "$po/body.md" "$po/own-body" && echo same || echo changed)"

po_clear; printf '5\thttps://example/5\n' > "$po/list-1"; po_out=$(po_run sns_repo_test 201)
eq "one already open is named and nothing more is asked" "A pull request for water-beds already exists: #5 https://example/5 | 0 calls | no own call | labels:  | log: " "$po_out | $(po_state)"

po_clear; printf '62\thttps://example/62\n' > "$po/list-3"; po_out=$(po_run sns_repo_test 28)
eq "one the service opened late is found by the second look and not opened again" "$po_held Opened pull request #62: https://example/62 | 3 calls | no own call | labels: ci:full queue:hold | log: " "$po_out | $(po_state)"

po_clear; : > "$po/already"; printf '63\thttps://example/63\n' > "$po/list-3"; po_out=$(po_run sns_repo_test 422)
eq "one opened later still is taken when the builder's call finds it, labelled and held, not counted" "labels: ci:full queue:hold | log: " "$(po_state | sed 's/.*| labels:/labels:/')"
eq "and it is named as opened" "yes" "$(case "$po_out" in *"Opened pull request #63: https://example/63"*) echo yes ;; *) echo "$po_out" ;; esac)"
rm -rf "$po"
