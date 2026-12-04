section 'classify_paths'
rules=$(cat "$root/templates/scripts/ci/classes.txt")
eq "app" "app" "$(classify_paths 'src/a.ts' "$rules")"
eq "deep path under src" "app" "$(classify_paths 'src/deep/er/a.ts' "$rules")"
eq "docs" "docs" "$(classify_paths 'README.md' "$rules")"
eq "a status stub is status, not docs" "status" "$(classify_paths 'status/stubs/a.md' "$rules")"
eq "workflow is ci" "ci" "$(classify_paths '.github/workflows/ci.yml' "$rules")"
eq "several classes, sorted, unique" "app docs tests" "$(classify_paths 'src/a.ts
docs/x.md
tests/a_test.py
src/b.ts' "$rules")"
eq "unknown path is other" "other" "$(classify_paths 'weird.bin' "$rules")"
eq "Windows separators are fine" "app" "$(classify_paths 'src\a.ts' "$rules")"
eq "empty input, no classes" "" "$(classify_paths '' "$rules")"

