section 'a change is held for a read only by words about itself (drive, #4729)'
. "$root/scripts/drive/round-state-lib.sh"
# Maya's rooftop-garden app: a change that lists work it did not do, and says that work waits for the owner's read, is not held itself.
hw_pr_a='{"title":"Add the watering schedule","body":"Not done here:\n- The frost alerts, which wait for the owner'"'"'s read of the spec.\nThe sprinkler page said that work waits for the owner'"'"'s read."}'
hw_pr_b='{"title":"Design: the bed board","body":"This design is held for the owner'"'"'s read. Closes #5"}'
hw_pr_c='{"title":"Draft of the planting stories","body":"A draft for the owner'"'"'s read."}'
hw_pr_d='{"title":"Fix the seed list","body":"Plain fix. Closes #3"}'
eq "the plan and the approval read the same wording rule" "yes yes" "$(grep -q 'hold_words' "$root/scripts/drive/pr-read-lib.sh" && echo yes) $(grep -q 'hold_words' "$root/scripts/drive/round-state-lib.sh" && echo yes)"
eq "the old any-sentence wording is gone from the plan's read" "0" "$(grep -c "(held|waits?) for (the )?(owner|builder|your)('\"'\"'s)? read" "$root/scripts/drive/pr-read-lib.sh")"
eq "a hold read from wording says the words it read" "1" "$(grep -c 'read from its description' "$root/scripts/drive/pr-read-lib.sh")"
if command -v jq >/dev/null 2>&1; then
  hw() { printf '%s' "$1" | jq -r "$HOLD_WORDS_JQ_DEF"'hold_words'; }
  eq "a list of work not done that mentions a read is no hold" "" "$(hw "$hw_pr_a")"
  eq "a design that says it is held for the owner's read is held, with its words" "This design is held for the owner's read" "$(hw "$hw_pr_b")"
  eq "a draft for the owner's read is held" "A draft for the owner's read." "$(hw "$hw_pr_c")"
  eq "a plain fix is not held" "" "$(hw "$hw_pr_d")"
fi

# An answered question ends a hold read only from wording (#4781). Maya's change 12 closes issue 5.
. "$root/scripts/drive/answers-lib.sh"; . "$root/templates/scripts/ci/ask-lib.sh"; . "$root/templates/scripts/ci/held-ask-lib.sh"; . "$root/scripts/drive/stale-hold-lib.sh"
wa_ask='<!-- sipnship-held-ask #12 -->\nShould this change go into your project?'
wa_yes='Builder answer: #5 choice 1 by maya'
wa_no='Builder answer: #5 choice 2 by maya'
wa() { wa_text=$1; stale_comments_now() { printf '%s\n' "$wa_text"; }; words_hold_cleared 12 5; }
eq "a question with an approval after it ends the wording hold" "yes" "$(wa "$(printf '%s\n%s' "$wa_ask" "$wa_yes")")"
eq "a question not yet answered keeps the wording hold" "no" "$(wa "$wa_ask")"
eq "a request for changes keeps the wording hold" "no" "$(wa "$(printf '%s\n%s' "$wa_ask" "$wa_no")")"
eq "a newer question after the approval holds it again" "no" "$(wa "$(printf '%s\n%s\n%s' "$wa_ask" "$wa_yes" "$wa_ask")")"
stale_comments_now() { printf '%s\n' "$wa_ask"; printf '%s\n' "$wa_yes"; }
eq "the approval's lines: a words hold with an answer is no hold" "12	no	5	" "$(pull_lines_settle "$(printf '12\twords\t5\t')")"
eq "the approval's lines: a words hold with no answer stays held" "13	yes	6	" "$(pull_lines_settle "$(printf '13\twords\t6\t')")"
eq "the approval's lines: a label hold is left as it is" "14	yes	5	" "$(pull_lines_settle "$(printf '14\tyes\t5\t')")"
eq "the plan's read clears the wording hold on an answer" "1" "$(grep -c 'words_hold_cleared' "$root/scripts/drive/pr-read-lib.sh")"
