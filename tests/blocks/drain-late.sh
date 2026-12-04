section 'drain_late'
eq "a drain last run 6 h ago on a 2 h schedule is late" "Queue drain: last ran 6 h ago, scheduled every 2 h; GitHub is firing it late. A green pull request waits until then or until a session runs sh scripts/ci/merge-queue.sh --drain." "$(drain_late 1000 $((1000 + 21600)) 2)"
eq "one 3 h ago is not" "" "$(drain_late 1000 $((1000 + 10800)) 2)"
eq "exactly twice the interval is not" "" "$(drain_late 1000 $((1000 + 14400)) 2)"
eq "no last run says nothing" "" "$(drain_late "" 99999 2)"
eq "the brief and the audit both run drain-late.sh" "1 1" "$(grep -c 'sh scripts/ci/drain-late.sh' "$root/hooks/scripts/session-brief-network.sh") $(grep -c 'sh scripts/ci/drain-late.sh' "$root/templates/.github/workflows/audit.yml")"

