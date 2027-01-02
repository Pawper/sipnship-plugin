section 'a checkout with an older tidy lands without a pull request first (7304)'
# Maya's rooftop-garden app, some releases behind on the two tidy scripts. A queue run there is refused, and the words
# of the refusal give a run that needs no pull request first: the project's own queue with the plugin's tidy. Here the
# real queue runs that way, and the project's old tidy only writes down that it ran.
. "$root/tests/prove-once-sandbox.sh"
q7304=$(mktemp -d /tmp/q7304.XXXXXX)/projects
pos_setup "$q7304" >/dev/null 2>&1
mkdir -p "$q7304/seed/scripts"
printf 'leftover_folders() {\n  echo "the old tidy ran" >> "$POS_DIR/old-ran"\n}\n' > "$q7304/seed/scripts/worktrees-lib.sh"
printf '. "$(dirname "$0")/worktrees-lib.sh"\necho "the old tidy ran" >> "$POS_DIR/old-ran"\n' > "$q7304/seed/scripts/worktrees.sh"
( cd "$q7304/seed" && git add -A && git -c user.name=Maya -c user.email=maya@example.com commit -q -m "Worktree scripts" && git push -q "$q7304/origin.git" HEAD:refs/heads/main )
git -C "$q7304/work" pull -q
pos_pr "$q7304" 40 src/beds.ts 'export const beds = 4;' 'Water the rooftop beds on a timer' >/dev/null
mv "$q7304/bin/gh" "$q7304/bin/gh-queue"
cat > "$q7304/bin/gh" <<'STUB'
#!/bin/sh
case "$*" in
  *"pulls?state=all&head="*) [ ! -f "$POS_DIR/gh/merged-40" ] || printf 'merged\tmaya/pr-40\n'; exit 0 ;;
esac
exec "$(dirname "$0")/gh-queue" "$@"
STUB
chmod +x "$q7304/bin/gh"
q73_wt="$q7304/worktrees/rooftop"
git -C "$q7304/work" fetch -q origin maya/pr-40:maya/pr-40
git -C "$q7304/work" worktree add -q "$q73_wt/pr-40" maya/pr-40
mkdir -p "$q73_wt/session"; echo plan > "$q73_wt/session/plan"

q73_said=$(printf '{"cwd":".","tool_input":{"command":"cd %s && sh scripts/ci/merge-queue.sh --batch 40","description":"Land what is green"}}' "$q7304/work" | HOOK_LOG=0 CLAUDE_PROJECT_DIR="$q7304/work" sh "$root/hooks/scripts/block-loose-ends.sh" 2>&1)
q73_give=$(printf '%s' "$q73_said" | sed -n 's|.*run `sh "\{0,1\}\([^"`]*newer-tidy/merge-queue\.sh\)"\{0,1\}`.*|\1|p')
eq "the refusal gives the plugin's way to run this queue, and that file is there" "yes" "$([ -n "$q73_give" ] && [ -f "$q73_give" ] && echo yes || printf '%s' "$q73_said")"

printf 'checks\tsuccess\nclassify\tsuccess\napp\tsuccess\nscreens\tsuccess\ntests (web)\tsuccess\nCI passed\tsuccess\n' > "$q7304/gh/checks-batch"; echo success > "$q7304/gh/batch-conclusion"
: > "$q7304/gh/open-list"; : > "$q7304/gh/calls"
q73_out=$( cd "$q7304/work" && PATH="$q7304/bin:$PATH" POS_DIR="$q7304" QUEUE_WORKTREE="$q7304/wt" QUEUE_WAIT_MINUTES=1 QUEUE_PROOF_RETRY_SECONDS=0 QUEUE_BATCH_WAKE=wait QUEUE_GATHER_SLEEP=0 QUEUE_LOCK_BEAT=0 QUEUE_IN_DRAIN=1 GH_TOKEN=test timeout 300 sh "$q73_give" --batch 40 2>&1 )
eq "the change landed with no other change first" "yes" "$(pos_landed "$q7304" 40)"
eq "the landed worktree was tidied, by the plugin's scripts and never the project's" "gone no kept" "$([ -e "$q73_wt/pr-40" ] || echo gone) $([ -f "$q7304/old-ran" ] && echo yes || echo no) $([ -f "$q73_wt/session/plan" ] && echo kept)"
eq "the project's own files are as they were" "" "$(git -C "$q7304/work" status --porcelain -- scripts)"
rm -rf "${q7304%/projects}"
# The given run is still a queue run to every other rule about one.
q73_cmd='sh /opt/plugin/scripts/sync/newer-tidy/merge-queue.sh 40 42 43'
. "$root/hooks/scripts/lib.sh"; . "$root/hooks/scripts/budget-rest-lib.sh"
eq "the batch rule and the request budget read it as the queue" "3 queue" "$(batch_merge_reason "$q73_cmd") $(gh_script_caller "$q73_cmd")"
