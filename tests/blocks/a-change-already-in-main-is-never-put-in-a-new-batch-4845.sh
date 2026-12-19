section 'a change another batch has already landed is never put in a new batch (#4845)'
# Two changes of one batch landed at 1:56 AM and, a minute later, a new batch took them in with six others: GitHub still showed
# them open, and merging a head main already holds is a merge that does nothing, so they went in and the batch was closed
# for them two minutes later. Here main already holds change 12 while GitHub still says it is open; the batch is asked for
# 12 and 14 and must take only 14, with nothing closed.
. "$root/tests/prove-once-sandbox.sh"
b4845=$(pwd)/.scratch/landed-4845.$$
mkdir -p "$b4845"
pos_setup "$b4845" >/dev/null 2>&1
pos_pr "$b4845" 12 src/beds.ts 'export const beds = 4;' 'Water the rooftop beds on a timer' >/dev/null
pos_pr "$b4845" 14 docs/beds.md 'The beds, watered.' 'Say how the beds are watered' >/dev/null
printf 'checks\tsuccess\nclassify\tsuccess\napp\tsuccess\nscreens\tsuccess\ntests (web)\tsuccess\nCI passed\tsuccess\n' > "$b4845/gh/checks-batch"
: > "$b4845/gh/open-list"; : > "$b4845/gh/calls"
# another batch lands change 12 on main, as a merge commit does, and GitHub has not yet marked it merged
git -C "$b4845/seed" checkout -q main
git -C "$b4845/seed" -c user.name=Queue -c user.email=queue@example.com merge -q --no-ff -m "Merge PR #12 into batch-2026-12-18-0156" maya/pr-12
git -C "$b4845/seed" push -q "$b4845/origin.git" HEAD:refs/heads/main
b4845_out=$(QUEUE_IN_DRAIN=1 pos_queue "$b4845" --batch 12 14)
eq "a change main already holds is not merged into the new batch" "0" "$(printf '%s\n' "$b4845_out" | grep -c '^#12 merged into the batch')"
eq "it is said to be left out, and why, in plain words" "1" "$(printf '%s\n' "$b4845_out" | grep -c '^#12 skipped: already in main')"
eq "no batch is closed for it" "0" "$(grep -c 'state=closed' "$b4845/gh/calls" || true)"
eq "the other change still lands" "yes" "$(if [ "$(pos_landed "$b4845" 14)" = yes ] || grep -q 'pulls/14/merge' "$b4845/gh/calls"; then echo yes; else echo no; fi)"
rm -rf "$b4845"
