section 'a push that would move main is refused in every form (#7223)'
mp_d=$(mktemp -d)
mp_git() { git -c user.email=maya@example.test -c user.name=Maya -c init.defaultBranch=main "$@" >/dev/null 2>&1; }
mp_git init --bare "$mp_d/origin.git"
mp_git clone "$mp_d/origin.git" "$mp_d/app"
mkdir -p "$mp_d/app/scripts/ci" "$mp_d/elsewhere"; echo 'exit 0' > "$mp_d/app/scripts/ci/merge-queue.sh"
mp_git -C "$mp_d/app" add -A; mp_git -C "$mp_d/app" commit -m garden
mp_first=$(cd "$mp_d/app" && printf '{"tool_input":{"command":"git push -u origin main"},"cwd":"%s"}' "$mp_d/app" | CLAUDE_PROJECT_DIR="$mp_d/app" sh "$root/hooks/scripts/require-batch-merge.sh" >/dev/null 2>&1; echo $?)
eq "a new project's first push goes through: there is nothing to move yet" "0" "$mp_first"
mp_git -C "$mp_d/app" push -u origin main; mp_git -C "$mp_d/app" remote set-head origin main
mp_git -C "$mp_d/app" switch -c sprinklers --track origin/main
mp_git -C "$mp_d/app" switch -c beans --no-track
# mp FORM FOLDER BRANCH COMMAND: both hooks' exit for the command, run in FOLDER with the project on BRANCH.
mp() {
  mp_git -C "$mp_d/app" switch "$3"
  mp_in=$(printf '{"tool_input":{"command":"%s"},"cwd":"%s"}' "$4" "$mp_d/$2")
  mp_sh=$(printf '%s' "$mp_in" | CLAUDE_PROJECT_DIR="$mp_d/app" sh "$root/hooks/scripts/require-batch-merge.sh" 2>"$mp_d/sh.err"; echo $?)
  mp_js=$(printf '%s' "$mp_in" | CLAUDE_PROJECT_DIR="$mp_d/app" node "$root/hooks/node/run.js" pre-bash --only require-batch-merge 2>"$mp_d/js.err"; echo $?)
  eq "$1" "$5 $5 same" "$mp_sh $mp_js $(cmp -s "$mp_d/sh.err" "$mp_d/js.err" && echo same || echo different)"
}
mp "named" app beans "git push origin main" 2
mp "by refspec" app beans "git push origin beans:main" 2
mp "by full refspec from HEAD" app beans "git push origin HEAD:refs/heads/main" 2
mp "bare, on main" app main "git push" 2
mp "the remote alone, on main" app main "git push origin" 2
mp "HEAD, on main" app main "git push -u origin HEAD" 2
mp "by upstream" app sprinklers "git -c push.default=upstream push" 2
mp "every branch" app beans "git push --all" 2
mp "deleting it" app beans "git push origin --delete main" 2
mp "from another folder with -C" elsewhere main "git -C ../app push" 2
mp "from another folder with cd" elsewhere beans "cd ../app && git push origin main" 2
mp "after a checkout of main in the same command" app beans "git checkout main && git commit -m x && git push" 2
mp "a worktree whose branch would follow main" app beans "git worktree add -b peas ../peas origin/main" 2
mp "an ordinary branch by name" app beans "git push -u origin beans" 0
mp "an ordinary branch, bare" app beans "git push" 0
mp "an ordinary branch by HEAD" app beans "git push origin HEAD" 0
mp "a branch following main, pushed under its own name" app sprinklers "git push -u origin HEAD" 0
mp "a branch made in the same command" app main "git switch -c peas && git push -u origin HEAD" 0
mp "a worktree that follows nothing" app beans "git worktree add --no-track -b peas ../peas origin/main" 0
mp "a dry run" app main "git push --dry-run" 0
mp "tags alone" app main "git push origin --tags" 0
mp "words about pushing main in a message" app beans "git commit -m 'git push origin main'" 0
