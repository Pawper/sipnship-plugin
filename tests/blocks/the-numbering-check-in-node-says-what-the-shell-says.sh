# The numbering check in Node (#5363): every case, run through the shell it replaced and through the Node program on
# the same repository, gives the same words and the same exit.
section 'the numbering check in node says what the shell says'
if command -v node >/dev/null 2>&1; then
  nn=$(mktemp -d)
  (
    cd "$nn" && git init -q -b main && git config user.email t@t && git config user.name t && git config core.autocrlf false
    mkdir -p scripts/ci .claude docs m specs/001-beds
    cp "$root/templates/scripts/ci/numbering-check.mjs" "$root/templates/scripts/ci/numbering-check-shell.sh" "$root/templates/scripts/ci/numbering-lib.sh" scripts/ci/
    # CRLF lines, a comment, a kind with no glob, and a last line with no newline.
    printf '# kinds\r\nmigration m/*.sql\r\n\r\nlonely\r\nspec specs/*/spec.md\ndecision docs/brief.md D\nstep docs/steps.md ST-' > .claude/numbering.txt
    printf 'docs/tasks.md\n# a comment\n\n' > scripts/ci/task-files.txt
    printf 'a\n' > m/0001_a.sql; printf 'a\n' > specs/001-beds/spec.md
    printf '| D1 | water |\n' > docs/brief.md; printf -- '- ST-1 dig\n' > docs/steps.md; printf 'Tasks\n' > docs/tasks.md
    git add -A && git commit -qm base && git tag start
    case_of() { git checkout -q -b "$1" start; "$2"; git add -A && git commit -qm c; git tag "t-$1"; }
    fine() { printf 'b\n' > m/0002_b.sql; printf '## #12 Water the beds\n' >> docs/tasks.md; }
    files() { printf 'b\n' > m/1_b.sql; printf 'c\n' > m/0007_c.sql; printf 'd\n' > m/7_d.sql; }
    folders() { mkdir -p specs/001-soil && printf 'b\n' > specs/001-soil/spec.md; }
    ids() { printf '## D9 soil\n- **D9** again\n| D1 | twice |\n| D2x | no |\n(D1) mentioned\n' >> docs/brief.md; }
    long() { printf '## ST-10 a\n## ST-10 b\n## ST-2 c\n## ST-2 d\n' >> docs/steps.md; }
    one_task() { printf '## 14. Add the gauge\n' >> docs/tasks.md; }
    tasks() { printf '## 14. Add the gauge\r\n- [ ] 7: Fix the timer\nT12) Rename\n++ 3. not read\nSome 3. prose\n' >> docs/tasks.md; }
    for c in fine files folders ids long one_task tasks; do case_of "$c" "$c"; done
    git checkout -q main
    # one case: the node program's answer on a line, then the shell's (git's own noise left out)
    both() {
      b_label=$1; shift
      for b_impl in "node scripts/ci/numbering-check.mjs" "sh scripts/ci/numbering-check-shell.sh"; do
        b_out=$($b_impl "$@" 2>&1); b_rc=$?
        printf '%s %s rc %s\n' "$b_label" "$(printf '%s\n' "$b_out" | grep -v "^fatal:\|^Use '--'\|^'git <command>\|^usage:" | tr '\n' '|')" "$b_rc"
      done
    }
    for t in fine files folders ids long one_task tasks; do both "$t" start "t-$t"; done
    # Numbers already doubled on the base are its own cleanup, not the change's.
    for t in files folders ids long; do both "old-$t" "t-$t" "t-$t"; done
    both badhead start nosuchhead
    git checkout -q t-files
    both defaults
    rm scripts/ci/task-files.txt
    both no-task-files start t-tasks
    rm .claude/numbering.txt
    both no-kinds start t-files
  ) > "$nn.out" 2>&1
  nn_n=0; nn_same=0
  # lines come in pairs: the node answer, then the shell's
  while IFS= read -r nn_a && IFS= read -r nn_b; do
    nn_n=$((nn_n + 1))
    [ "$nn_a" = "$nn_b" ] && nn_same=$((nn_same + 1))
    [ "$nn_a" = "$nn_b" ] || printf 'differs:\n  node:  %s\n  shell: %s\n' "$nn_a" "$nn_b"
  done < "$nn.out"
  eq "each of the numbering check's cases gives the same words and exit as the shell" "$nn_n" "$nn_same"
  eq "and there were cases to compare" "yes" "$([ "$nn_n" -ge 15 ] && echo yes || echo no)"
  eq "two files with one number fail in node too" "yes" "$(grep -q '^files .*share the number 0007: 0007_c.sql 7_d.sql.* rc 1$' "$nn.out" && echo yes || echo no)"
  eq "an ID kind with a longer prefix, on a last line with no newline, is checked" "yes" "$(grep -q '^long .*defines ST-2 ST-10 twice.* rc 1$' "$nn.out" && echo yes || echo no)"
  rm -rf "$nn" "$nn.out"
else
  printf 'skip  node is not installed, so the node numbering check did not run\n'
fi
eq "numbering-check.sh runs the node program, and the shell where node is not" "1 1" "$(grep -c 'exec node "$here/numbering-check.mjs"' "$root/templates/scripts/ci/numbering-check.sh") $(grep -c 'exec sh "$here/numbering-check-shell.sh"' "$root/templates/scripts/ci/numbering-check.sh")"
