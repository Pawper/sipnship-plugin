section 'the brief does not call a change red for a cancelled job alone'
. "$root/hooks/scripts/board-checks-lib.sh"
. "$root/scripts/drive/plan-green-lib.sh"
. "$root/hooks/scripts/session-brief-lib.sh"
. "$root/hooks/scripts/session-brief-handoff.sh"
# One sample change per number: 41 has its checks passed and a wake job cancelled, 42 has a check failed beside a
# cancelled wake job, 43 has a job cancelled after a step of its own failed.
rc_facts=$(printf 'pr\t%s\t%s\tFAILURE\tMERGEABLE\t%s\tbeds.ts\t2026-11-04T23:10:00Z\n' 41 'Watering schedule screen' watering 42 'Seed catalog import' seeds 43 'Bed layout' beds)
rc_got=$(
  gh() {
    case "$2" in
      */pulls/4*) echo "sha${2##*/}" ;;
      */commits/sha41/check-runs*) printf 'completed\tsuccess\ttests\t1\ncompleted\tsuccess\tCI passed\t1\ncompleted\tcancelled\twake\t2\n' ;;
      */commits/sha42/check-runs*) printf 'completed\tfailure\ttests\t3\ncompleted\tcancelled\twake\t4\n' ;;
      */commits/sha43/check-runs*) printf 'completed\tsuccess\ttests\t5\ncompleted\tcancelled\tchecks\t6\n' ;;
      */runs/6/jobs*) printf '6\tchecks\n' ;;
      */runs/*/jobs*) : ;;
      *) return 1 ;;
    esac
  }
  red_facts_checked "$rc_facts"
)
eq "a cancelled wake job beside passed checks is not red; a failed check, or a cancelled job whose step failed, is" "PENDING FAILURE FAILURE" "$(printf '%s\n' "$rc_got" | cut -f4 | paste -sd' ' -)"
eq "the stall line names only the two really red" "#42 #43" "$(unattended_red_lines "$rc_got" 1793836800 10 | grep -o '#4[0-9]' | paste -sd' ' -)"
eq "the pull request list does not call it red" "#41 Watering schedule screen (mergeable, CI running)" "$(pr_brief_lines "$rc_got" 10 | head -n 1)"
eq "a change that cannot be read stays red" "FAILURE FAILURE FAILURE" "$(gh() { return 1; }; red_facts_checked "$rc_facts" | cut -f4 | paste -sd' ' -)"
eq "the brief reads red changes job by job before naming them" "1" "$(grep -c 'red_facts_checked "\$(cat)"' "$root/hooks/scripts/session-brief-network.sh")"
