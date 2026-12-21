# The spec check in Node (#3816): every case, run through the shell it replaced and through the Node program on
# the same repository, gives the same words and the same exit.
section 'the spec check in node says what the shell says'
if command -v node >/dev/null 2>&1; then
  sn=$(mktemp -d)
  (
    cd "$sn" && git init -q -b main && git config user.email t@t && git config user.name t && git config core.autocrlf false
    mkdir -p scripts/ci && cp "$root/templates/scripts/ci/spec-check.mjs" "$root/templates/scripts/ci/spec-check-shell.sh" "$root/templates/scripts/ci/lib.sh" scripts/ci/
    printf 'x\n' > README.md; git add -A && git commit -qm base && git tag start
    case_of() { git checkout -q -b "$1" start; shift; for f in "$@"; do mkdir -p "$(dirname "$f")"; printf 'x\n' >> "$f"; done; git add -A && git commit -qm c; git tag "t-$(git rev-parse --abbrev-ref HEAD)"; }
    case_of docs README.md
    case_of src-alone src/water.ts
    case_of src-spec src/water.ts specs/water/spec.md
    case_of src-two src/water.ts specs/water/spec.md specs/soil/spec.md
    case_of constitution src/water.ts specs/constitution.md
    case_of pkg packages/app/index.ts
    git checkout -q main
    # one case: the node program's answer on a line, then the shell's (git's own noise left out)
    both() {
      b_label=$1; shift
      for b_impl in "node scripts/ci/spec-check.mjs" "sh scripts/ci/spec-check-shell.sh"; do
        b_out=$($b_impl "$@" 2>&1); b_rc=$?
        printf '%s %s rc %s\n' "$b_label" "$(printf '%s\n' "$b_out" | grep -v "^fatal:\|^Use '--'\|^'git <command>\|^usage:" | tr '\n' '|')" "$b_rc"
      done
    }
    for t in docs src-alone src-spec src-two constitution pkg; do SPEC_TEXT='Water the beds' both "$t" start "t-$t"; done
    both unset start t-src-alone
    SPEC_TEXT="$(printf 'Water the beds\nSpec: specs/water')" both named start t-src-alone
    SPEC_TEXT='see specs/water/spec.md' both mention start t-src-alone
    SPEC_TEXT='Inspec:x' both glued start t-src-alone
    SPEC_TEXT='x' both badrange nosuchbase nosuchhead
    printf '# roots\n  packages/  \n\napps//\n' > scripts/ci/spec-roots.txt
    SPEC_TEXT='x' both roots-pkg start t-pkg
    SPEC_TEXT='x' both roots-src start t-src-alone
    for impl in "node scripts/ci/spec-check.mjs" "sh scripts/ci/spec-check-shell.sh"; do
      out=$(printf 'packages\\app\\a.ts\r\nspecs/soil/x.md\n' | SPEC_TEXT=x $impl 2>&1); printf 'stdin %s rc %s\n' "$(printf '%s' "$out" | tr '\n' '|')" "$?"
    done
  ) > "$sn.out" 2>&1
  sn_n=0; sn_same=0
  # lines come in pairs: the node answer, then the shell's
  while IFS= read -r sn_a && IFS= read -r sn_b; do
    sn_n=$((sn_n + 1))
    [ "$sn_a" = "$sn_b" ] && sn_same=$((sn_same + 1))
    [ "$sn_a" = "$sn_b" ] || printf 'differs:\n  node:  %s\n  shell: %s\n' "$sn_a" "$sn_b"
  done < "$sn.out"
  eq "each of the spec check's cases gives the same words and exit as the shell" "$sn_n" "$sn_same"
  eq "and there were cases to compare" "yes" "$([ "$sn_n" -ge 14 ] && echo yes || echo no)"
  eq "a source change with no spec fails in node too" "yes" "$(grep -q '^src-alone .*belongs to no spec.* rc 1$' "$sn.out" && echo yes || echo no)"
  rm -rf "$sn" "$sn.out"
else
  printf 'skip  node is not installed, so the node spec check did not run\n'
fi
eq "spec-check.sh runs the node program, and the shell where node is not" "1 1" "$(grep -c 'exec node "$here/spec-check.mjs"' "$root/templates/scripts/ci/spec-check.sh") $(grep -c 'exec sh "$here/spec-check-shell.sh"' "$root/templates/scripts/ci/spec-check.sh")"
