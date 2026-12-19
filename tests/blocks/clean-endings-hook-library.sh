section 'clean endings (hook library)'
. "$root/hooks/scripts/worktree-lib.sh"
status=' M scripts/upload.sh
?? tests/admin.test.ts
?? .scratch/probe.mjs
?? shots/a.png
?? shots/b.JPG
R  old.md -> docs/new.md'
eq "dirty files outside the scratch folder" "scripts/upload.sh
tests/admin.test.ts
shots/a.png
shots/b.JPG
docs/new.md" "$(dirty_non_scratch "$status")"
eq "only scratch is clean" "" "$(dirty_non_scratch '?? .scratch/notes.md
?? .scratch/')"
eq "a clean tree is clean" "" "$(dirty_non_scratch '')"
eq "a shell crash dump is not a stray file" "docs/new.md" "$(dirty_non_scratch '?? sh.exe.stackdump
?? packages/web/bash.exe.stackdump
?? docs/new.md')"
eq "the git ignore names stackdump files" "1" "$(grep -c '^\*\.stackdump$' "$root/templates/.gitignore")"
eq "images and build output counted" "3" "$(stray_media 'shots/a.png
shots/b.JPG
src/a.ts
dist/')"
eq "no media, zero" "0" "$(stray_media 'src/a.ts')"
eq "processes started from the folder" "412	node C:\\Users\\me\\wt\\task\\node_modules\\next\\dist\\bin\\next start" "$(procs_in_dir "$(printf '412\tnode C:\\Users\\me\\wt\\task\\node_modules\\next\\dist\\bin\\next start\n77\tnode D:/other/server.js\n90\tsh C:/Users/me/wt/task/../hooks/scripts/session-brief.sh\n')" 'C:/Users/me/wt/task')"
eq "a three-column list works too" "412	sh scripts/ci/design-check.sh C:/Users/me/wt/task" "$(procs_in_dir "$(printf '412\t300\tsh scripts/ci/design-check.sh C:/Users/me/wt/task\n')" 'C:/Users/me/wt/task')"
plist=$(printf '1\t0\twininit\n100\t1\tC:\\app\\claude.exe\n101\t100\tnode mcp-server.js\n102\t100\tbash -c "source /c/Users/me/.claude/shell-snapshots/snap.sh; eval sh scripts/ci/design-check.sh"\n103\t102\tsh scripts/ci/design-check.sh\n104\t100\tsh C:/plugin/hooks/scripts/require-clean-worktree.sh\n105\t100\tsleep 90\n200\t1\tC:\\app\\claude.exe\n201\t200\tsh scripts/other.sh\n300\t1\tnode D:/other/server.js\n')
eq "scripts this session started, by ancestry, not the hooks, the servers or another session" "102	bash -c \"source /c/Users/me/.claude/shell-snapshots/snap.sh; eval sh scripts/ci/design-check.sh\"
103	sh scripts/ci/design-check.sh" "$(session_procs "$plist" 104)"
eq "no claude ancestor, nothing" "" "$(session_procs "$plist" 300)"
plist2=$(printf '100\t0\tC:\\app\\claude.exe\t1000000000000\n102\t100\tsh scripts/a.sh\t1000000100000\n103\t102\tsh scripts/old.sh\t1000000000000\n104\t100\tsh scripts/b.sh\t1000000200000\n105\t100\tsh C:/plugin/hooks/scripts/x.sh\t1000000300000\n')
eq "a program that started before its parent is not its child (a reused number)" "102	sh scripts/a.sh
104	sh scripts/b.sh" "$(session_procs "$plist2" 105)"
eq "an orphaned script names its relative path" "500	sh scripts/ci/design-check.sh	scripts/ci/design-check.sh
501	node ./scripts/design/generate.mjs --check	scripts/design/generate.mjs" "$(orphan_scripts "$(printf '1\t0\twininit\n500\t999\tsh scripts/ci/design-check.sh\n501\t998\tnode ./scripts/design/generate.mjs --check\n502\t997\tsleep 90\n503\t1\tsh scripts/live.sh\n')")"
eq "no process in the folder" "" "$(procs_in_dir "$(printf '77\tnode D:/other/server.js\n')" '/home/me/wt/task')"
eq "closing a PR with no comment" "gh pr close" "$(pr_close_reason 'gh pr close 41')"
eq "closing with a comment is fine" "" "$(pr_close_reason 'gh pr close 41 --comment "replaced by #52"')"
eq "closing with -c is fine" "" "$(pr_close_reason 'gh pr close 41 -c "duplicate of #40"')"

