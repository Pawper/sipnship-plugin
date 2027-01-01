#!/bin/sh
# PreToolUse hook for Bash, Edit, Write and MultiEdit: every merge goes through the project's queue.
#
#   - A direct `gh pr merge` is refused when the project has the queue
#     script, because the queue is what checks the folder, waits for a quiet
#     main, batches, cleans up the worktree and records flaky tests. One
#     rule in CLAUDE.md is easy to miss; a refusal is not.
#   - A push that would move main, in any form, and a worktree whose branch
#     would follow main are refused (main-push-lib.sh).
#   - In a drive tick every agent works in its own worktree: no edit, commit or
#     switch in the main checkout, and no commit on main (tick-checkout-lib.sh).
#   - More than two PRs through merge-queue.sh need --batch, --serial or
#     --drain: the batch is the unit of merging; serial is the exception
#     you name.
here=$(dirname "$0")
. "$here/lib.sh"
. "$here/refusal-log.sh"
. "$here/rule-switch.sh"
. "$here/main-push-lib.sh"
. "$here/tick-checkout-lib.sh"

input=$(cat)
cmd=$(json_field "$input" command)
root=${CLAUDE_PROJECT_DIR:-$(json_field "$input" cwd)}
if [ -z "$cmd" ]; then
  # An edit: only a tick refuses one, in the main checkout.
  file=$(json_field "$input" file_path)
  [ -n "$file" ] || exit 0
  hit=$(tick_edit_reason "$root" "$file")
  [ -n "$hit" ] || exit 0
  rule_gate land-through-queue
  tick_edit_words "$hit" >&2
  exit 2
fi

if [ -n "$root" ] && [ -f "$root/scripts/ci/merge-queue.sh" ] && [ -n "$(direct_merge_reason "$cmd")" ]; then
  rule_gate land-through-queue
  printf '%s\n' "Blocked \`gh pr merge\` because this project merges through its queue, which checks the folder, waits for a quiet main and batches; run \`sh scripts/ci/merge-queue.sh --drain\` to merge everything that is green, or \`sh scripts/ci/merge-queue.sh --serial PR\` for one pull request." >&2
  exit 2
fi

cwd=$(json_field "$input" cwd)
[ -n "$cwd" ] && [ -d "$cwd" ] || cwd=$PWD
hit=$(main_push_reason "$cwd" "$cmd")
if [ -n "$hit" ]; then
  rule_gate land-through-queue
  main_push_words "${hit%%	*}" "${hit#*	}" >&2
  exit 2
fi

hit=$(tick_bash_reason "$cwd" "${root:-$cwd}" "$cmd")
if [ -n "$hit" ]; then
  rule_gate land-through-queue
  tick_bash_words "$hit" >&2
  exit 2
fi

hit=$(batch_merge_reason "$cmd")
[ -n "$hit" ] || exit 0
rule_gate land-through-queue

printf '%s\n' "Blocked merging $hit pull requests one at a time because merging must not take longer than the development did; run \`merge-queue.sh --batch PR...\` to merge them in one integration run, \`--drain\` to merge everything green, or \`--serial\` if these must land alone." >&2
exit 2
