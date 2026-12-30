# The closes check in Node (#5363): every case, run through the shell it replaced and through the Node program
# with the same stand-ins for the issues, gives the same words and the same exit.
section 'the closes check in node says what the shell says'
if command -v node >/dev/null 2>&1; then
  cn=$(mktemp -d)
  cat > "$cn/state" <<'EOF'
case "$1" in 7|8) echo closed ;; 11) ;; 12) echo unverified ;; *) echo open ;; esac
EOF
  cat > "$cn/title" <<'EOF'
case "$1" in 5|90) echo "Water the beds" ;; *) echo "Issue $1" ;; esac
EOF
  cat > "$cn/body" <<'EOF'
case "$1" in
  95) printf 'Leftover: #3\n' ;;
  5|92) printf '## What done looks like\r\n- The bed map shows every bed fill level\r\n- A dry bed is named\r\n\r\n## Notes\r\nSoil.\r\n' ;;
  *) printf 'Just words.\n' ;;
esac
EOF
  cat > "$cn/closed" <<'EOF'
case "$1" in 7) echo "2026-10-20T12:00:00Z completed issue" ;; *) echo "2026-10-01T12:00:00Z completed issue" ;; esac
EOF
  printf 'case "$1" in 40) echo "enhancement,state:from-users" ;; *) echo state:ready ;; esac\n' > "$cn/labels"
  printf 'echo "Water the beds. Fixes: #31 / resolved #4 and closes #5"\n' > "$cn/msgs"
  # one case: the node program's answer on a line, then the shell's
  cn_both() {
    for cn_impl in "node $root/templates/scripts/ci/closes-check.mjs" "sh $root/templates/scripts/ci/closes-check-shell.sh"; do
      cn_out=$(PR_BODY=$(printf "$2") $cn_impl 2>&1); cn_rc=$?
      printf '%s %s rc %s\n' "$1" "$(printf '%s\n' "$cn_out" | tr -d '\r' | tr '\n' '|')" "$cn_rc"
    done
  }
  (
    export ISSUE_STATE_CMD="sh $cn/state" ISSUE_TITLE_CMD="sh $cn/title" ISSUE_BODY_CMD="sh $cn/body" ISSUE_CLOSED_CMD="sh $cn/closed"
    export PR_OPENED_AT=2026-10-10T00:00:00Z COMMIT_MESSAGES_CMD= GH_TOKEN= GITHUB_TOKEN= GITHUB_REF=
    export ISSUE_LABELS_CMD="sh $cn/labels"
    cn_both report 'Closes #40'
    export GITHUB_HEAD_REF=template-sync-1.2.0
    cn_both update 'Plugin update: 1.2.0'
    cn_both update-no-line 'Brings the files up to date.'
    export GITHUB_HEAD_REF=fix-the-beds
    cn_both update-other-branch 'Plugin update: 1.2.0'
    unset GITHUB_HEAD_REF
    cn_both answered 'Closes #40\nFeedback: answered, the bed map says so now'
    cn_both empty-answer 'Closes #40\nFeedback: answered,  '
    cn_both none 'Part of #5'
    cn_both blank 'Part of #5:   '
    cn_both piece 'Part of #5: the dry bed warning'
    cn_both piece-closed 'Part of #8: the dry bed warning'
    cn_both piece-batch 'Closes #8\nPart of #8: the dry bed warning'
    cn_both plain 'Closes #5\r\n'
    cn_both words '  fixes   #5\nResolves #6 too'
    cn_both missing 'Closes #5\nLeftover: #11'
    cn_both unread 'Closes #5\nLeftover: #12'
    cn_both since 'Closes #5\nLeftover: #7'
    cn_both before 'Closes #5\nLeftover: #8'
    cn_both chain 'Closes #5\nLeftover: #95'
    cn_both title 'Closes #5\nLeftover: #90'
    cn_both lines 'Closes #5\nLeftover: #92'
    cn_both fine 'Closes #5\nLeftover: #91\nLeftover: #93'
    cn_both built 'Closes #6\nBuilt #5: A dry bed is named'
    cn_both built-none 'Closes #6\nBuilt #5:'
    cn_both built-wrong 'Closes #6\nBuilt #5: Not a real line'
    cn_both built-unread 'Closes #6\nBuilt #12: A dry bed is named'
    COMMIT_MESSAGES_CMD="sh $cn/msgs"
    cn_both stray 'Closes #5'
    COMMIT_MESSAGES_CMD= ISSUE_STATE_CMD=
    cn_both nocredential 'Closes #5\nLeftover: #91'
  ) > "$cn/out" 2>&1
  cn_n=0; cn_same=0
  while IFS= read -r cn_a && IFS= read -r cn_b; do
    cn_n=$((cn_n + 1))
    [ "$cn_a" = "$cn_b" ] && cn_same=$((cn_same + 1))
    [ "$cn_a" = "$cn_b" ] || printf 'differs:\n  node:  %s\n  shell: %s\n' "$cn_a" "$cn_b"
  done < "$cn/out"
  eq "each of the closes check's cases gives the same words and exit as the shell" "$cn_n" "$cn_same"
  eq "and there were cases to compare" "27" "$cn_n"
  eq "the queue's own update needs no closing line, only its branch and its line" "1 1 1" "$(grep '^update ' "$cn/out" | head -n 1 | grep -c 'rc 0$') $(grep '^update-no-line ' "$cn/out" | head -n 1 | grep -c 'rc 1$') $(grep '^update-other-branch ' "$cn/out" | head -n 1 | grep -c 'rc 1$')"
  eq "a change closing nothing fails in node too" "yes" "$(grep -q '^none .*closes no issue.* rc 1$' "$cn/out" && echo yes || echo no)"
  eq "a first piece that says what is left passes with no Closes line, and a bare or closed Part of does not" "1 1 1 1" "$(grep '^piece ' "$cn/out" | head -n 1 | grep -c 'rc 0$') $(grep '^blank ' "$cn/out" | head -n 1 | grep -c 'closes no issue.*rc 1$') $(grep '^piece-closed ' "$cn/out" | head -n 1 | grep -c 'not an open issue.*rc 1$') $(grep '^piece-batch ' "$cn/out" | head -n 1 | grep -c 'rc 0$')"
  eq "and a commit's stray closing word is named" "yes" "$(grep -q '^stray .*closing word for #4.*#31.* rc 1$' "$cn/out" && echo yes || echo no)"
  eq "a change closing a user's report needs the line saying it answered it, with a reason" "1 0 1" "$(grep '^report ' "$cn/out" | head -n 1 | grep -c 'from a user of your app.*rc 1$') $(grep '^answered ' "$cn/out" | head -n 1 | grep -c 'from a user') $(grep '^empty-answer ' "$cn/out" | head -n 1 | grep -c 'rc 1$')"
  rm -rf "$cn"
else
  printf 'skip  node is not installed, so the node closes check did not run\n'
fi
eq "closes-check.sh runs the node program, and the shell where node is not" "1 1" "$(grep -c 'exec node "$here/closes-check.mjs"' "$root/templates/scripts/ci/closes-check.sh") $(grep -c 'exec sh "$here/closes-check-shell.sh"' "$root/templates/scripts/ci/closes-check.sh")"
