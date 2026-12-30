# The service's side, that its reading then falls back to the timed drive's words, is packages/core/test/work-wake.test.ts.
section 'wake-report-lib: which word started each round, and how long it ran (#2957)'
. "$root/scripts/drive/wake-report-lib.sh"
. "$root/scripts/drive/wake-passed-lib.sh"
wr_nl="
"
wr_c1='2026-11-26T10:00:00Z	drive-bot	Round started: 1 agent at work.\n\n<!-- sipnship-proposal {"status":"started","units":[{"issues":[10],"areas":["x"]}],"held":[]} -->\n<!-- sipnship-started-by timed-drive -->'
wr_c2='2026-11-26T11:30:00Z	drive-bot	Proposed next round: 1 agent.\n\n<!-- sipnship-proposal {"status":"proposed","units":[{"issues":[11],"areas":["y"]}],"looked":"2026-11-26T11:30:00Z","held":[]} -->\n<!-- sipnship-started-by wake -->'
wr_c3='2026-11-26T12:00:00Z	drive-bot	Round started: 1 agent at work.\n\n<!-- sipnship-proposal {"status":"started","units":[{"issues":[11],"areas":["y"]}],"held":[]} -->\n<!-- sipnship-started-by wake -->'
wr_c4='2026-11-26T13:15:00Z	drive-bot	Round started: 1 agent at work.\n\n<!-- sipnship-proposal {"status":"started","units":[{"issues":[12],"areas":["z"]}],"held":[]} -->\n<!-- sipnship-started-by runner-wake -->'
wr_c5='2026-11-26T09:00:00Z	drive-bot	Round started: 1 agent at work.'
wr_fixture="$wr_c1$wr_nl$wr_c2$wr_nl$wr_c3$wr_nl$wr_c4"
wr_now=$(date -u -d "2026-11-26T14:00:00Z" +%s)
eq "a comment with no marker at all is skipped" "" "$(wake_report_rows "$wr_c5")"
eq "each marked comment reads its word and whether its round started" "1795687200	2026-11-26T10:00:00Z	timed-drive	started
1795692600	2026-11-26T11:30:00Z	wake	looked
1795694400	2026-11-26T12:00:00Z	wake	started
1795698900	2026-11-26T13:15:00Z	runner-wake	started" "$(wake_report_rows "$wr_fixture")"
eq "the full report: each round's word, roughly how long it ran, totals, and that no pass is recorded" "4 event(s) on record in this window:
  2026-11-26T10:00:00Z  started  by: timed-drive  (ran 2h 0m, until wake started)
  2026-11-26T11:30:00Z  looked  by: wake
  2026-11-26T12:00:00Z  started  by: wake  (ran 1h 15m, until runner-wake started)
  2026-11-26T13:15:00Z  started  by: runner-wake  (still running, started 45m ago)
Totals (started / looked but nothing started / heard a press and did not take it):
  timed-drive: 1 started, 0 looked, 0 passed
  wake: 1 started, 1 looked, 0 passed
  runner-wake: 1 started, 0 looked, 0 passed
Plugin wake connected but did not take the start: none recorded in this window." "$(wake_report_lines "$(wake_report_rows "$wr_fixture")" 0 "$wr_now")"
wr_since=$(date -u -d "2026-11-26T12:00:00Z" +%s)
eq "--since drops events strictly before the cutoff, keeping the cutoff instant itself" "2 event(s) on record in this window:
  2026-11-26T12:00:00Z  started  by: wake  (ran 1h 15m, until runner-wake started)
  2026-11-26T13:15:00Z  started  by: runner-wake  (still running, started 45m ago)
Totals (started / looked but nothing started / heard a press and did not take it):
  wake: 1 started, 0 looked, 0 passed
  runner-wake: 1 started, 0 looked, 0 passed
