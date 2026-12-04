# The same check in Node: every case above, run through the shell it replaced and
# through the Node program on the same repository, must give the same words and the
# same exit, and the pure parts the same answers on the same text.
section 'the mock check in node says what the shell says'
if command -v node >/dev/null 2>&1; then
  mn=$(mktemp -d)
  (
    cd "$mn" && git init -q -b main && git config user.email t@t && git config user.name t && git config core.autocrlf false
    cp -r "$root/tests/fixtures/mocks/." . && cp "$root/templates/scripts/ci/mock-check.mjs" "$root/templates/scripts/ci/mock-check-shell.sh" "$root/templates/scripts/ci/mock-lib.sh" scripts/ci/
    git add -A && git commit -qm base && git tag start
    case_both() { git checkout -q -b "$1" start; shift; for f in "$@"; do printf 'x\n' >> "$f"; done; git add -A && git commit -qm c; git tag "t-$(git rev-parse --abbrev-ref HEAD)"; }
    case_both with-mock src/app/page.tsx design/mocks/Home.dc.html
    case_both without-mock src/app/page.tsx
    case_both unmapped src/app/about.tsx
    case_both unmocked src/app/settings/debug.tsx
    case_both gen src/app/page.tsx design/mocks/gen_screens.py
    case_both two src/app/page.tsx src/app/settings/a.tsx src/app/settings/b.tsx
    git checkout -q -b tip start && printf '# keep\n<title>\n' > scripts/ci/mock-tooltip-allow.txt && git add -A && git commit -qm allow && git tag allowed
    printf '<button title="Water">W</button>\n<script>el.title = "x"</script>\n<!-- title="y" -->\n<title>Garden</title>\n' >> design/mocks/Home.dc.html && git commit -qam tip
    git checkout -q main
    for i in 1 2 3; do printf '%s\n' "$i" >> src/app/page.tsx; git commit -qam "ui $i"; done
    # one case: the node program's answer on a line, then the shell's (git's own noise left out)
    both() {
      b_label=$1; shift
      for b_impl in "node scripts/ci/mock-check.mjs" "sh scripts/ci/mock-check-shell.sh"; do
        b_out=$($b_impl "$@" 2>&1); b_rc=$?
        printf '%s %s rc %s\n' "$b_label" "$(printf '%s\n' "$b_out" | grep -v "^fatal:\|^Use '--'\|^'git <command>" | tr '\n' '|')" "$b_rc"
      done
    }
    for t in with-mock without-mock unmapped unmocked gen two; do both "$t" start "t-$t"; done
    SPEC_TEXT="$(printf 'T\nMock: unchanged, a label fix')" both escape start t-without-mock
    both tip allowed tip
    both stale --stale
    both badrange nosuchbase nosuchhead
  ) > "$mn.out" 2>&1
  mn_n=0; mn_same=0
  # lines come in pairs: the node answer, then the shell's
  while IFS= read -r mn_a && IFS= read -r mn_b; do
    mn_n=$((mn_n + 1))
    [ "$mn_a" = "$mn_b" ] && mn_same=$((mn_same + 1))
    [ "$mn_a" = "$mn_b" ] || printf 'differs:\n  node:  %s\n  shell: %s\n' "$mn_a" "$mn_b"
  done < "$mn.out"
  eq "each of the mock check's cases gives the same words and exit as the shell" "$mn_n" "$mn_same"
  eq "and there were cases to compare" "yes" "$([ "$mn_n" -ge 10 ] && echo yes || echo no)"
  eq "the pure parts answer alike: lines, header, matches, escape, stale order, tips" "same" "$(node "$root/tests/mock-node-compare.mjs" "$root" 2>&1 | head -n 3)"
else
  printf 'skip  node is not installed, so the node mock check did not run\n'
fi
