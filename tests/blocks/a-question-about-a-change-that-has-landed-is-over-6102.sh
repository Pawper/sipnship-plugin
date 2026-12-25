section 'a question about a change that has landed or closed is over (drive, #6102)'
# Maya's rooftop-garden app: the drive asked whether pull request 40 should go in. It landed in a batch, which leaves it
# closed, and nobody could answer the question any more, so the work behind it never started.
ho_d=$(mktemp -d); mkdir -p "$ho_d/bin"
. "$root/templates/scripts/ci/ask-lib.sh"; . "$root/templates/scripts/ci/held-ask-lib.sh"
ho_ask=$(held_ask 40 'Bed map' 'https://example.test/pull/40' | awk '{ printf "%s%s", (NR > 1 ? "\\n" : ""), $0 }')  # one comment a line, as the drive reads it
. "$root/scripts/drive/left-lib.sh"; . "$root/scripts/drive/held-over-lib.sh"
eq "the open question about a held change is read by its mark" "40" "$(held_over_pull "$ho_ask")"
eq "an answered one is not open" "" "$(held_over_pull "$(printf '%s\nBuilder answer: #11 choice 1 by maya' "$ho_ask")")"
eq "a later question about something else is left to stand" "" "$(held_over_pull "$(printf '%s\nWhich bed first?\\n1. The north one: sooner tomatoes. Recommended.' "$ho_ask")")"
eq "and so are later steps for the builder" "" "$(held_over_pull "$(printf '%s\nInstructions:\\n1. Plug in the pump.' "$ho_ask")")"
eq "the withdrawal reads as nothing asked" "no" "$(ask_open_in "$(printf '%s\n%s' "$ho_ask" "$(held_over_words 40)")")"
cat > "$ho_d/bin/gh" <<'FAKE'
#!/bin/sh
case "$*" in
  *pulls/40\ *) echo "$HO_STATE" ;;
  *issues/1[12]/comments*) cat "$HO_DIR/ask" ;;
esac
exit 0
FAKE
chmod +x "$ho_d/bin/gh"
printf '%s\n' "$ho_ask" > "$ho_d/ask"
printf 'issue\t11\tShow the bed map\tstate:ready\t2026-12-04T09:00:00Z\tb\tsrc/beds.ts\tsrc/beds.ts\nissue\t12\tSeed list\tstate:waiting-on-owner\t2026-12-04T09:00:00Z\tb\tsrc/seeds.ts\tsrc/seeds.ts\n' > "$ho_d/facts.tsv"
ho_plan() { ( cd "$ho_d" && rm -rf .scratch && HO_DIR="$ho_d" HO_STATE="$1" PATH="$ho_d/bin:$PATH" PLAN_SECONDS=150 PLAN_SOFT_SECONDS=100000 PLAN_LATE_SECONDS=100000 PLAN_PUBLISH=no timeout 120 sh "$root/scripts/drive/plan.sh" --fast --dry-run --facts "$ho_d/facts.tsv" 2>/dev/null ); }
ho_out=$(ho_plan closed)
eq "the change gone: the ready issue is not held on the question and is proposed" "0 1" "$(printf '%s\n' "$ho_out" | grep -c '^hold 11.*Waits on your answer') $(printf '%s\n' "$ho_out" | grep -c '^[0-9]*\. *dispatch.*11')"
eq "the issue still Waiting on you is said to be Ready again, and proposed" "1 yes" "$(printf '%s\n' "$ho_out" | grep -c '^stale: #12 .*back to Ready') $(printf '%s\n' "$ho_out" | grep -q '^[0-9]*\. *dispatch.*12' && echo yes)"
eq "and nothing more is proposed about its old question" "0" "$(printf '%s\n' "$ho_out" | grep -cE '(unasked|ask-fix|mark-waiting) 12')"
ho_out=$(ho_plan open)
eq "the change still open and held: both stay a wait" "1 0 0" "$(printf '%s\n' "$ho_out" | grep -c '^hold 11.*Waits on your answer') $(printf '%s\n' "$ho_out" | grep -c '^stale: #12 ') $(printf '%s\n' "$ho_out" | grep -c '^[0-9]*\. *dispatch.*1[12]')"
ho_wrote=$( (app_post_note_text() { echo "note $1 $3"; }; stale_put_state() { echo "state $*"; }; held_over_apply "$(printf 'stale\t12\tapproved\t40\tSeed list')") )
eq "a real look withdraws the question on the issue and sets it Ready" "1 1 1" "$(printf '%s\n' "$ho_wrote" | grep -c '^stale: #12') $(printf '%s\n' "$ho_wrote" | grep -c '^note 12 the drive') $(printf '%s\n' "$ho_wrote" | grep -c '^state 12 waiting-on-owner ready')"
rm -rf "$ho_d"
