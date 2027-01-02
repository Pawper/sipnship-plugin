section 'a look never waits behind an agent'"'"'s work, and two looks never start the same issue (#2443)'
# Two looks at the same instant, against a stand-in for GitHub that answers slowly enough that both read
# the issue as free before either has posted: claim.sh gives it to the lowest claim, and the other stands down.
tl_dir=$(mktemp -d); mkdir -p "$tl_dir/bin"
cat > "$tl_dir/bin/gh" <<'GHEOF'
#!/bin/sh
[ "$1" = auth ] && exit 0
shift; method=GET; body=; url=
while [ $# -gt 0 ]; do case "$1" in -X) method=$2; shift ;; -f) body=${2#body=}; shift ;; -F) body=$(cat "${2#body=@}"); shift ;; repos/*) url=$1 ;; esac; shift; done
case "$method $url" in
  "GET repos/{owner}/{repo}/issues/"[0-9]*"/comments"*) out=$(cat "$FAKE/comments"); sleep 1; printf '%s\n' "$out" | sed '/^$/d' ;;
  "GET repos/{owner}/{repo}/issues/"[0-9]*) echo open ;;
  "GET repos/{owner}/{repo}/pulls?state=all"*|"GET repos/{owner}/{repo}/pulls"*) : ;;
  "POST repos/{owner}/{repo}/issues/"[0-9]*"/comments")
    # The number is this process's own id: two posts running at once are two live processes, so they never share one.
    # (A number counted from the file under a mkdir lock gave two simultaneous posts the same number on the Linux build
    # machine, where two mkdir of one name both succeeded: issue 4442.) The one-line append is a single write.
    n=$$; fl=$(printf '%s' "$body" | head -n 1)
    printf '%s\t%s\t%s\t\n' "$n" "$(date +%s)" "$fl" >> "$FAKE/comments"; echo "$n" ;;
  "PATCH repos/{owner}/{repo}/issues/comments/"*) id=${url##*/}; fl=$(printf '%s' "$body" | head -n 1); awk -F'\t' -v OFS='\t' -v id="$id" -v b="$fl" '$1 == id { $3 = b } { print }' "$FAKE/comments" > "$FAKE/c.$$"; mv "$FAKE/c.$$" "$FAKE/comments" ;;
esac
GHEOF
chmod +x "$tl_dir/bin/gh"; : > "$tl_dir/comments"
tl_look() { (cd "$tl_dir" && FAKE="$tl_dir" PATH="$tl_dir/bin:$PATH" sh "$root/scripts/drive/claim.sh" 411 claim "$1" > "$tl_dir/out-$1" 2>&1); }
tl_look look-a & tl_pa=$!
tl_look look-b & tl_pb=$!
wait "$tl_pa" "$tl_pb"
eq "two looks at once start the issue once: exactly one says claimed" "1" "$(cat "$tl_dir"/out-look-* | grep -c '^claimed ')"
eq "and the other is told it was claimed first, and starts nothing" "1" "$(cat "$tl_dir"/out-look-* | grep -c '^taken: another starter claimed it')"
eq "the stand-down is left on the issue as a released claim, so the winner is the only live one" "1 1" "$(grep -c "Claim: " "$tl_dir/comments") $(grep -c 'Claim released:' "$tl_dir/comments")"
tl_yml="$root/../.github/workflows/drive-wake.yml"
if [ -f "$tl_yml" ]; then
  eq "a comment the look would skip has a place in line of its own, so a burst of them never cancels a wake that will work (#3646)" "1 1" "$(grep -c "format('drive-look-skipped-{0}', github.run_id)" "$tl_yml") $(sed -n '/^  look:/,/^  drive:/p' "$tl_yml" | grep -c 'cancel-in-progress: false')"
  eq "the place-in-line test names the same comments the look's own condition does" "$(grep -o "startsWith(github.event.comment.body, '[^']*')" "$tl_yml" | sort -u | wc -l | tr -d ' ')" "$(grep -o "startsWith(github.event.comment.body, '[^']*')" "$tl_yml" | sort | uniq -c | awk '$1 == 2' | wc -l | tr -d ' ')"
  eq "the look and the work are two jobs, and the run itself has no place in line that would hold a look behind the work (#7388)" "1 2 0" "$(sed -n '/^  look:/,/^  drive:/p' "$tl_yml" | grep -c "&& 'drive-look' ||") $(grep -cE '^  (look|drive):' "$tl_yml") $(grep -c '^concurrency:' "$tl_yml")"
  # The value stands in a block of text. On one plain line its "Queue request: ..." (a colon, then a space) made
  # the whole file unreadable to GitHub, which then ran nothing from it: no wake at all, and a failed run on every push.
  eq "the place in line is written as a block of text, never a plain line holding a colon and a space" "1 0" "$(grep -c '^      group: >-$' "$tl_yml") $(grep -cE '^ *group: [^>|].*: ' "$tl_yml")"
  eq "the work starts only when the look says so, in a place in line of its own: one runs and one waits" "1 1 0" "$(grep -c "needs.look.outputs.start == 'yes'" "$tl_yml") $(sed -n '/^  drive:/,$p' "$tl_yml" | grep -c 'group: drive-work') $(sed -n '/^  drive:/,$p' "$tl_yml" | grep -c "'drive-look'")"
fi
eq "the skill says a look never waits and what ends an agent that outlives it" "1" "$(grep -c 'A look never waits behind an agent' "$root/skills/project-drive/SKILL.md")"
block_end
