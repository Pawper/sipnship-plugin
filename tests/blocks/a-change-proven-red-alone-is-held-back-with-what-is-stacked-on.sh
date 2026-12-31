section 'a change proven red alone is held back with what is stacked on it, and red batches in a row stop the queue (queue)'
rr_q="$root/templates/scripts/ci/queue"
. "$root/templates/scripts/ci/batch-lib.sh"; . "$rr_q/rules-serial.sh"; . "$rr_q/rules-red.sh"; . "$rr_q/halve.sh"; . "$rr_q/red.sh"; . "$rr_q/red-with.sh"
rr_dir=$(mktemp -d); rr_t=$(printf '\t')
# The rooftop-garden app: 41 is red alone, 42 is stacked on it, 43 stands apart.
rr_commits=$(printf '41\tc41a c41b\n42\tc41a c41b c42a\n43\tc43a\n')
rr_sus=$(printf '41\tc41b\n')
eq "a change red alone is named a held change by the failing test (1)" "yes" "$(red_blames 'test/water-plan.test.ts > waters the tomatoes at dawn')"
eq "a change stacked on it is stacked (2)" "42${rr_t}41" "$(red_stacked "$rr_commits" "$rr_sus")"
eq "the held change itself is not its own stack, and a change that stands apart is free" "1" "$(red_stacked "$rr_commits" "$rr_sus" | wc -l | tr -d ' ')"
eq "nothing held, nothing stacked" "" "$(red_stacked "$rr_commits" "")"
eq "the card says what failed and that it goes again when pushed" "1" "$(red_held_say 'test/water-plan.test.ts > waters the tomatoes at dawn' | grep -c 'goes again as soon as it is pushed')"
eq "a held-back change's card has no number or file in its words but the failing test" "0" "$(red_held_say 'job tests (shell-1)' | grep -c '#[0-9]')"
eq "a failed check named in the run's lines is a reason even when no log can be read" "job tests (web)" "$(red_failed_checks "$(printf 'checks\tsuccess\ntests (web)\tfailure\nCI passed\tfailure\n')" 'CI passed')"
eq "a run with nothing failed (cancelled, never started) has no reason" "" "$(red_failed_checks "$(printf 'tests (web)\tcancelled\nCI passed\tfailure\n')" 'CI passed')"

