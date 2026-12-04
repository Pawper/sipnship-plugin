section 'when a green pull request needs a second run'
eq "main moved outside its classes: merge" "merge" "$(rerun_decision no red)"
eq "main moved in its classes and main is green: merge, main's run is the gate" "merge" "$(rerun_decision yes green)"
eq "main is red: re-run" "update" "$(rerun_decision yes red)"
eq "main's own check is running: wait for it, never a second run for the same proof" "wait" "$(rerun_decision yes pending)"
eq "main's state is anything else (unknown, or just started): wait for it too" "wait" "$(rerun_decision yes unknown)"
eq "the old rule on request" "update" "$(rerun_decision yes green classes)"
# Reproduces #3073: a rush change green on its own head, main moved in its
# classes, and a second look finds no run anywhere for main's own check
# (main_wait_state's "none"). The queue never waits for a check that does
# not exist; it brings main into the change itself, in this same round.
eq "no check exists at all (looked twice, nothing on the run list either): bring main in now, never wait on nothing (#3073)" "update" "$(rerun_decision yes none)"
eq "serial.sh reads main live, and waits rather than re-running CI when the decision says so, instead of updating the branch" "1 1 1" "$(grep -c 'ms=\$(main_wait_state' "$root/templates/scripts/ci/queue/serial.sh") $(grep -c '"\$rerun_say" = wait' "$root/templates/scripts/ci/queue/serial.sh") $(grep -c 'batch_line "\$pr" "waiting".*main'\''s own check is' "$root/templates/scripts/ci/queue/serial.sh")"

