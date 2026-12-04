section 'quoted text is text, and nothing waits on input'
eq "a multi-line --body with quotes keeps the label after it" "" "$(state_label_reason 'gh issue create --title "Fix chimes" --body "First line.
The setting says "off" here.
Last line." --label state:in-progress')"
eq "a body holding && ; | and ( ) keeps the label after it" "" "$(state_label_reason 'gh issue create --title t --body "Run a && b; then c | d (mostly)." --label state:ready')"
eq "a single-quoted multi-line body keeps the label after it" "" "$(state_label_reason "gh issue create --title t --body 'One.
Two.' --label \"state: in progress\"")"
eq "a multi-line body with no label is still refused" "gh issue create" "$(state_label_reason 'gh issue create --title t --body "One.
Two."')"
eq "an rm inside a quoted substitution is still seen" "rm" "$(delete_reason 'echo "$(rm -rf build)"')"
eq "an rm inside plain quotes is text" "" "$(delete_reason 'git commit -m "rm the old files; && done"')"
eq "a bare cat writing to /dev/null waits forever" "cat >> /dev/null" "$(stdin_wait_reason 'cat >> /dev/null')"
eq "a bare cat waits" "cat" "$(stdin_wait_reason 'cd x && cat')"
eq "read with nothing to read waits" "read answer" "$(stdin_wait_reason 'read answer')"
eq "head with no file waits" "head -5" "$(stdin_wait_reason 'head -5')"
eq "cat of a file is fine" "" "$(stdin_wait_reason 'cat a.txt >> b.txt')"
eq "cat fed by a pipe is fine" "" "$(stdin_wait_reason 'git log | cat')"
eq "cat fed by a redirect is fine" "" "$(stdin_wait_reason 'cat < in.txt')"
eq "cat fed by a heredoc is fine" "" "$(stdin_wait_reason 'cat > f.txt <<EOF
body
EOF')"
eq "tee at the end of a pipe is fine" "" "$(stdin_wait_reason 'make | tee out.log')"
eq "the word cat in a string is fine" "" "$(stdin_wait_reason 'echo "cat" && ls')"
eq "a cd chained to a commit waits for nothing" "" "$(stdin_wait_reason 'cd ../wt && git commit -m hi')"
eq "a short heredoc into a commit is fine" "" "$(stdin_wait_reason 'git -C ../wt commit -F - <<EOF
one line
EOF')"
eq "a heredoc inside a substitution is fine" "" "$(stdin_wait_reason 'gh pr create --body "$(cat <<EOF
body
EOF
)"')"

