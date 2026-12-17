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
