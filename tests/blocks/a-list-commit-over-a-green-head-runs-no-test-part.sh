section 'a list commit over a green head runs no test part'
# The queue's commit that makes the generated template lists, over a head whose required check passed (#4540): the pull
# request's own run leaves the test parts out and still runs the quick checks, and the landing audit says why instead of
# calling the parts skipped. gh is stood in; the sample change adds the rooftop-garden app's frost-alert script.
. "$root/templates/scripts/ci/lib.sh"; . "$root/templates/scripts/ci/gate-lib.sh"; . "$root/templates/scripts/ci/required-parts-lib.sh"
. "$root/templates/scripts/ci/queue/line-read.sh"
lc_lists='plugin/shipped-manifest.json plugin/templates/KNOWN.txt'
lc_tpl='plugin/templates/a/frost.sh'

# The pure decision.
eq "one parent, only the two lists, the parent's check passed, not behind: carried" "yes" "$(lists_carry_decide 1 "$lc_lists" success 0)"
eq "one list alone is enough" "yes" "$(lists_carry_decide 1 plugin/templates/KNOWN.txt success 0)"
eq "the template itself in the diff: run in full" "no" "$(lists_carry_decide 1 "$lc_lists $lc_tpl" success 0)"
eq "another file beside the lists: run in full" "no" "$(lists_carry_decide 1 "$lc_lists README.md" success 0)"
eq "no file at all: run in full" "no" "$(lists_carry_decide 1 '' success 0)"
eq "a merge commit (two parents), a conflict resolution included: run in full" "no" "$(lists_carry_decide 2 "$lc_lists" success 0)"
eq "the parent's check failed, was skipped or is unknown: run in full" "no no no no" "$(lists_carry_decide 1 "$lc_lists" failure 0) $(lists_carry_decide 1 "$lc_lists" skipped 0) $(lists_carry_decide 1 "$lc_lists" '' 0) $(lists_carry_decide 1 "$lc_lists" success '')"
eq "a head behind its base: run in full" "no" "$(lists_carry_decide 1 "$lc_lists" success 3)"
eq "the old manifest's home is not a list here: run in full" "no" "$(lists_carry_decide 1 'packages/service/src/shipped-manifest.generated.ts' success 0)"

# What the run reads from GitHub, stood in. The commit's files, the parent's check runs and how far behind the base it is.
lc_gh_files=$lc_lists; lc_gh_parents=1; lc_gh_state=success; lc_gh_behind=0; lc_gh_fail=""
gh() {
  [ -z "$lc_gh_fail" ] || return 1
  case "$*" in
    *"check-runs"*) printf 'checks\tcompleted\tsuccess\nCI passed\tcompleted\t%s\n' "$lc_gh_state" ;;
    *"/compare/"*) printf '%s\n' "$lc_gh_behind" ;;
    *"/commits/"*) printf '%s\t%s\t%s\n' "$lc_gh_parents" "aaaaaaaaaaaaaaaaaaaa" "$lc_gh_files" ;;
  esac
}
eq "the queue's list commit over a green head: carried, naming the head under it" "yes aaaaaaaaaaaaaaaaaaaa" "$(lists_carry headsha main)"
eq "its test parts are left out of the matrix, though the run is a full one" "no" "$(parts_run_decide yes 'other tests' '!own-run tests' carry)"
eq "without the word, the same run keeps its parts, as always" "yes" "$(parts_run_decide yes 'other' '!own-run tests')"
lc_gh_files="$lc_lists $lc_tpl"
eq "the change's own commit, with the template in it, is read in full" "no" "$(lists_carry headsha main)"
lc_gh_files=$lc_lists; lc_gh_state=failure
eq "a parent whose check failed is read in full" "no" "$(lists_carry headsha main)"
lc_gh_state=success; lc_gh_behind=2
eq "a head behind main is read in full" "no" "$(lists_carry headsha main)"
lc_gh_behind=0; lc_gh_fail=1
eq "a read GitHub refuses is read in full, never carried" "no" "$(lists_carry headsha main)"
lc_gh_fail=""
eq "no head or no base named: read in full" "no no" "$(lists_carry '' main) $(lists_carry headsha '')"
unset -f gh

# The landing audit: a head with no test part says why, in plain words.
eq "the audit's reason names the head under it and says the quick checks still check the lists" "its test parts were left out on purpose: this head only makes the generated template lists over aaaaaaaaaaaa, whose checks passed, and its own quick checks still check the lists" "$(lists_carry_say aaaaaaaaaaaaaaaaaaaa)"

