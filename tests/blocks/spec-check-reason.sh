section 'spec_check_reason'
eq "a configured root counts as source" "missing" "$(spec_check_reason 'android/app/Main.kt' '' "$(printf 'src/\nandroid/')")"
eq "a root without its slash still counts" "missing" "$(spec_check_reason 'android/app/Main.kt' '' 'android')"
eq "outside every root is not source" "" "$(spec_check_reason 'docs/a.md' '' "$(printf 'src/\nandroid/')")"
eq "the default root is src" "missing" "$(spec_check_reason 'src/a.ts' '')"
eq "the queue names the build when the project has one" "1" "$(grep -c 'build \$d_build' "$mq_all")"
eq "both Deploy paths pass the build id" "2" "$(grep -c 'scripts/ci/build-id.sh HEAD' "$root/templates/.github/workflows/deploy.yml")"
eq "QUEUE.md no longer names --deploy as a flag to pass" "0" "$(grep -c '(`--deploy`, or\|`--deploy` starts' "$root/templates/scripts/ci/QUEUE.md")"
eq "the sync can stage without committing, and leaves project-owned files alone" "2" "$(grep -c 'no_commit=yes\|project-owned.txt; never compared' "$root/scripts/sync/sync-templates.sh")"

eq "src with its spec is fine" "" "$(spec_check_reason 'src/auth.ts
specs/sign-in/spec.md')"
eq "src without a spec is missing" "missing" "$(spec_check_reason 'src/auth.ts
README.md')"
eq "the constitution does not count" "missing" "$(spec_check_reason 'src/auth.ts
specs/constitution.md')"
eq "no src, nothing to check" "" "$(spec_check_reason 'docs/a.md
specs/constitution.md')"
eq "many spec folders warns" "many 2" "$(spec_check_reason 'src/a.ts
specs/sign-in/spec.md
specs/billing/spec.md')"
eq "src that names its spec in the body is fine" "" "$(spec_check_reason 'src/auth.ts' 'Adds the sign-in form.

Spec: specs/sign-in')"
eq "a spec path mentioned in the body counts" "" "$(spec_check_reason 'src/auth.ts' 'See specs/sign-in/spec.md for the flow.')"
eq "a body that names no spec is still missing" "missing" "$(spec_check_reason 'src/auth.ts' 'Adds the sign-in form. Closes #12')"
eq "the constitution named in the body does not count" "missing" "$(spec_check_reason 'src/auth.ts' 'per specs/constitution.md')"

