section 'runs_on_diff_changed (#2937: a change that moves which machines a build asks for)'
eq "an added runs-on line is a change" "yes" "$(. "$root/templates/scripts/ci/queue/choose.sh"; runs_on_diff_changed '+    runs-on: [self-hosted, gpu]')"
eq "a removed runs-on line is a change" "yes" "$(. "$root/templates/scripts/ci/queue/choose.sh"; runs_on_diff_changed '-    runs-on: [self-hosted, windows]')"
eq "an unrelated line in the same workflow is not" "no" "$(. "$root/templates/scripts/ci/queue/choose.sh"; runs_on_diff_changed '+    timeout-minutes: 30')"
eq "what a pull request changed is read from where it left main, so a runs-on line main moved is not counted against it (#3583)" "1 0" "$(grep -c 'diff "origin/\$base\.\.\.refs/queue/pr-\$1" -- \.github/workflows/' "$root/templates/scripts/ci/queue/choose.sh") $(grep -c 'diff "origin/\$base" "refs/queue/pr-\$1" -- \.github/workflows/' "$root/templates/scripts/ci/queue/choose.sh")"
eq "no diff at all is not a change" "no" "$(. "$root/templates/scripts/ci/queue/choose.sh"; runs_on_diff_changed '')"