# The glue, with gh stood in for by a small GitHub (refs and comments in $rr_dir/gh, shared) and each machine's own
# empty queue folder ($RR_M): what one drain leaves, the next reads, as two build machines would.
rr_gh=$rr_dir/gh; mkdir -p "$rr_gh"
rr_reset() { : > "$rr_gh/refs"; rm -f "$rr_gh"/c-*; printf '%s\n' "$rr_commits" > "$rr_gh/commits"; printf '41\tc41b\n42\tc42a\n43\tc43a\n' > "$rr_gh/heads"; printf 'main1\n' > "$rr_gh/main"; }
rr_run() (
  flaky_dir=$RR_M; mkdir -p "$flaky_dir"; base=main; round=1
  say() { printf '%s\n' "$*" >> "$flaky_dir/said"; }
  git() { case "$*" in *rev-parse*) cat "$rr_gh/main" ;; *) command git "$@" ;; esac; }
  gh_write() { gh "$@"; }
  date() { n=$(cat "$rr_gh/tick" 2>/dev/null || echo 0); n=$((n + 1)); echo $n > "$rr_gh/tick"; echo $n; }
  gh() {
    case "$*" in
      *matching-refs/queue/*) k=$(printf '%s' "$*" | sed 's|.*matching-refs/\(queue/[a-z]*/\).*|refs/\1|'); awk -F'\t' -v p="$k" 'index($1, p) == 1' "$rr_gh/refs" ;;
      *"-X POST"*git/refs*) r=$(printf '%s' "$*" | sed 's|.*-f ref=\([^ ]*\) .*|\1|'); s=$(printf '%s' "$*" | sed 's|.*-f sha=\([^ ]*\).*|\1|'); if grep -q "^$r$(printf '\t')" "$rr_gh/refs"; then return 1; fi; printf '%s\t%s\n' "$r" "$s" >> "$rr_gh/refs" ;;
      *"-X DELETE"*git/refs/*) r=refs/$(printf '%s' "$*" | sed 's|.*git/refs/\(.*\)|\1|'); grep -v "^$r$(printf '\t')" "$rr_gh/refs" > "$rr_gh/refs.n"; mv "$rr_gh/refs.n" "$rr_gh/refs" ;;
      *"pulls?state=open"*) cat "$rr_gh/heads" ;;
      *"/commits"*) n=$(printf '%s' "$*" | sed 's|.*pulls/\([0-9]*\)/commits.*|\1|'); grep "^$n$(printf '\t')" "$rr_gh/commits" | cut -f2 ;;
      *"issues/"*"/comments"*) n=$(printf '%s' "$*" | sed 's|.*issues/\([0-9]*\)/comments.*|\1|'); cat "$rr_gh/c-$n" 2>/dev/null || true ;;
      *"/pulls/"*"--jq .title"*) echo "Water the tomatoes at dawn" ;;
      *"/pulls/41 --jq .head.sha"*) grep "^41$(printf '\t')" "$rr_gh/heads" | cut -f2 ;;
    esac
  }
  queue_note_post() { printf '%s\n' "$2" >> "$rr_gh/c-$1"; }
  "$@"
)
rr_listed=$(printf '41\tfalse\tc41b\tmain\n42\tfalse\tc42a\tmain\n43\tfalse\tc43a\tmain\n')
rr_why='test/water-plan.test.ts > waters the tomatoes at dawn'

rr_reset
RR_M=$rr_dir/m1 rr_run batch_suspect 41 ""
eq "a batch red with nothing failed (a job that could not start) holds nobody back (5)" "0" "$(wc -l < "$rr_gh/refs" | tr -d ' ')"
RR_M=$rr_dir/m1 rr_run batch_suspect 41 "$rr_why"
eq "a change red alone leaves its mark on GitHub, at the head it failed at (1)" "refs/queue/redhold/41${rr_t}c41b" "$(cat "$rr_gh/refs")"
eq "a second machine, with an empty queue folder of its own, still reads it" "41${rr_t}c41b" "$(RR_M=$rr_dir/m2 rr_run red_suspects)"
eq "and leaves the held change and its stack out of the next batch, keeping the one that stands apart (2)" "43" "$(RR_M=$rr_dir/m2 rr_run red_stack_drop "$(drop_suspects "$rr_listed" "$(RR_M=$rr_dir/m2 rr_run red_suspects)")" | cut -f1)"
RR_M=$rr_dir/m3 rr_run red_stack_drop "$rr_listed" >/dev/null
eq "the stacked change is told once across machines, naming the change it waits on by its title" "1 1" "$(grep -c 'Water the tomatoes at dawn' "$rr_gh/c-42") $(grep -c 'merge-queue:red-stack' "$rr_gh/c-42")"
RR_M=$rr_dir/m1 rr_run red_hold 41 "$rr_why"; RR_M=$rr_dir/m2 rr_run red_hold 41 "$rr_why"
eq "the held change is told once, by the note's own mark" "1" "$(grep -c 'merge-queue:red c41b' "$rr_gh/c-41")"
printf '41\tc41z\n42\tc42a\n43\tc43a\n' > "$rr_gh/heads"
eq "a new push to the held change frees it (3)" "" "$(RR_M=$rr_dir/m2 rr_run red_suspects | awk -F'\t' '$2 == "c41z"')"
eq "and the change stacked on it is let back in (3)" "3" "$(RR_M=$rr_dir/m2 rr_run red_stack_drop "$(drop_suspects "$(printf '42\tfalse\tc42a\tmain\n41\tfalse\tc41z\tmain\n43\tfalse\tc43a\tmain\n')" "$(RR_M=$rr_dir/m2 rr_run red_suspects)")" | grep -c .)"

# (4) the stop after three red batches in a row, counted from the refs, whichever machine saw each.
eq "below the limit the queue goes on" "go" "$(red_streak_gate 2 m1 m1 f1 f1 3 no)"
eq "three red batches, nothing landed or pushed: it stops" "stop" "$(red_streak_gate 3 m1 m1 f1 f1 3 no)"
eq "a person releases it: the count starts over" "reset" "$(red_streak_gate 3 m1 m1 f1 f1 3 yes)"
eq "red adds one; green, a push and a release start over" "3 0 0 0" "$(printf '%s %s %s %s' "$(red_streak_next 2 red)" "$(red_streak_next 2 green)" "$(red_streak_next 2 push)" "$(red_streak_next 2 release)")"
rr_reset
RR_M=$rr_dir/m1 rr_run red_streak_note; RR_M=$rr_dir/m2 rr_run red_streak_note
eq "a half of a halving is not counted" "2" "$(QUEUE_HALVING=yes RR_M=$rr_dir/m3 rr_run red_streak_note; grep -c redrun "$rr_gh/refs")"
eq "two red batches: the queue goes on" "0" "$(RR_M=$rr_dir/m4 rr_run red_streak_check; echo $?)"
RR_M=$rr_dir/m3 rr_run red_streak_note
eq "three red batches seen by three machines: a fourth machine, empty folder, makes no batch (4)" "1" "$(RR_M=$rr_dir/m4 rr_run red_streak_check; echo $?)"
eq "and says why, in plain words, once" "1" "$(RR_M=$rr_dir/m4 rr_run red_streak_check; grep -c 'no new batch is made until a change is pushed again or a person releases the queue' "$rr_dir/m4/said")"
printf '41\tc41z\n42\tc42a\n43\tc43a\n' > "$rr_gh/heads"
eq "a push to a change starts the count over" "0" "$(RR_M=$rr_dir/m5 rr_run red_streak_check; echo $?)"
rr_reset
RR_M=$rr_dir/m1 rr_run red_streak_note; RR_M=$rr_dir/m1 rr_run red_streak_note; RR_M=$rr_dir/m1 rr_run red_streak_note
printf 'main2\n' > "$rr_gh/main"
eq "a green batch (main moved) starts the count over and clears the old marks" "0 0" "$(RR_M=$rr_dir/m6 rr_run red_streak_check; echo "$? $(grep -c redrun "$rr_gh/refs")")"
rr_reset
RR_M=$rr_dir/m1 rr_run red_streak_note; RR_M=$rr_dir/m1 rr_run red_streak_note; RR_M=$rr_dir/m1 rr_run red_streak_note
eq "a human release starts the count over and clears the marks" "0 0" "$(QUEUE_RED_RELEASE=1 RR_M=$rr_dir/m7 rr_run red_streak_check; echo "$? $(grep -c redrun "$rr_gh/refs")")"
eq "the line is plain and says what releases it" "1" "$(red_stop_say 3 | grep -c 'until a change is pushed again or a person releases the queue')"
