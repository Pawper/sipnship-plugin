section 'split_commands'
eq "splits on && ; | and ||" "a
b
c
d" "$(split_commands 'a && b; c | d')"
eq "strips env assignments and sudo" "rm x" "$(split_commands 'FOO=1 sudo rm x')"
eq "sees inside a subshell" "echo
rm x" "$(split_commands 'echo $(rm x)')"
eq "joins a backslash continuation" "gh issue create --title x --label state:ready" "$(split_commands 'gh issue create \
  --title x \
  --label state:ready')"
eq "skips a heredoc body" "cat > f.yml <<EOF
echo done" "$(split_commands 'cat > f.yml <<EOF
run: gh issue create --title x
rm -rf nothing
EOF
echo done')"
eq "skips a quoted heredoc body" "cat <<'EOF' > f
ls" "$(split_commands "cat <<'EOF' > f
rm -rf /
EOF
ls")"
eq "a label on a continued line counts" "" "$(state_label_reason 'gh issue create \
  --title "main is red" \
  --label "ci-red,state:ready" \
  --body "x"')"
eq "a create inside a heredoc is not a command" "" "$(state_label_reason 'cat > .github/workflows/ci.yml <<EOF
        run: gh issue create --title x
EOF')"
eq "a heredoc file first, then the labeled create" "" "$(state_label_reason "cat > b.md <<'EOF'
Body text here.
EOF
gh issue create --title t --label \"state: in progress\" --body-file b.md")"
eq "the label after --body-file" "" "$(state_label_reason 'gh issue create --title t --body-file b.md --label "state: in progress"')"
eq "a body from a heredoc inside a substitution, label after it" "" "$(state_label_reason "gh issue create --title t --body \"\$(cat <<'EOF'
Body text here.
EOF
)\" --label \"state: ready\"")"
eq "the same shape with no label is still refused" "gh issue create" "$(state_label_reason "gh issue create --title t --body \"\$(cat <<'EOF'
Body text here.
EOF
)\"")"
eq "a heredoc body that mentions gh issue create" "" "$(state_label_reason "cat > b.md <<'EOF'
Run gh issue create without a label to see the hook refuse it.
EOF
gh issue create --title t --label state:ready --body-file b.md")"
eq "an rm inside a heredoc is not a command" "" "$(delete_reason 'cat > script.sh <<EOF
rm -rf build
EOF')"
eq "a command after the heredoc still counts" "rm" "$(delete_reason 'cat > s.sh <<EOF
echo hi
EOF
rm -rf build')"