# The landing audit itself (line_parts_say): a part the head lacks is said, unless the head is the list commit over a green one.
lc_rules='!parts other web=npx vitest run packages/web
other plugin/*'
lc_runs=$(printf 'checks\tsuccess\nCI passed\tsuccess')
eq "a part the head lacks is said as before when no head is named" "1" "$(line_parts_say other "$lc_rules" "$lc_runs" 2>/dev/null | grep -c '^web:')"
gh() { case "$*" in *check-runs*) printf 'checks\tcompleted\tsuccess\nCI passed\tcompleted\tsuccess\n' ;; */compare/*) echo 0 ;; */commits/*) printf '1\taaaaaaaaaaaaaaaaaaaa\tplugin/templates/KNOWN.txt plugin/shipped-manifest.json\n' ;; esac; }
eq "for the list commit over a green head, no part is missing, and the reason is said" "0 1" "$(line_parts_say other "$lc_rules" "$lc_runs" headsha main 2>/dev/null | grep -c '^web:') $(line_parts_say other "$lc_rules" "$lc_runs" headsha main 2>&1 >/dev/null | grep -c 'left out on purpose')"
gh() { case "$*" in *check-runs*) printf 'checks\tcompleted\tsuccess\nCI passed\tcompleted\tsuccess\n' ;; */compare/*) echo 0 ;; */commits/*) printf '1\taaaaaaaaaaaaaaaaaaaa\tplugin/templates/a/frost.sh plugin/templates/KNOWN.txt\n' ;; esac; }
eq "with the template in the commit the part is still missing" "1" "$(line_parts_say other "$lc_rules" "$lc_runs" headsha main 2>/dev/null | grep -c '^web:')"
unset -f gh

# With the runner line on (#4615): the parent's "CI passed" is green by handing over, which proves "checks" alone, so the
# parent carries only on the line's own words for the parts the change needs. gh is stood in again: the parent's runs left to
# the line, its words by commit.
lc_left=$(printf 'classify\tcompleted\tskipped\nchecks\tcompleted\tskipped\nCI passed\tcompleted\tsuccess\n')
lc_words_parent=$(printf 'CI part: web\tsuccess'); lc_words_fail=""
gh() {
  [ -z "$lc_words_fail" ] || return 1
  case "$*" in
    *"/aaaaaaaaaaaaaaaaaaaa/statuses"*) printf '%s\n' "$lc_words_parent" ;;
    *"check-runs"*) printf '%s\n' "$lc_left" ;;
    *"/compare/"*) echo 0 ;;
    *"/commits/"*) printf '1\taaaaaaaaaaaaaaaaaaaa\tplugin/templates/KNOWN.txt plugin/shipped-manifest.json\n' ;;
  esac
}
eq "a parent that handed over, no parts named by the caller: run in full" "no" "$(lists_carry headsha main)"
eq "a parent that handed over, every part it needs passed in the line's words: carried" "yes aaaaaaaaaaaaaaaaaaaa" "$(lists_carry headsha main other "$lc_rules" parts)"
lc_words_parent=$(printf 'CI part: web\tpending')
eq "a part still waiting: nothing carried" "no" "$(lists_carry headsha main other "$lc_rules" parts)"
lc_words_parent=$(printf 'CI part: web\tfailure')
eq "a part failed: nothing carried" "no" "$(lists_carry headsha main other "$lc_rules" parts)"
lc_words_parent=""
eq "no word of the part at all: nothing carried" "no" "$(lists_carry headsha main other "$lc_rules" parts)"
lc_words_parent=$(printf 'CI part: web\tsuccess'); lc_words_fail=1
eq "words that cannot be read: nothing carried" "no" "$(lists_carry headsha main other "$lc_rules" parts)"
lc_words_fail=""
lc_left=$(printf 'classify\tcompleted\tsuccess\nchecks\tcompleted\tsuccess\nCI passed\tcompleted\tsuccess\n')
lc_words_parent=""
eq "with the line off (a run that really ran), as always: carried with nothing named" "yes aaaaaaaaaaaaaaaaaaaa" "$(lists_carry headsha main)"
lc_left=$(printf 'classify\tcompleted\tskipped\nchecks\tcompleted\tskipped\nCI passed\tcompleted\tsuccess\n')
lc_empty="${TMPDIR:-/tmp}/lc-none.$$"; mkdir -p "$lc_empty"
eq "a parent that handed over where the line's reader is not at hand: run in full" "no" "$( cd "$lc_empty" && unset -f line_left_lines line_parts_proof && here=$lc_empty && lists_carry headsha main other "$lc_rules" parts )"
rmdir "$lc_empty" 2>/dev/null || true
# The queue's own reader: the head's own words are missing the part, the parent's decide.
lc_head_runs=$(printf 'classify\tcompleted\tskipped\nchecks\tcompleted\tskipped\nCI passed\tcompleted\tsuccess\n')
lc_words_parent=$(printf 'CI part: web\tsuccess')
eq "the audit: the parent proved the part, so none is missing" "0" "$(line_parts_say other "$lc_rules" "$lc_head_runs" headsha main 2>/dev/null | grep -c '^web:')"
lc_words_parent=$(printf 'CI part: web\tpending')
eq "the audit: the parent's part is waiting, so it is still missing" "1" "$(line_parts_say other "$lc_rules" "$lc_head_runs" headsha main 2>/dev/null | grep -c '^web:')"
unset -f gh
unset lc_left lc_head_runs lc_words_parent lc_words_fail lc_empty
