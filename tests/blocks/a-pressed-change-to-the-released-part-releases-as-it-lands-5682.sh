section 'a change pressed Start this next to the released part is released by the batch that carries it (#5682)'
# Everything this block defines, sources or makes lives in a subshell: eq there only writes what it would say.
pr_res=$(mktemp); (
pr_c=0; eq() { pr_c=$((pr_c + 1)); printf 'EQ\037%s\037%s\037%s\n' "$1" "$(printf '%s' "$2" | tr '\n' '\036')" "$(printf '%s' "$3" | tr '\n' '\036')"; }
nt="$root/templates/scripts/ci"
. "$nt/batch-lib.sh"; . "$nt/queue/pressed-release.sh"
pr_t=$(printf '\t')
# The drive issue's lines: who asked for which issue, and which press was cancelled.
pr_lines=$(printf '%s\n' "maya${pr_t}Queue request: start-next #12 by maya" "app[bot]${pr_t}Queue request: start-next #15 by maya: the frost is coming" \
  "sam${pr_t}Queue request: start-next #13 by maya" "maya${pr_t}Queue request: start-next #14 by maya" "app[bot]${pr_t}Queue answer: start-next #14: cancelled" \
  "app[bot]${pr_t}Queue answer: start-next #12: started-next")
eq "a press stands until it is cancelled, answered or not; one in another person's name never counts" "12 15" "$(pressed_from_comments "$pr_lines" | sort -n | tr '\n' ' ' | sed 's/ $//')"
eq "no comments, no presses" "" "$(pressed_from_comments '')"

pr_dir=$(mktemp -d); pr_g() { git -C "$pr_dir" -c user.name=t -c user.email=t@t "$@"; }; gitb() { git "$@"; }
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
git init -q -b main "$pr_dir"; mkdir -p "$pr_dir/plugin" "$pr_dir/.github/workflows" "$pr_dir/.claude" "$pr_dir/.scratch"
printf 'on:\n  push:\n    tags: ["plugin-v*"]\n' > "$pr_dir/.github/workflows/release.yml"
printf '{\n  "name": "garden",\n  "version": "0.4.7"\n}\n' > "$pr_dir/plugin/package.json"
pr_g add -A; pr_g commit -q -m main; pr_g branch was
cd "$pr_dir" || exit 1
flaky_dir="$pr_dir/.scratch"; say() { printf '%s\n' "$*" >> "$pr_dir/.scratch/said"; }
QUEUE_DRIVE_ISSUE=1
PR_FILES=plugin/watering.sh; PR_BODY='Closes #12'
gh() {
  case "$*" in
    *issues/1/comments*) printf '%s\n' "$pr_lines" ;;
    */files*) printf '%s\n' "$PR_FILES" ;;
    *'.body'*) printf '%s\n' "$PR_BODY" ;;
    *) return 1 ;;
  esac
}
eq "a pressed change to the released part owes a release" "7" "$(pressed_release_owed 7)"
PR_BODY='Closes #99'; eq "a change nobody pressed owes none" "no" "$(pressed_release_owed 7 >/dev/null && echo yes || echo no)"
PR_BODY='Closes #12'; PR_FILES=web/page.ts; eq "a pressed change outside the released part owes none" "no" "$(pressed_release_owed 7 >/dev/null && echo yes || echo no)"
PR_FILES=plugin/watering.sh
printf '{ "releaseOn": "ask" }\n' > .claude/deploy.json
eq "releases left to a person are never made by the queue" "no" "$(pressed_release_owed 7 >/dev/null && echo yes || echo no)"
rm -f .claude/deploy.json

pressed_release_bump "$pr_dir" was 7
eq "the batch moves the version one past main's" "0.4.8" "$(package_version "$(cat plugin/package.json)")"
eq "and commits it, leaving nothing uncommitted" "Release the plugin as 0.4.8|" "$(git log -1 --format=%s)|$(git status --porcelain -- plugin)"
eq "saying which press made it" "release: #7 was pressed Start this next, so this batch releases 0.4.8; it goes out when the batch lands." "$(cat .scratch/said)"
pressed_release_bump "$pr_dir" was 7
eq "a batch that already moved the version is left as it is" "0.4.8 1" "$(package_version "$(cat plugin/package.json)") $(git rev-list --count was..HEAD)"
eq "the lone pressed change is sent into a batch, and the batch loads and calls it" "1 1 1 1" "$(grep -c 'pressed_release_owed "$2"' "$nt/queue/lone.sh") $(grep -c 'pressed_release_owed "' "$nt/queue/batch.sh") $(grep -c 'pressed_release_bump "' "$nt/queue/batch.sh") $(grep -c 'queue/pressed-release.sh" ]' "$nt/merge-queue.sh")"
eq "the repository's scripts and the templates' are the same files" "" "$(for f in queue/pressed-release.sh queue/batch.sh queue/lone.sh merge-queue.sh; do cmp -s "$nt/$f" "$root/../scripts/ci/$f" || echo "$f differs"; done)"
cd /; rm -rf "$pr_dir"; printf 'END\037%s\n' "$pr_c"
) > "$pr_res" 2>/dev/null
pr_us=$(printf '\037'); pr_rs=$(printf '\036')
grep '^EQ' "$pr_res" | while IFS="$pr_us" read -r pr_k pr_n pr_e pr_a; do printf '%s\n' "$pr_n$pr_us$pr_e$pr_us$pr_a"; done > "$pr_res.lines"
while IFS="$pr_us" read -r pr_n pr_e pr_a; do eq "$pr_n" "$(printf '%s' "$pr_e" | tr "$pr_rs" '\n')" "$(printf '%s' "$pr_a" | tr "$pr_rs" '\n')"; done < "$pr_res.lines"
pr_end=$(sed -n "s/^END.//p" "$pr_res"); pr_said=$(grep -c "^EQ" "$pr_res")
eq "the block ran to its end, and said every check it ran" "ended with $pr_said checks" "$([ -n "$pr_end" ] && [ "$pr_end" = "$pr_said" ] && echo "ended with $pr_said checks" || echo "stopped before its end: said ${pr_said:-0}, counted ${pr_end:-none}")"
rm -f "$pr_res" "$pr_res.lines"; unset pr_res pr_us pr_rs pr_n pr_e pr_a pr_k pr_end pr_said
