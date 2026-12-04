section 'daemon_stop_reason'
eq "gradlew --stop is refused" "gradlew --stop" "$(daemon_stop_reason './gradlew --stop')"
eq "the Windows wrapper too" "gradlew --stop" "$(daemon_stop_reason 'cd android && .\gradlew.bat --stop')"
eq "gradle --stop is refused" "gradle --stop" "$(daemon_stop_reason 'gradle --stop')"
eq "nx reset is refused" "nx reset" "$(daemon_stop_reason 'npx nx reset')"
eq "dotnet build-server shutdown is refused" "dotnet build-server shutdown" "$(daemon_stop_reason 'dotnet build-server shutdown')"
eq "a build is fine" "" "$(daemon_stop_reason './gradlew assembleDebug')"
eq "the word in a string is fine" "" "$(daemon_stop_reason 'git commit -m "never run gradlew --stop"')"
eq "no runner on this machine, allowed" "" "$(daemon_stop_reason 'DAEMON_STOP_OK=1 ./gradlew --stop')"
eq "viewing a PR is fine" "" "$(pr_close_reason 'gh pr view 41')"
eq "a detached worktree" "detached" "$(worktree_add_reason 'git worktree add --detach ../wt/x HEAD')"
eq "a worktree with a branch is fine" "" "$(worktree_add_reason 'git worktree add -b task-x ../wt/x')"
eq "git branch -d is not a worktree add" "" "$(worktree_add_reason 'git branch -d old')"
wtpairs=$(printf '/w/a\tretries\n/w/b\tparser\n/w/c\trename\n/w/d\t\n')
eq "stale and detached worktrees counted" "1	1" "$(stale_worktrees "$wtpairs" 'retries' "$(printf 'retries\t1000000\nparser\t1000000\nrename\t1900000\n')" 2000000 3)"

