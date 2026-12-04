section 'the drive checks it can make a worktree before it starts an agent (drive)'
. "$root/scripts/drive/worktree-access-lib.sh"
wa_dir=$(mktemp -d)
wa_porc="worktree C:/Maya/garden
HEAD aaa
branch refs/heads/main

worktree C:/Maya/trees/garden/issue-4-beds
HEAD bbb
branch refs/heads/issue-4-beds

worktree C:/Maya/trees/garden/issue-5-water
HEAD ccc
branch refs/heads/issue-5-water

worktree C:/Maya/garden/.claude/worktrees/agent-1
HEAD ddd
branch refs/heads/agent-1
"
# Writable: a folder the run can write in.
eq "a writable folder is ok" "ok" "$(worktree_probe "$wa_dir")"
eq "a look leaves no probe behind, and a second look makes a new folder again" "0" "$(worktree_probe "$wa_dir" >/dev/null; find "$wa_dir" -mindepth 1 | wc -l | tr -d ' ')"
: > "$wa_dir/.write-probe"
eq "an old probe in the way never decides the answer: a new folder is made each time" "ok" "$(worktree_probe "$wa_dir")"
# Folder missing: made when its parent allows it, denied when nothing can be made there.
eq "a missing folder under a writable one is ok" "ok" "$(worktree_probe "$wa_dir/not-yet/garden")"
: > "$wa_dir/a-file"
eq "a path that runs through a file is denied" "denied" "$(worktree_probe "$wa_dir/a-file/garden")"
# Not writable, by what the report says.
wa_denied=$(worktree_access_report denied "C:/Maya/trees/garden" "the scheduled account")
eq "a writable folder reports ok" "ok" "$(worktree_access_report ok "C:/Maya/trees/garden" x)"
eq "a denied folder holds, waits and details" "held waits detail" "$(printf '%s\n' "$wa_denied" | sed 's/:.*//' | tr '\n' ' ' | sed 's/ $//; s/^held:/held/')"
eq "the plain lines name no path and no account" "0" "$(printf '%s\n' "$wa_denied" | grep -E '^(held|waits):' | grep -ciE 'C:/|account name|scheduled account|NETWORK')"
eq "the detail line names the folder and the account" "1" "$(printf '%s\n' "$wa_denied" | grep -c '^detail: .*C:/Maya/trees/garden as the scheduled account')"
# Goals: dispatch-like goals wait, the rest goes ahead.
wa_goals=$(printf 'dispatch 4\tBeds\nmerge 41\nmerge-main 42\tTitle\ndrain\n')
eq "access fine, every goal stays" "$wa_goals" "$(hold_no_worktree "$wa_goals" ok)"
eq "no access, goals that need a worktree become one held line" "merge 41
drain
held: 2 goal(s) not started, no agent can be started from here yet, because this machine's scheduled run is not allowed to make working folders" "$(hold_no_worktree "$wa_goals" "$wa_denied")"
eq "no access and only landing goals changes nothing" "merge 41" "$(hold_no_worktree "merge 41" "$wa_denied")"
# Where the folder is read from.
eq "the existing worktrees' shared parent is the folder" "C:/Maya/trees/garden" "$(worktrees_dir_from "$wa_porc")"
eq "the config's folder wins" "D:/trees" "$(worktrees_dir_pick "D:/trees" "$wa_porc" "C:/Maya/garden")"
eq "with no config the shared parent is used" "C:/Maya/trees/garden" "$(worktrees_dir_pick "" "$wa_porc" "C:/Maya/garden")"
eq "with neither, a worktrees folder beside the project" "C:/Maya/worktrees/garden" "$(worktrees_dir_pick "" "worktree C:/Maya/garden" "C:/Maya/garden")"
eq "worktrees in two folders name none" "" "$(worktrees_dir_from "worktree C:/a
worktree C:/b/x
worktree C:/c/y")"
eq "the script says ok when the check is off" "ok" "$(WORKTREE_ACCESS_CHECK=off sh "$root/scripts/drive/worktree-access.sh")"
eq "approval.sh holds the dispatches through the check" "1" "$(grep -c 'hold_no_worktree "$approved"' "$root/scripts/drive/approval.sh")"
eq "the skill tells the drive to check first" "1" "$(grep -c 'Check the worktrees folder before any agent starts' "$root/skills/project-drive/SKILL.md")"
eq "the skill names the held line and the tidy of ended worktrees" "1 1" "$(grep -c "held N N: green, waiting for the builder's read" "$root/skills/project-drive/SKILL.md") $(grep -c 'Tidy ended worktrees without being asked' "$root/skills/project-drive/SKILL.md")"

