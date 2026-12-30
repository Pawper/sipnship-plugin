section 'the batch window waits only for changes whose checks are running (queue, #3879)'
# 2026-12-17: a batch of one held a machine five minutes for changes whose checks were queued for machines. Stand-ins for gh and the rollup; Maya's rooftop-garden changes.
bw_case() (
  . "$root/templates/scripts/ci/queue/rules-serial.sh"
  . "$root/templates/scripts/ci/queue/gather.sh"
  base=main
  GL_ROWS=$(tr '\t' '\037' | while IFS="$(printf '\037')" read -r n s l b; do printf '%s:%s\037%s\037%s\n' "$n" "$s" "$l" "$b"; done)
  gh() {
    case "$*" in
      *workflows*) [ "${BW_FAIL:-}" != yes ] || return 1; printf '%s\n' ${BW_RUNNING:-} ;;
      *commits/*/statuses*) [ "${BW_STFAIL:-}" != yes ] || return 1; bw_all="$*"; bw_sha=${bw_all#*commits/}; bw_sha=${bw_sha%%/*}; eval "printf '%b\\n' \"\${BW_ST_$bw_sha:-}\"" ;;
      *'| .body'*) printf '%s\n' "${BW_OPEN:-}" ;;
      *) printf '%s\n' "$GL_ROWS" ;;
    esac
  }
  pr_rollup() { case "$1" in g*) echo green ;; *) echo pending ;; esac; }
  gather_look
)
bw_two=$(printf '41\tpending41\tstate:ready\tx\n42\tpending42\tstate:ready\tx\n')
eq "only queued changes: nothing to wait for, and the two are counted as queued" "pending	0
queued	2" "$(printf '%s\n' "$bw_two" | BW_RUNNING= bw_case)"
eq "a running change is waited for as today" "pending	2" "$(printf '%s\n' "$bw_two" | BW_RUNNING='pending41 pending42' bw_case)"
eq "a mix waits only for the running one" "pending	1
queued	1" "$(printf '%s\n' "$bw_two" | BW_RUNNING='pending42' bw_case)"
eq "a failed read waits for every pending change, as before" "pending	2" "$(printf '%s\n' "$bw_two" | BW_FAIL=yes bw_case)"
eq "a ready change is still offered beside a queued one" "pending	0
queued	1
ready	47" "$(printf '43\tpending43\tstate:ready\tx\n47\tgreen47\tstate:ready\tx\n' | BW_RUNNING= bw_case)"
eq "a held change is neither queued nor waited for" "pending	0" "$(printf '44\tpending44\tqueue:hold\tx\n' | BW_RUNNING= bw_case)"
eq "no pending change asks nothing more of GitHub: one list call, no workflow read" "pending	0
ready	47" "$(printf '47\tgreen47\tstate:ready\tx\n' | BW_FAIL=yes bw_case)"
# A change the line for build machines checks by dispatch has no pull request run in progress: its own words on its head say whether a part runs.
bw_run="CI part: app\tpending\tRunning this part"; bw_wait="CI part: app\tpending\tWaiting for a machine in line\nCI passed\tpending\tWaiting for SipNShip's line to check this change"
eq "a dispatched run: a part running by its words is waited for, with no pull request run" "pending	1" "$(printf '41\tpending41\tstate:ready\tx\n' | BW_RUNNING= BW_ST_pending41="$bw_run" bw_case)"
eq "both routes mixed: one by a pull request run, one by dispatch, both are waited for" "pending	2" "$(printf '%s\n' "$bw_two" | BW_RUNNING='pending41' BW_ST_pending42="$bw_run" bw_case)"
eq "a change whose parts all wait in line is not waited for" "pending	0
queued	1" "$(printf '41\tpending41\tstate:ready\tx\n' | BW_RUNNING= BW_ST_pending41="$bw_wait" bw_case)"
eq "a mix of dispatched changes waits only for the one with a part running" "pending	1
queued	1" "$(printf '%s\n' "$bw_two" | BW_RUNNING= BW_ST_pending41="$bw_wait" BW_ST_pending42="$bw_run" bw_case)"
eq "words that cannot be read are waited for, as before" "pending	2" "$(printf '%s\n' "$bw_two" | BW_RUNNING= BW_STFAIL=yes bw_case)"
eq "a change with no words at all on its head is queued" "pending	0
queued	1" "$(printf '41\tpending41\tstate:ready\tx\n' | BW_RUNNING= bw_case)"
eq "a change running by a pull request run asks for no words of its head" "pending	1" "$(printf '41\tpending41\tstate:ready\tx\n' | BW_RUNNING=pending41 BW_STFAIL=yes bw_case)"
# 2026-12-19 (#4973): a halved red batch's first half was open while its members turned ready, and a second batch was built from them and closed two minutes later.
bw_open="One integration run for the pull requests below

- #43 Water the herb boxes
- #44 Fix the trellis"
eq "a change an open batch carries is not offered to a new batch" "pending	0
ready	47" "$(printf '43\tgreen43\tstate:ready\tx\n44\tgreen44\tstate:ready\tx\n47\tgreen47\tstate:ready\tx\n' | BW_RUNNING= BW_OPEN="$bw_open" bw_case)"
eq "with no open batch every ready change is offered" "pending	0
ready	43
ready	47" "$(printf '43\tgreen43\tstate:ready\tx\n47\tgreen47\tstate:ready\tx\n' | BW_RUNNING= bw_case)"
unset -f bw_case
. "$root/templates/scripts/ci/queue/gather.sh"
eq "a part running is read from the newest word" "yes" "$(gather_parts_running "$(printf 'CI part: app\tpending\tRunning this part\n')")"
eq "the quick checks running by dispatch count" "yes" "$(gather_parts_running "$(printf 'CI passed\tpending\tRunning: checks app\n')")"
eq "waiting in line is not running" "no" "$(gather_parts_running "$(printf 'CI part: app\tpending\tWaiting for a machine in line\nCI passed\tpending\tWaiting for SipNShip'"'"'s line to check this change\n')")"
eq "an older running word under a newer finished one is not running" "no" "$(gather_parts_running "$(printf 'CI part: app\tsuccess\tdone\nCI part: app\tpending\tRunning this part\n')")"
eq "one part running among parts that wait is running" "yes" "$(gather_parts_running "$(printf 'CI part: app\tpending\tWaiting for a machine in line\nCI part: shell-1\tpending\tRunning this part\n')")"
eq "other words are not the line's" "no" "$(gather_parts_running "$(printf 'build\tpending\tRunning on a laptop\n')")"
eq "nothing read is not running" "no" "$(gather_parts_running '')"
eq "the heads no run names" "b c" "$(gather_not_running 'a b c' 'a' | tr '\n' ' ' | sed 's/ $//')"
. "$root/templates/scripts/ci/queue/gather.sh"
eq "joinable counts: running ones join, the rest are queued" "1 2" "$(gather_joinable 'a b c' 'b' yes)"
eq "an unread list counts every one as joinable" "3 0" "$(gather_joinable 'a b c' '' no)"
eq "the plain line, said once, for one" "No other change can join in time: 1 change still waiting for a machine to start its quick checks, so the batch goes now." "$(gather_say_queued 1)"
eq "the plain line for several" "No other change can join in time: 2 changes still waiting for a machine to start their quick checks, so the batch goes now." "$(gather_say_queued 2)"
# The window itself: the step decides from the joinable count, so a window with only queued changes ends at once and a running one waits.
eq "a window with only queued changes starts the run at once" "start" "$(gather_step 0 1000 1001)"
eq "a window with a running change waits" "wait" "$(gather_step 1 1000 1001)"
# gather_more, run with stand-ins: what it says and whether it sleeps.
bw_more() (
  . "$root/templates/scripts/ci/queue/gather.sh"
  . "$root/templates/scripts/ci/queue/rules-batch.sh" 2>/dev/null
  batch_assembly_over() { return 1; }; batch_max() { echo 8; }; batch_moment() { :; }
  sleep() { echo "slept $1"; BW_SLEPT=$((${BW_SLEPT:-0} + 1)); }
  gather_late() { :; }
  carried="41"; gather_first=$(date +%s); b_merged=1; gather_have=""; QUEUE_HALVING=""; QUEUE_RUSH_ONLY=""; QUEUE_IN_DRAIN=${BW_DRAIN-1}
  n=0
  gather_look() { n=$((n + 1)); if [ "$n" -ge 3 ]; then printf 'pending\t0\n'; else printf 'pending\t%s\n' "$BW_PEND"; [ -z "$BW_QUEUED" ] || printf 'queued\t%s\n' "$BW_QUEUED"; fi; }
  case "$BW_PEND" in 0) gather_look() { printf 'pending\t0\n'; [ -z "$BW_QUEUED" ] || printf 'queued\t%s\n' "$BW_QUEUED"; } ;; esac
  gather_more
)
eq "a window with only queued changes ends at once, says so, and sleeps no step" "No other change can join in time: 2 changes still waiting for a machine to start their quick checks, so the batch goes now." "$(BW_PEND=0 BW_QUEUED=2 bw_more)"
eq "a window with nothing pending and nothing queued ends quietly" "" "$(BW_PEND=0 BW_QUEUED= bw_more)"
eq "a window with a running change sleeps a step, then ends when it is no longer pending" "slept 30" "$(BW_PEND=1 BW_QUEUED= QUEUE_GATHER_SLEEP=30 bw_more | head -n 1)"
eq "a batch a person names takes no one else: it reads no list and waits for nobody (#6912)" "" "$(BW_DRAIN= BW_PEND=1 BW_QUEUED= QUEUE_GATHER_SLEEP=30 bw_more)"
eq "the copies are the same" "same same" "$( [ ! -f "$root/../scripts/ci/queue/gather.sh" ] && echo same || { cmp -s "$root/templates/scripts/ci/queue/gather.sh" "$root/../scripts/ci/queue/gather.sh" && echo same; } ) $( [ ! -f "$root/../scripts/ci/queue/gather.sh" ] && echo same || { [ "$(wc -l < "$root/templates/scripts/ci/queue/rules-batch.sh" | tr -d ' ')" -le 300 ] && echo same; } )"
