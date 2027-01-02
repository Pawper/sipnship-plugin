#!/bin/sh
# One round's work, on the machine that does it (specs/025-drive-wake, #7446): the drive tick, and beside it one more
# tick for each start a later look asks for while this job runs, so one agent at work never holds the others back. The
# limit of agents stands, since each tick reads the approval afresh and claim.sh gives each issue to one starter. The
# job ends when every tick it started has ended; it exits with the first tick's status.
#
# Usage, from the project root: sh "$CLAUDE_PLUGIN_ROOT/scripts/drive/work-ticks.sh"
# WORK_TICK names another script to run as the tick (the suite's stand-in). WORK_JOIN_MINUTES (60) bounds how long a
# start is still taken up, WORK_POLL_SECONDS (60) how often one is looked for, WORK_SETTLE_MINUTES (3) how long a tick
# is given to send its agents before another starts beside it, WORK_TICKS_MAX (3) the ticks at once.
here=$(dirname "$0")
. "$here/short-looks-lib.sh"
. "$here/work-ticks-lib.sh"

if [ -n "${GITHUB_RUN_ID:-}" ] && work_taken "$GITHUB_RUN_ID"; then
  echo "nothing to do: the round that was running took up the agents this run asked for"
  exit 0
fi

wk_dir=$(mktemp -d "${TMPDIR:-/tmp}/ticks-XXXXXX") || exit 1
rm -f .scratch/drive/approval.txt 2>/dev/null

# work_tick N: runs one tick and leaves its status in N.rc when it ends.
work_tick() {
  (
    if [ -n "${WORK_TICK:-}" ]; then sh "$WORK_TICK"
    else claude --plugin-dir "$CLAUDE_PLUGIN_ROOT" --permission-mode bypassPermissions -p "/sipnship:project-drive"; fi
    echo $? > "$wk_dir/$1.rc"
  ) </dev/null &
}

work_alive() { wa_n=0; for wa_i in $(seq 1 "$wk_count"); do [ -f "$wk_dir/$wa_i.rc" ] || wa_n=$((wa_n + 1)); done; echo "$wa_n"; }

# The newest tick has had time to send its agents and post its round: the first one from when it read the approval.
work_settled() {
  [ -f .scratch/drive/approval.txt ] || return 1
  [ "${WORK_SETTLE_MINUTES:-3}" -gt 0 ] || return 0
  [ -n "$(find .scratch/drive/approval.txt -mmin "+${WORK_SETTLE_MINUTES:-3}" 2>/dev/null)" ] &&
    [ "$(( $(date +%s) - wk_newest ))" -ge "$(( ${WORK_SETTLE_MINUTES:-3} * 60 ))" ]
}

wk_start=$(date +%s); wk_newest=$wk_start; wk_count=1; wk_looked=$wk_start; wk_runs=""
work_tick 1
while [ "$(work_alive)" -gt 0 ]; do
  sleep "${WORK_STEP_SECONDS:-5}"
  wk_now=$(date +%s)
  [ "$((wk_now - wk_looked))" -ge "${WORK_POLL_SECONDS:-60}" ] || continue
  wk_looked=$wk_now
  [ "$((wk_now - wk_start))" -lt "$(( $(work_join_minutes) * 60 ))" ] || continue
  wk_alive=$(work_alive)
  [ "$wk_alive" -gt 0 ] && [ "$wk_alive" -lt "${WORK_TICKS_MAX:-3}" ] || continue
  work_settled || continue
  wk_run=$(work_owed_run)
  [ -n "$wk_run" ] || continue
  work_take "$wk_run"
  wk_count=$((wk_count + 1)); wk_newest=$wk_now; wk_runs="$wk_runs $wk_count:$wk_run"
  echo "a later look asked for more agents (run $wk_run), so they start now, beside the running round"
  SIPNSHIP_WAKE_JOIN=yes; export SIPNSHIP_WAKE_JOIN; work_tick "$wk_count"; unset SIPNSHIP_WAKE_JOIN
done
wait

# A tick that failed took nothing up: its run does the work itself when this job ends.
for wk_r in $wk_runs; do
  [ "$(cat "$wk_dir/${wk_r%%:*}.rc" 2>/dev/null)" = 0 ] || work_untake "${wk_r#*:}"
done
wk_rc=$(cat "$wk_dir/1.rc" 2>/dev/null)
rm -rf "$wk_dir" 2>/dev/null
exit "${wk_rc:-1}"