Plugin wake connected but did not take the start: none recorded in this window." "$(wake_report_lines "$(wake_report_rows "$wr_fixture")" "$wr_since" "$wr_now")"
eq "nothing to report says so plainly, not a blank line dressed as an event" "0 events: no comment in this window carries the sipnship-started-by or sipnship-wake-passed marker." "$(wake_report_lines "$(wake_report_rows "$wr_c5")" 0 "$wr_now")"
# #3013: the three cases told apart, a start, a quiet look, and a connected plugin wake that passed.
wr_p1="2026-11-26T13:14:00Z	maya	$(wake_passed_comment wake runner-wake-busy "Maya's laptop" | tr '\n' '~' | sed 's/~/\\n/g')"
wr_p2="2026-11-26T13:40:00Z	maya	$(wake_passed_comment wake agent-not-started '' | tr '\n' '~' | sed 's/~/\\n/g')"
wr_rl="$wr_c3$wr_nl$wr_p1$wr_nl$wr_c4$wr_nl$wr_p2"
eq "a pass reads as its own row: who heard it, and why, with the machine" "1795694400	2026-11-26T12:00:00Z	wake	started
1795698840	2026-11-26T13:14:00Z	wake	passed	runner-wake-busy on Maya's laptop
1795698900	2026-11-26T13:15:00Z	runner-wake	started
1795700400	2026-11-26T13:40:00Z	wake	passed	agent-not-started" "$(wake_report_rows "$wr_rl")"
eq "the report lists each pass beside the starts, never as a start, and counts them by reason" "4 event(s) on record in this window:
  2026-11-26T12:00:00Z  started  by: wake  (ran 1h 15m, until runner-wake started)
  2026-11-26T13:14:00Z  passed  by: wake  (the runner wake was already on it, on Maya's laptop)
  2026-11-26T13:15:00Z  started  by: runner-wake  (still running, started 45m ago)
  2026-11-26T13:40:00Z  passed  by: wake  (the coding agent could not be started there)
Totals (started / looked but nothing started / heard a press and did not take it):
  wake: 1 started, 0 looked, 2 passed
  runner-wake: 1 started, 0 looked, 0 passed
Plugin wake connected but did not take the start: 2 times, because:
  the runner wake was already on it: 1
  the coding agent could not be started there: 1" "$(wake_report_lines "$(wake_report_rows "$wr_rl")" 0 "$wr_now")"

# #6763: a look that ended with no agent working is told apart, and a window with no plugin wake at all says so.
wr_n1="2026-11-26T13:50:00Z	maya	$(wake_passed_comment look nothing-started "Maya's laptop" | tr '\n' '~' | sed 's/~/\\n/g')"
eq "a pass with nothing started is named, not left as not taken there" "  2026-11-26T13:50:00Z  passed  by: look  (the look ended with no agent still working, on Maya's laptop)" "$(wake_report_lines "$(wake_report_rows "$wr_n1")" 0 "$wr_now" | grep 'passed  by')"
eq "no plugin wake record at all says what that could mean" "No plugin wake started a round, looked, or recorded a pass here: no computer was connected, or one was and left no record." "$(wake_report_lines "$(wake_report_rows "$wr_c4")" 0 "$wr_now" | tail -n 1)"
# #6763: a repeat of a note is counted on the computer, carried by the next one, and counted by the report.
wr_dir=$(mktemp -d); mkdir -p "$wr_dir/bin" "$wr_dir/proj"; : > "$wr_dir/posts"
cat > "$wr_dir/bin/gh" <<'WR_GH'
#!/bin/sh
case "$*" in
  *labels=drive*) echo 99 ;;
  *issues/99/comments*body=@*) echo post >> "$WR_DIR/posts"; for a in "$@"; do case "$a" in body=@*) cp "${a#body=@}" "$WR_DIR/body" ;; esac; done ;;
  *'&page=1&since='*) i=0; while [ $i -lt 100 ]; do printf '2099-01-01T00:00:00Z\tmaya\tchatter\n'; i=$((i + 1)); done ;;
  *'&page=2&since='*) [ -f "$WR_DIR/refuse" ] && exit 1; printf '2099-01-02T00:00:00Z\tmaya\t<!-- sipnship-started-by wake -->\n' ;;
