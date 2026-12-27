section 'a round is sized by its work, never by free runners (drive)'
. "$root/scripts/drive/drive-lib.sh"; . "$root/scripts/drive/round-lib.sh"; . "$root/scripts/drive/bundle-lib.sh"; . "$root/scripts/drive/guess-lib.sh"; . "$root/scripts/drive/round-sizing-lib.sh"; . "$root/scripts/drive/hold-reasons-lib.sh"; . "$root/scripts/drive/held-round-lib.sh"
. "$root/scripts/drive/round-bound-lib.sh"
rb_t=$(printf '\t')
rb_units=$(printf 'unit\t1\tTint the beds\t\ta.ts\nunit\t2\tWater schedule\t\tb.ts\nunit\t3\tFaster frost alerts\t\tc.ts\nunit\t4\tSeed list\t\td.ts\nunit\t5\tPhoto upload\t\te.ts\nunit\t6\tBed labels\t\tf.ts\n')
rb_round=$(printf 'dispatch 1\tTint\nstop: proposal ready for approval\n')
# Six ready units with no conflict and no runner free: all start, up to the limit.
eq "six conflict-free units start together when the limit allows, whatever the runners" "6" "$(apply_units "$rb_round" "$rb_units" "$(round_slots 6 6)" | grep -c '^dispatch ')"
eq "the limit holds the rest, and says it is the limit" "defer 2 unit(s): the limit of 4 agents a round is reached (#5, #6)" "$(apply_units "$rb_round" "$rb_units" "$(round_slots 6 4)" | grep '^defer')"
# The health note is a recommendation: it never changes the round (#2129).
eq "the round is the limit alone, never below one" "6 4 1" "$(round_slots 6 6) $(round_slots 9 4) $(round_slots 0 4)"
eq "no part of the drive can say the computer is busy or halve a round" "0" "$(grep -rlE 'computer is busy|computer_busy' "$root/scripts" "$root/skills" | grep -c .)"
rb_eight=$(printf 'unit\t1\tA\t\ta.ts\nunit\t2\tB\t\tb.ts\nunit\t3\tC\t\tc.ts\nunit\t4\tD\t\td.ts\nunit\t5\tE\t\te.ts\nunit\t6\tF\t\tf.ts\nunit\t7\tG\t\tg.ts\nunit\t8\tH\t\th.ts\n')
eq "with eight units and a limit of five, the two asked-for ones start first, in the order asked" "dispatch 7 dispatch 6 dispatch 1 dispatch 2 dispatch 3" "$(apply_units "$rb_round" "$rb_eight" 5 "" "" "7 6" | awk -F'\t' '/^dispatch / { printf "%s%s", (n++ ? " " : ""), $1 }')"
eq "the units the limit leaves out say the limit and that they start as one finishes" "hold: 4 | why: The limit of 5 agents a round is reached; it starts as soon as one finishes
hold: 5 | why: The limit of 5 agents a round is reached; it starts as soon as one finishes
hold: 8 | why: The limit of 5 agents a round is reached; it starts as soon as one finishes" "$(deferred_holds "$(apply_units "$rb_round" "$rb_eight" 5 "" "" "7 6" | grep '^defer')" | sort)"
# Two issues on one file are one unit.
eq "two issues on one file are one unit" "unit	12 14	Water the beds | Remind me before a frost night	both change src/schedule.ts	src/schedule.ts" "$(plan_units "$(printf '12\tWater the beds\tsrc/schedule.ts\n14\tRemind me before a frost night\tsrc/schedule.ts\n')" "" | sed -n 1p)"
# The sized line says what bounded the round.
eq "the sized words name the ready, the started and what held the rest" "6 ready units free of conflict, 4 started; the limit of 4 agents a round held 2" "$(sized_words 6 4 4 5 0)"
eq "no runner online: checks wait and the round still starts" "2 ready units free of conflict, 2 started; no build machine is online, so checks wait until one is" "$(sized_words 2 2 4 0 0)"
eq "a runner count that could not be read says nothing about runners" "1 ready unit free of conflict, 1 started" "$(sized_words 1 1 4 '' 0)"
eq "pull requests GitHub returned half read are said in the sized words" "1 ready unit free of conflict, 1 started; GitHub could not be read for 2 pull requests, left out this round" "$(sized_words 1 1 4 5 2)"
eq "the words never name a free runner" "0" "$(sized_words 6 4 4 5 0 | grep -c 'free runner')"
eq "a deferred unit's hold carries the limit" "hold: 5 6 | why: The limit of 4 agents a round is reached; it starts as soon as one finishes" "$(deferred_holds "$(printf 'defer 1 unit(s): the limit of 4 agents a round is reached (#5 6)\n')")"

# A pull request GitHub returned half read: an empty head commit is left out, with no shell error.
. "$root/scripts/drive/stale-lib.sh"
rb_out=$(snapshot=$(printf 'pr\t18\tFrost alerts\tred\tmergeable\tapp\n'); tab=$(printf '\t'); us=$(printf '\037')
  gh() { case "$*" in *pulls?state=open*) printf '18\0371-frost\037\037\037\037\037\n' ;; *pulls/18*) printf '\t\n' ;; esac; }
  cond_get() { gh "$@"; }  # #3203's conditional read, stood in for here: this case is about a half-read pull request, not caching
  service_plan_reads() { :; }
  plan_say() { :; }
  . "$root/scripts/drive/open-change-lib.sh"; . "$root/scripts/drive/pr-read-lib.sh"
  read_open_pull_requests 2>&1; printf 'unread=%s\n' "$unread_prs"; printf 'left=%s\n' "$(printf '%s\n' "$snapshot" | grep -c '^pr')")
eq "an empty head commit is said in one plain line and the pull request is left out" "could not read pull request 18 from GitHub this round, so it is left out of the round's goals
unread=1
left=0" "$(printf '%s\n' "$rb_out" | grep -v '^$')"
eq "a half-read pull request prints no shell error" "0" "$(printf '%s\n' "$rb_out" | grep -ci 'syntax error\|not found\|bad substitution')"

block_end

