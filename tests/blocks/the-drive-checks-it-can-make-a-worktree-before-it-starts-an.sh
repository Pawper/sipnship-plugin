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
# A try that fails once is made again before anything is held; a held result keeps why (#7079).
git init -q "$wa_dir/garden"
git -C "$wa_dir/garden" -c user.name=maya -c user.email=maya@example.test commit -q --allow-empty -m start
# Git fails the first $wa_fails tries at a worktree, saying $wa_says.
wa_look() {
  ( : > "$wa_dir/tries"
    git() {
      case " $* " in *" worktree add "*)
        echo x >> "$wa_dir/tries"
        [ "$(wc -l < "$wa_dir/tries")" -gt "$wa_fails" ] || { echo "$wa_says" >&2; return 128; } ;;
      esac
      command git "$@"
    }
    WORKTREE_ACCESS_PAUSE=0 worktree_check "$wa_dir/garden" "$wa_dir/trees" maya )
}
wa_tries() { wc -l < "$wa_dir/tries" | tr -d ' '; }
wa_fails=0; wa_says=''
eq "a try that works is not made again" "ok 1" "$(wa_look) $(wa_tries)"
wa_fails=1; wa_says='fatal: resource temporarily unavailable'
eq "one failed try holds nothing" "ok 2" "$(wa_look) $(wa_tries)"
wa_fails=2
wa_busy=$(wa_look)
eq "two failed tries are held, and no more are made" "2" "$(wa_tries)"
eq "a failure that is no refusal is not called one" "0 1" "$(printf '%s\n' "$wa_busy" | grep -c 'not allowed') $(printf '%s\n' "$wa_busy" | grep -c '^held: .*could not make a working folder just now$')"
eq "the detail keeps what the try said" "1" "$(printf '%s\n' "$wa_busy" | grep -c '^detail: .*(it said: fatal: resource temporarily unavailable); the next look tries again$')"
eq "a held approval keeps that reason on the error stream" "1" "$(hold_no_worktree 'dispatch 4' "$wa_busy" 2>&1 >/dev/null | grep -c '^note: .*resource temporarily unavailable')"
wa_says="fatal: could not create work tree dir 'beds': Permission denied"
wa_refused=$(wa_look)
eq "a real refusal still says the run is not allowed, and keeps why" "1 1" "$(printf '%s\n' "$wa_refused" | grep -c '^held: .*not allowed to make working folders$') $(printf '%s\n' "$wa_refused" | grep -c '^detail: .*Permission denied); the fix is in SETUP.md$')"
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
# Each agent's worktree is made before it starts (#7237); a runtime that keeps an agent in its own folder is still
# named (#6355), and its cleanup covers that folder.
eq "the skill says where an agent works, and what to do where the runtime keeps it in its own folder" "1 1" "$(grep -c 'Every agent gets its own worktree, made before it starts' "$root/skills/project-drive/SKILL.md") $(grep -c 'work there instead, on a branch named' "$root/skills/project-drive/SKILL.md")"
eq "the skill tidies the runtime's agent folders too" "1" "$(grep -c 'more than ten made for dispatched agents in `.claude/worktrees`' "$root/skills/project-drive/SKILL.md")"
wa_agent_pairs=$(printf 'C:/Maya/garden/.claude/worktrees/agent-1\tissue-4-beds\n')
eq "a landed change's agent folder is one the cleanup removes" "C:/Maya/garden/.claude/worktrees/agent-1" "$(. "$root/templates/scripts/worktrees-lib.sh"; prunable_worktrees "$wa_agent_pairs" 'issue-4-beds')"
eq "the skill tells the drive to check first" "1" "$(grep -c 'Check the worktrees folder before any agent starts' "$root/skills/project-drive/SKILL.md")"
eq "the skill names the held line and the tidy of ended worktrees" "1 1" "$(grep -c "held N N: green, waiting for the builder's read" "$root/skills/project-drive/SKILL.md") $(grep -c 'Tidy ended worktrees without being asked' "$root/skills/project-drive/SKILL.md")"