esac
exit 0
WR_GH
chmod +x "$wr_dir/bin/gh"
wr_run() { (cd "$wr_dir/proj" && WR_DIR="$wr_dir" HOME="$wr_dir" SIPNSHIP_HOME="$wr_dir/.sipnship" PATH="$wr_dir/bin:$PATH" sh "$root/scripts/drive/$1" "$2" "$3" 2>/dev/null); }
for wr_i in 1 2 3; do wr_run wake-passed.sh runner-wake-busy garden-laptop >/dev/null; done
eq "two repeats within the day post nothing and are kept as a count" "1 2" "$(wc -l < "$wr_dir/posts" | tr -d ' ') $(cut -f3 "$wr_dir/proj/.scratch/drive/wake-passed-last.txt")"
wr_out=$(wr_run wake-report.sh --since 3)
eq "the report reads every page back to the --since date, and says what is counted here and not on the issue yet" "1 1 1" "$(printf '%s' "$wr_out" | grep -c 'read: the whole --since window') $(printf '%s' "$wr_out" | grep -c '2099-01-02T00:00:00Z  looked  by: wake') $(printf '%s' "$wr_out" | grep -c 'so not counted above: 2 more')"
: > "$wr_dir/refuse"
eq "a refused page is said, never passed off as the whole window" "1" "$(wr_run wake-report.sh --since 3 | grep -c 'read: only part of the --since window')"
awk -F'\t' -v OFS='\t' '{ $2 = 1; print }' "$wr_dir/proj/.scratch/drive/wake-passed-last.txt" > "$wr_dir/aged"; cp "$wr_dir/aged" "$wr_dir/proj/.scratch/drive/wake-passed-last.txt"
wr_run wake-passed.sh runner-wake-busy garden-laptop >/dev/null
eq "the next note after a day carries the count, and the count starts over" '1 0' "$(grep -c '"more":2} -->' "$wr_dir/body") $(cut -f3 "$wr_dir/proj/.scratch/drive/wake-passed-last.txt")"
wr_m="2026-11-26T13:20:00Z	maya	$(wake_passed_comment wake runner-wake-busy '' 2 | tr '\n' '~' | sed 's/~/\\n/g')"
eq "the report counts a note that carries repeats as each of them" "Plugin wake connected but did not take the start: 3 times, because:
  the runner wake was already on it: 3" "$(wake_report_lines "$(wake_report_rows "$wr_m")" 0 "$wr_now" | tail -n 2)"
rm -rf "$wr_dir"
# #6958: presses and landings are counted, and a long window reads in seconds, not minutes.
wr_q1='2026-11-26T13:30:00Z	maya	Queue request: start-round by maya'
wr_q2='2026-11-26T13:31:00Z	maya	Queue request: start-now #0 by maya: Start now\nmore'
wr_q3='2026-11-26T13:32:00Z	drive-bot	Queue ahead: #12 abc1234 before #13 #14'
wr_qrows=$(wake_report_rows "$wr_q1$wr_nl$wr_q2$wr_nl$wr_q3$wr_nl$wr_c4")
eq "a press and a landing are rows of their own, not starts" "press press landing started" "$(printf '%s\n' "$wr_qrows" | cut -f4 | tr '\n' ' ' | sed 's/ $//')"
eq "the events list leaves presses and landings out" "1 event(s) on record in this window:" "$(wake_report_lines "$wr_qrows" 0 "$wr_now" | head -n 1)"
eq "the counts line says how many of each" "Presses and landings in this window: 2 presses of Start this round or Start now, 1 landing announced by the service (a Queue ahead line)." "$(wake_report_counts "$wr_qrows" 0)"
eq "the counts line honours --since" "Presses and landings in this window: 1 press of Start this round or Start now, 1 landing announced by the service (a Queue ahead line)." "$(wake_report_counts "$wr_qrows" "$(date -u -d 2026-11-26T13:30:30Z +%s)")"
wr_big=""; wr_i=0
while [ $wr_i -lt 1500 ]; do wr_big="$wr_big$wr_c3$wr_nl"; wr_i=$((wr_i + 1)); done
wr_t0=$(date +%s); wr_nrows=$(wake_report_rows "$wr_big" | wc -l | tr -d ' '); wr_t1=$(date +%s)
eq "1500 comments read in under 20 seconds" "1500 yes" "$wr_nrows $([ $((wr_t1 - wr_t0)) -lt 20 ] && echo yes || echo no)"
