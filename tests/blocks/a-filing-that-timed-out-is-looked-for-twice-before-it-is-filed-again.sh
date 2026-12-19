# An issue filed through the service can be opened by it after the call was given up on (the service answered late, or its list
# trailed): "no answer in time" does not mean "not filed". After a timeout the script looks for an open issue with exactly the same title
# made in the last few minutes, twice (SIPNSHIP_SETTLE seconds after the timeout, and twice that later), and prints that one as filed;
# it files with the builder's own sign-in only when neither look finds one. The same title filed long ago, a pull request with that
# title, and another title are not it. Every outside step is a stand-in on the path (gh, curl): nothing real is ever filed.
# pr-open.sh has no service road, so it has no fallback to double; the notes posted through the service are a separate issue.
section 'a filing that timed out is looked for twice before it is filed again'
tf_dir=$(mktemp -d "${TMPDIR:-/tmp}/tf-XXXXXX")
mkdir -p "$tf_dir/bin"
# The stand-in gh: the project's labels, a list of issues read from list-N.json on the Nth look (empty when there is none), and a create
# that writes "created" in a file. It never reaches GitHub.
cat > "$tf_dir/bin/gh" <<'EOF'
#!/bin/sh
case "$*" in
  *labels?per_page*) printf 'bug\nstate: ready\n'; exit 0 ;;
  *state=all*) n=$(cat "$TF_DIR/looks" 2>/dev/null || echo 0); n=$((n + 1)); echo "$n" > "$TF_DIR/looks"
    if [ -f "$TF_DIR/list-$n.json" ]; then cat "$TF_DIR/list-$n.json"; else echo '[]'; fi; exit 0 ;;
  *"-X POST"*) echo created >> "$TF_DIR/created"; printf '7\thttps://example/7\n'; exit 0 ;;
esac
exit 0
EOF
printf '#!/bin/sh\ncat > /dev/null 2>&1 || true\nprintf "\\n000"\nexit 28\n' > "$tf_dir/bin/curl"
chmod +x "$tf_dir/bin/gh" "$tf_dir/bin/curl"
printf 'Touches: scripts/issue-open.sh\nbody\n' > "$tf_dir/body.md"
# tf_list N TITLE AGE_SECONDS [pull]: writes list-N.json with one issue of that title made AGE_SECONDS ago.
tf_list() { TF_DIR=$tf_dir node -e 'const [n, title, age, pull] = process.argv.slice(1); const i = { number: 4728, title, html_url: "https://github.com/maya/rooftop-garden/issues/4728", created_at: new Date(Date.now() - Number(age) * 1000).toISOString() }; if (pull) i.pull_request = {}; require("fs").writeFileSync(process.env.TF_DIR + "/list-" + n + ".json", JSON.stringify([i]));' "$@"; }
tf_run() { rm -f "$tf_dir/looks" "$tf_dir/created"; TF_DIR=$tf_dir PATH="$tf_dir/bin:$PATH" SIPNSHIP_REPO_TOKEN=sns_repo_test SIPNSHIP_REPO_ID=7 SIPNSHIP_SETTLE=0 SIPNSHIP_AGENT="the build agent" sh "$root/templates/scripts/issue-open.sh" "Water the herb bed" "$tf_dir/body.md" state:ready 2>&1 | tr '\n' ' ' | sed 's/ $//'; }
tf_made() { [ -f "$tf_dir/created" ] && echo created || echo "not created"; }
tf_clear() { rm -f "$tf_dir"/list-*.json; }

