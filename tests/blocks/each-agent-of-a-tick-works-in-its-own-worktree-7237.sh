section 'each agent of a tick works in its own worktree (#7237)'
tk_d=$(mktemp -d)
tk_git() { git -c user.email=maya@example.test -c user.name=Maya -c init.defaultBranch=main "$@" >/dev/null 2>&1; }
tk_git init --bare "$tk_d/origin.git"
tk_git clone "$tk_d/origin.git" "$tk_d/app"
tk_app=$(cd "$tk_d/app" && pwd -P); case "$(uname -s)" in MINGW*|MSYS*) tk_app=$(cd "$tk_d/app" && pwd -W) ;; esac
tk_top=${tk_app%/app}
mkdir -p "$tk_app/src"; printf '.scratch/\n' > "$tk_app/.gitignore"; echo beans > "$tk_app/src/beds.txt"; echo '{}' > "$tk_app/package-lock.json"
tk_git -C "$tk_app" add -A; tk_git -C "$tk_app" commit -m garden
tk_git -C "$tk_app" push -u origin main; tk_git -C "$tk_app" remote set-head origin main
# A stand-in for the installer that leaves a mark where it ran.
mkdir -p "$tk_d/bin"; printf '#!/bin/sh\necho "$*" > installed.mark\n' > "$tk_d/bin/npm"; chmod +x "$tk_d/bin/npm"
tk_make() { (cd "$tk_app" && PATH="$tk_d/bin:$PATH" sh "$root/scripts/drive/unit-worktree.sh" "$@" 2>/dev/null); }
tk_one=$(tk_make 11 "Water the beans")
tk_two=$(tk_make 12 "Shade cloth")
tk_p1=$(printf '%s\n' "$tk_one" | sed -n 's/^worktree: //p'); tk_p2=$(printf '%s\n' "$tk_two" | sed -n 's/^worktree: //p')
eq "two units get two folders" "yes" "$([ -n "$tk_p1" ] && [ -n "$tk_p2" ] && [ "$tk_p1" != "$tk_p2" ] && echo yes)"
eq "each on its own branch" "issue-11-water-the-beans issue-12-shade-cloth" "$(git -C "$tk_p1" symbolic-ref --short HEAD) $(git -C "$tk_p2" symbolic-ref --short HEAD)"
eq "neither branch follows main" "" "$(git -C "$tk_p1" config "branch.issue-11-water-the-beans.merge")$(git -C "$tk_p2" config "branch.issue-12-shade-cloth.merge")"
eq "each has its own install" "ci ci done done" "$(cut -d' ' -f1 "$tk_p1/installed.mark") $(cut -d' ' -f1 "$tk_p2/installed.mark") $(printf '%s\n%s\n' "$tk_one" "$tk_two" | sed -n 's/^install: //p' | tr '\n' ' ' | sed 's/ $//')"
eq "asked again, the same folder is used" "$tk_p1" "$(tk_make 11 "Water the beans" | sed -n 's/^worktree: //p')"
tk_git -C "$tk_app" push origin main:open-change
eq "an open change's agent gets that branch" "open-change" "$(git -C "$(tk_make 13 --branch open-change | sed -n 's/^worktree: //p')" symbolic-ref --short HEAD)"
eq "no agent is given the default branch" "held: main is the default branch, and no agent works on it" "$(tk_make 14 --branch main)"

# tk TICK NAME WANT FOLDER TOOL VALUE: both hooks' exit for a Bash command (TOOL command), or the shell hook's for an
# edit (TOOL file_path, which has no other hook).
tk() {
  tk_in=$(printf '{"tool_input":{"%s":"%s"},"cwd":"%s"}' "$5" "$6" "$4")
  tk_sh=$(printf '%s' "$tk_in" | SIPNSHIP_RUNNER_WAKE="$1" CLAUDE_PROJECT_DIR="$tk_app" sh "$root/hooks/scripts/require-batch-merge.sh" 2>"$tk_d/sh.err"; echo $?)
  if [ "$5" = file_path ]; then eq "$2" "$3" "$tk_sh"; return; fi
  tk_js=$(printf '%s' "$tk_in" | SIPNSHIP_RUNNER_WAKE="$1" CLAUDE_PROJECT_DIR="$tk_app" node "$root/hooks/node/run.js" pre-bash --only require-batch-merge 2>"$tk_d/js.err"; echo $?)
  eq "$2" "$3 $3 same" "$tk_sh $tk_js $(cmp -s "$tk_d/sh.err" "$tk_d/js.err" && echo same || echo different)"
}
tk 1 "a commit in the main checkout" 2 "$tk_app" command "git commit -am x"
tk 1 "a switch there" 2 "$tk_app" command "git switch -c mine"
tk 1 "a checkout there from a worktree with -C" 2 "$tk_p1" command "git -C $tk_app checkout -b mine"
tk 1 "a commit there from a worktree with cd" 2 "$tk_p1" command "cd $tk_app && git commit -m x"
tk 1 "staging there" 2 "$tk_app" command "git add -A"
tk 1 "a commit in the agent's own worktree" 0 "$tk_app" command "cd $tk_p1 && git add -A && git commit -m x"
tk 1 "a commit in its worktree with -C" 0 "$tk_app" command "git -C $tk_p2 commit -am x"
tk 1 "reading the main checkout" 0 "$tk_app" command "git log -1 && git stash list && git status"
tk 1 "backing out of a merge left there" 0 "$tk_app" command "git merge --abort"
tk "" "outside a tick a builder commits as always" 0 "$tk_app" command "git commit -am x"
tk 1 "an edit in the main checkout" 2 "$tk_app" file_path "$tk_app/src/beds.txt"
tk 1 "a new file there" 2 "$tk_p1" file_path "$tk_app/src/new/shade.txt"
tk 1 "an edit in the agent's own worktree" 0 "$tk_app" file_path "$tk_p1/src/beds.txt"
tk 1 "a note in .scratch" 0 "$tk_app" file_path "$tk_app/.scratch/body.md"
tk 1 "a file outside the project" 0 "$tk_app" file_path "$tk_top/elsewhere.txt"
tk "" "an edit outside a tick" 0 "$tk_app" file_path "$tk_app/src/beds.txt"
tk_git -C "$tk_p2" switch main --ignore-other-worktrees
tk 1 "a commit on main in another folder" 2 "$tk_app" command "git -C $tk_p2 commit -am x"
rm -rf "$tk_d"
