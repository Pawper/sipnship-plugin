section 'a batch that failed on the line is closed with the failing part named, never as not finished in time (#4846)'
# A batch's full run failed on the line for build machines at 2:23 AM, in one part, and the queue closed it at 2:28 AM with "The
# batch's checks did not finish in time": on the line the parts are commit statuses ("CI part: NAME"), not check runs, so the
# note that reads check runs found nothing and fell to its last line. Here the note is given the statuses too, and the last line
# is said only when a limit really passed, with the limit.
q4846="$root/templates/scripts/ci/queue"
s4846=$(printf '\t')
red_states="CI part: shell-7${s4846}failure${s4846}Failed: queue test \"proven once: real landings\"
CI passed${s4846}failure${s4846}Failed: shell-7. Never ran: queue-console shell-2 shell-1-4 shell-6.
CI part: shell-1-4${s4846}pending${s4846}Waiting for a machine in line"
say4846() { ( . "$q4846/rules-batch.sh"; . "$q4846/line-batch.sh"; batch_closed_say "$@" ); }
said=$(say4846 "classify${s4846}skipped" "CI passed" "$red_states")
eq "the note names the part that failed on the line" "yes" "$(printf '%s' "$said" | grep -q 'failed in SipNShip.s line: shell-7' && echo yes)"
eq "and the failing test, when the part's own words give it" "yes" "$(printf '%s' "$said" | grep -q 'proven once: real landings' && echo yes)"
eq "it never says not finished in time for a batch that failed" "0" "$(printf '%s' "$said" | grep -c 'did not finish in time')"
eq "a part that only waits in line is not named as failed" "0" "$(printf '%s' "$said" | grep -c 'shell-1-4')"
eq "check runs that failed still name their jobs first, as before" "yes" "$(say4846 "checks${s4846}failure" "CI passed" "$red_states" | grep -q 'failed in: checks\.' && echo yes)"
eq "with nothing failed and no limit passed, it does not claim time ran out" "0" "$(say4846 "classify${s4846}skipped" "CI passed" "" | grep -c 'did not finish in time')"
eq "when a limit really passed it says so, with the limit" "yes" "$(say4846 "classify${s4846}skipped" "CI passed" "" 30 | grep -q 'did not finish within 30 minutes' && echo yes)"
# the red batch's reason carries the failing part too, so the member it points at is named in the record
why4846=$(. "$q4846/rules-batch.sh"; . "$q4846/line-batch.sh"; line_failed_why "$red_states")
eq "the reason recorded for a red batch names the failing part" "job shell-7" "$why4846"
# and a red batch of one on the line is recorded against its member with that part named, as one that failed off the line is
one4846=$(
  for f in rules-drain rules-batch rules-red line-batch halve; do . "$q4846/$f.sh"; done
  batch_failed_test() { :; }; batch_failed_why() { :; }; check_lines() { :; }; main_red_issue() { :; }; red_batch_main_cause() { :; }
  red_streak_note() { :; }; red_hold() { echo "held $1"; }; batch_line() { :; }; prove_once_on() { echo no; }; red_blames() { echo yes; }
  line_statuses() { printf '%s\n' "$red_states"; }
  batch_suspect() { echo "suspect $1: $2"; }
  base=main; rules=""; batch_sha=abc123
  ( batch_red batch-test "$(printf '41\ta\n')" "" ) 2>&1 | tr '\n' '|'
)
eq "a member whose batch of one failed on the line is held with the failing part named" "yes" "$(printf '%s' "$one4846" | grep -q 'suspect 41: job shell-7' && echo yes)"
# a part the line stopped is written as a failure too, but only the summary's failed list is named, and the rest are counted (#4958)
stop4958="CI part: web${s4846}failure${s4846}Never ran
CI part: screens${s4846}failure${s4846}Never ran
CI part: packages${s4846}failure${s4846}Failed: a test
CI part: checks${s4846}failure${s4846}Failed: b test
CI passed${s4846}failure${s4846}Failed: checks packages. Never ran: web screens. Passed: app."
said4958=$(say4846 "classify${s4846}skipped" "CI passed" "$stop4958")
eq "the note names the failed parts in the summary's order, never one that did not run" "yes" "$(printf '%s' "$said4958" | grep -q 'line: checks (b test), packages (a test)\.' && ! printf '%s' "$said4958" | grep -q 'web' && echo yes)"
eq "and says how many did not run" "yes" "$(printf '%s' "$said4958" | grep -q '2 more did not run' && echo yes)"
eq "the recorded reason names the same parts" "job checks, packages" "$(. "$q4846/rules-batch.sh"; . "$q4846/line-batch.sh"; line_failed_why "$stop4958")"
