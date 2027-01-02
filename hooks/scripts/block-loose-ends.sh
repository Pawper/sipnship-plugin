#!/bin/sh
# PreToolUse hook for Bash: refuses two ways of leaving work with no ending,
# and a tidy from a checkout old enough to move folders that are not its own.
#   - gh pr close with no comment: a closed pull request must say why, or
#     what replaced it.
#   - git worktree add --detach: commits made on a detached HEAD are
#     reachable only from that folder; always create a branch.
# It also refuses a program downloaded without the builder's yes, and an agent reading the builder's keys.
here=$(dirname "$0")
. "$here/lib.sh"
. "$here/refusal-log.sh"
. "$here/rule-switch.sh"
. "$here/worktree-lib.sh"

input=$(cat)
cmd=$(json_field "$input" command)
[ -n "$cmd" ] || exit 0
desc=$(json_field "$input" description)

long_hit=$(long_command_reason "$cmd" "$desc")
# A rule that is off lets its call through and notes it; the others still run.
if [ -n "$long_hit" ] && ! rule_on shell-says-what; then rule_off_note shell-says-what; long_hit=""; fi
case "$long_hit" in
  "") ;;
  "no description")
    printf '%s\n' "Blocked a Bash call with no description: the task window shows the raw command instead of a title. The command itself is fine; call it again with the Bash tool's \`description\` field set to a few words saying what it does." >&2
    exit 2 ;;
  *)
    printf '%s\n' "Blocked a Bash call of $long_hit of code (quoted text is not counted), because a program pasted into the command fills the task window with its source and has no name; write it to .scratch/NAME.sh (or .py) with the Write tool, run it as \`sh .scratch/NAME.sh\`, and give the call a one-line description. A long pull request or issue body goes in a file: \`-F body=@.scratch/body.md\`." >&2
    exit 2 ;;
esac

pr_hit=$(pr_close_reason "$cmd")
if [ -n "$pr_hit" ] && ! rule_on work-has-ending; then rule_off_note work-has-ending; pr_hit=""; fi
if [ -n "$pr_hit" ]; then
  printf '%s\n' "Blocked \`gh pr close\` because a closed pull request needs an ending; add \`--comment\` saying why or what replaced it, or run \`sh scripts/worktrees.sh close PR \"reason\"\`, which also archives the branch and removes its worktree." >&2
  exit 2
fi
wait_hit=$(stdin_wait_reason "$cmd")
if [ -n "$wait_hit" ]; then
  printf '%s\n' "Blocked \`$wait_hit\` because it reads input that never comes and would hang the shell; give it a file to read, pipe something into it, or use a heredoc (\`cat > file <<'EOF'\`)." >&2
  exit 2
fi
wt_hit=$(worktree_add_reason "$cmd")
if [ -n "$wt_hit" ] && ! rule_on work-has-ending; then rule_off_note work-has-ending; wt_hit=""; fi
if [ -n "$wt_hit" ]; then
  printf '%s\n' "Blocked a detached worktree because its commits would be reachable only from that folder; add it with a branch instead, for example \`git worktree add -b task-name path\`." >&2
  exit 2
fi
daemon_hit=$(daemon_stop_reason "$cmd")
if [ -n "$daemon_hit" ]; then
  printf '%s\n' "Blocked \`$daemon_hit\` because the build daemon is shared by every build on this machine, including a self-hosted runner's job in flight, which fails with \"daemon has been stopped\". Let it idle out; stopping what you started means your own servers and watchers, not the daemon. If no runner runs on this machine, prefix the command with DAEMON_STOP_OK=1." >&2
  exit 2
fi
tidy_hit=$(older_tidy "$cmd" "$(json_field "$input" cwd)")
if [ -n "$tidy_hit" ] && ! rule_on work-has-ending; then rule_off_note work-has-ending; tidy_hit=""; fi
if [ -n "$tidy_hit" ]; then
  # The plugin's own copy is the newer tidy, so the run does not wait for the project to take the release.
  tidy_plugin=$(cd "$here/../.." && { pwd -W 2>/dev/null || pwd; })
  # Quoted only where it must be: the rules about a queue command read it past the quotes only when bare.
  tidy_q=""; case "$tidy_plugin" in *[!A-Za-z0-9_./:~-]*) tidy_q='"' ;; esac
  case "$tidy_hit" in
    merge-queue.sh) tidy_run="run \`sh $tidy_q$tidy_plugin/scripts/sync/newer-tidy/merge-queue.sh$tidy_q\` with the same options, which runs this project's own queue with the plugin's newer tidy." ;;
    *) tidy_run="run \`sh $tidy_q$tidy_plugin/templates/scripts/worktrees.sh$tidy_q prune --apply\`, the plugin's newer tidy." ;;
  esac
  printf '%s\n' "Blocked \`$tidy_hit\` because the worktree tidy in that checkout is an older one, which can move folders that are not this project's own, other projects' worktrees among them. No update or pull request is needed first: in that same checkout, $tidy_run" >&2
  exit 2
fi
# A program downloaded without the builder's yes, or the builder's keys read by an agent: the same reader, and the
# same words, as the node hook (hooks/node/guards.js). Without Node neither hook runs it.
if command -v node >/dev/null 2>&1; then
  printf '%s' "$cmd" | node "$here/../node/guards.js"
  [ $? -eq 2 ] && exit 2
fi
# A comment or an issue written with gh itself, in a project connected to SipNShip, which posts it as SipNShip.
post_hit=$(direct_post_reason "$cmd")
if [ -n "$post_hit" ]; then
  sn_home="${SIPNSHIP_HOME:-$HOME/.sipnship}"
  sn_root=${CLAUDE_PROJECT_DIR:-$(json_field "$input" cwd)}
  sn_repo=$(git -C "${sn_root:-.}" remote get-url origin 2>/dev/null | tr -d '\r' | sed -n 's#.*github\.com[:/]\([^/]*\)/\([^/]*\)$#\1/\2#p' | sed 's/\.git$//')
  sn_tokens=$(tr -d ' \t\r\n' < "$sn_home/tokens.json" 2>/dev/null)
  case "$sn_tokens" in
    *"\"fullName\":\"$sn_repo\""*)
      if [ -n "$sn_repo" ]; then
        case "$post_hit" in
          *"issue create"*|*"/issues")
            printf '%s\n' "Blocked \`$post_hit\` because this project is connected to SipNShip, which files the issue as SipNShip rather than under your name; write the body to .scratch/body.md (first line \"Touches: PATH\") and run \`sh scripts/issue-open.sh \"TITLE\" .scratch/body.md state:ready\`." >&2 ;;
          *)
            printf '%s\n' "Blocked \`$post_hit\` because this project is connected to SipNShip, which posts a comment as SipNShip rather than under your name; write it to .scratch/comment.md and run \`sh PLUGIN/scripts/drive/comment.sh NUMBER .scratch/comment.md\` (PLUGIN is the path on the session brief's \"Plugin:\" line; it works for a pull request too)." >&2 ;;
        esac
        exit 2
      fi ;;
  esac
fi
exit 0