# Opened by the service, answered late: the first look is too early, the second finds it.
tf_clear; tf_list 2 "Water the herb bed" 6
tf_out=$(tf_run)
eq "an issue the service opened late is found by the second look, and not filed again" "Filed issue #4728: https://github.com/maya/rooftop-garden/issues/4728 | not created | 2 looks" "$tf_out | $(tf_made) | $(cat "$tf_dir/looks") looks"
# Found at once: one look is enough.
tf_clear; tf_list 1 "Water the herb bed" 6
tf_out=$(tf_run)
eq "one found at once is taken, with no second look" "Filed issue #4728: https://github.com/maya/rooftop-garden/issues/4728 | not created | 1 looks" "$tf_out | $(tf_made) | $(cat "$tf_dir/looks") looks"
# Never opened: both looks find nothing and the issue is filed with the builder's own sign-in, saying why.
tf_clear
tf_out=$(tf_run)
eq "an issue the service never opened is filed with the builder's sign-in after both looks, and says why" "The service could not open this issue (it did not answer in time), so it is filed with your own sign-in instead. Filed issue #7: https://example/7 | created | 2 looks" "$tf_out | $(tf_made) | $(cat "$tf_dir/looks") looks"
# The same title filed long ago is not it: a new one is filed.
tf_clear; tf_list 1 "Water the herb bed" 7200; tf_list 2 "Water the herb bed" 7200
tf_out=$(tf_run)
eq "the same title filed long ago is not taken: a new issue is filed" "created" "$(tf_made)"
# A pull request with the same title, and another title, are not it.
tf_clear; tf_list 1 "Water the herb bed" 6 pull; tf_list 2 "Water the herb bed" 6 pull
tf_out=$(tf_run)
eq "a pull request with the same title is not taken" "created" "$(tf_made)"
tf_clear; tf_list 1 "Water the rose bed" 6; tf_list 2 "Water the rose bed" 6
tf_out=$(tf_run)
eq "another title is not taken" "created" "$(tf_made)"
# An answer that is not a list at all finds nothing and the issue is filed, never a crash.
printf 'not json at all' > "$tf_dir/list-1.json"; printf 'not json at all' > "$tf_dir/list-2.json"
tf_out=$(tf_run)
eq "a list that cannot be read finds nothing: the issue is filed" "created" "$(tf_made)"
# A service that answered 201 is never looked for: no look at all.
printf '#!/bin/sh\ncat > /dev/null 2>&1 || true\nprintf "{\\"number\\":55,\\"url\\":\\"https://github.com/maya/rooftop-garden/issues/55\\"}\\n201"\n' > "$tf_dir/bin/curl"
tf_clear
tf_out=$(tf_run)
eq "an issue the service opened and answered is not looked for" "Filed issue #55: https://github.com/maya/rooftop-garden/issues/55 | not created | no looks" "$tf_out | $(tf_made) | $(cat "$tf_dir/looks" 2>/dev/null || echo no) looks"
# A slow answer is asked again with the same key (#4794): the first call times out, the repeat is answered with the number the service
# already made, and nothing is filed with the builder's own sign-in. Both calls carry the same key.
cat > "$tf_dir/bin/curl" <<'EOS'
#!/bin/sh
cat "$@" > /dev/null 2>&1 || true
n=$(cat "$TF_DIR/calls" 2>/dev/null || echo 0); n=$((n + 1)); echo "$n" > "$TF_DIR/calls"
for a in "$@"; do case "$a" in '{'*) printf '%s\n' "$a" | sed -n 's/.*"key":"\([^"]*\)".*/\1/p' >> "$TF_DIR/keys" ;; esac; done
if [ "$n" = 1 ]; then printf "\n000"; exit 28; fi
printf '{"number":56,"url":"https://github.com/maya/rooftop-garden/issues/56"}\n200'
EOS
chmod +x "$tf_dir/bin/curl"
tf_clear; rm -f "$tf_dir/calls" "$tf_dir/keys"
tf_out=$(tf_run)
eq "a slow answer is asked again with the same key and the issue the service made is taken" "Filed issue #56: https://github.com/maya/rooftop-garden/issues/56 | not created | no looks | 2 calls | 1 key" "$tf_out | $(tf_made) | $(cat "$tf_dir/looks" 2>/dev/null || echo no) looks | $(cat "$tf_dir/calls") calls | $(sort -u "$tf_dir/keys" | grep -c .) key"
