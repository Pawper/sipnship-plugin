section 'rerun-free classes'
rules=$(cat "$root/templates/scripts/ci/classes.txt")
eq "the directive names the classes" "docs specs status" "$(rerun_free_classes "$rules")"
eq "no directive, nothing" "" "$(rerun_free_classes 'app src/*')"
eq "the directive is not a class" "app" "$(classify_paths 'src/a.ts' '!rerun-free docs
app src/*')"
eq "main moved only in a free class, no re-run" "no" "$(needs_rerun 'app specs' 'specs docs' 'docs specs status')"
eq "main moved in a free class and the app, re-run" "yes" "$(needs_rerun 'app specs' 'specs app' 'docs specs status')"
eq "ci on main still re-runs" "yes" "$(needs_rerun 'app' 'docs ci' 'docs specs status')"
eq "other on main still re-runs" "yes" "$(needs_rerun 'app' 'docs other' 'docs specs status')"
eq "a spec class" "specs" "$(classify_paths 'specs/sign-in/spec.md' "$rules")"

