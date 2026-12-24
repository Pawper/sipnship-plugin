section 'requests never stop the drain (queue)'
# A land-now on the service road, under set -e, in a checkout that has no batch record yet.
rn=$(mktemp -d); mkdir -p "$rn/bin" "$rn/q"
cat > "$rn/bin/gh" <<'GH'
#!/bin/sh
printf 'gh %s\n' "$*" >> "$RN_LOG"
case "$*" in
  *"--jq .merged"*) echo true ;;
  *"pulls/1336"*) printf 'open\tabc123\tclean\n' ;;
esac
exit 0
GH
cat > "$rn/bin/curl" <<'CURL'
#!/bin/sh
cat > /dev/null
case "$*" in
  *"-X POST"*) printf 'curl %s\n' "$*" >> "$RN_LOG" ;;
  *"queue/requests/open"*) printf 'r9\tland-now\t1336\tmaya\tthe rooftop-garden watering page\n' ;;
esac
exit 0
CURL
chmod +x "$rn/bin/gh" "$rn/bin/curl"
cat > "$rn/tick.sh" <<RNS
#!/bin/sh
here="$root/templates/scripts/ci"
case "\$1" in --serial|--batch) printf '%s %s\n' "\${1#--}" "\$*" >> "\$RN_LOG"; exit 0 ;; esac
set -e
. "\$here/lib.sh"
for rn_f in "\$here"/queue/rules-*.sh; do . "\$rn_f"; done
. "\$here/queue/requests.sh"
. "\$here/queue/rush.sh"
tab=\$(printf '\t'); flaky_dir="\$RN_DIR/q"; log_file="\$RN_DIR/q/log"; base=main; rules=""
say() { printf '%s\n' "\$*" >> "\$RN_LOG"; }
gh_write() { gh "\$@"; }
service_sign_in() { sv_token=t; sv_id=77; return 0; }
pr_rollup() { echo "\${RN_ROLLUP:-green}"; }
QUEUE_SERVICE_AUTH_LOADED=1
iso_epoch() { date -u -d "\$1" +%s; }
. "\$here/queue/line-read.sh"
if [ -n "\$RN_BREAK" ]; then rush_order() { return 3; }; fi
requests_tick drain
echo carried-on >> "\$RN_LOG"
RNS
rn_run() { : > "$rn/log"; rm -f "$rn/q/batch.members" "$rn/q/requests.done" "$rn/q/requests.after"; ( PATH="$rn/bin:$PATH"; export PATH; RN_LOG="$rn/log"; RN_DIR="$rn"; export RN_LOG RN_DIR RN_ROLLUP; sh "$rn/tick.sh" ) >/dev/null 2>&1; }
rn_run
eq "a land-now open on the service road lands the change" "1" "$(grep -c '^serial --serial.* 1336' "$rn/log")"
eq "the landed request is answered" "1" "$(grep -c 'requests/r9/outcome' "$rn/log")"
eq "the tick returns to the drain" "1" "$(grep -c '^carried-on' "$rn/log")"
# Land next goes into the next batch, at its front (#3697): the tick lands nothing for it; it notes every
# open landing request, in the order asked, and the round that follows puts them first in its pick.
cat > "$rn/bin/gh" <<'GH'
#!/bin/sh
printf 'gh %s\n' "$*" >> "$RN_LOG"
case "$*" in
  *"--jq .merged"*) echo true ;;
  *"pulls/48"*) printf 'open\tsha48\tclean\n' ;;
  *"pulls/51"*) printf 'open\tsha51\tclean\n' ;;
esac
exit 0
GH
cat > "$rn/bin/curl" <<'CURL'
#!/bin/sh
cat > /dev/null
case "$*" in
  *"-X POST"*) printf 'curl %s\n' "$*" >> "$RN_LOG" ;;
  *"queue/requests/open"*) printf 'r1\tland-next\t48\tmaya\t\nr2\tland-next\t51\tmaya\t\n' ;;
esac
exit 0
CURL
chmod +x "$rn/bin/gh" "$rn/bin/curl"
rn_run
eq "two land-next asks land nothing at the tick: the round that follows takes them" "0" "$(grep -c '^batch ' "$rn/log")"
eq "nothing of them runs a separate serial merge" "0" "$(grep -c '^serial ' "$rn/log")"
eq "neither is answered yet: each is answered once it has landed" "0" "$(grep -cE 'requests/r[12]/outcome' "$rn/log")"
eq "the round reads both, in the order asked" "48 51" "$(cut -f3 "$rn/q/rush.asked" | tr '\n' ' ' | sed 's/ $//')"
# One land-next alone lands nothing at the tick either: the round puts it first.
cat > "$rn/bin/curl" <<'CURL'
#!/bin/sh
cat > /dev/null
case "$*" in
  *"-X POST"*) printf 'curl %s\n' "$*" >> "$RN_LOG" ;;
  *"queue/requests/open"*) printf 'r1\tland-next\t48\tmaya\t\n' ;;
esac
exit 0
CURL
chmod +x "$rn/bin/curl"
rn_run
eq "one land-next alone lands nothing at the tick either" "0 0" "$(grep -c '^serial --serial.* 48' "$rn/log") $(grep -c '^batch ' "$rn/log")"
# A land-next not yet green when the queue looks says why instead of staying
# silent, and nothing lands for it; it is not the end, so it is read fresh
# again next tick rather than closed out (#2757).
RN_ROLLUP=pending rn_run
eq "not green yet says why instead of silence" "1" "$(grep -c 'requests/r1/outcome' "$rn/log")"
eq "the outcome recorded is not-green, never a silent nothing" "1" "$(grep -c '{\"outcome\":\"not-green\"}' "$rn/log")"
eq "nothing lands for it while it is not green" "0 0" "$(grep -c '^serial ' "$rn/log") $(grep -c '^batch ' "$rn/log")"
# A change whose checks never ran while it waited for the line (#5190): the ask starts them, once, and says so.
cat > "$rn/bin/gh" <<'GH'
#!/bin/sh
printf 'gh %s\n' "$*" >> "$RN_LOG"
case "$*" in
  *"CI part: "*) echo 0 ;;
  *"commits/sha48/statuses"*) printf "pending\tWaiting for SipNShip's line to check this change\t2026-01-05T09:00:00Z\n" ;;
  *"matching-refs/queue/checks-sha48"*) [ ! -e "$RN_DIR/marked" ] || echo refs/queue/checks-sha48 ;;
  *"git/refs"*) : > "$RN_DIR/marked" ;;
  *"pulls/48"*) printf 'open\tsha48\tclean\n' ;;
esac
exit 0
GH
rm -f "$rn/marked" "$rn/q/requests.started"
RN_ROLLUP=pending rn_run
eq "a change whose checks never ran has them started by the ask" "1" "$(grep -c 'ci.yml/dispatches.*inputs\[pr\]=48' "$rn/log")"
eq "and the answer says so, never not-green" "1 0" "$(grep -c '{"outcome":"checks-started"}' "$rn/log") $(grep -c '{"outcome":"not-green"}' "$rn/log")"
rm -f "$rn/q/requests.started"
RN_ROLLUP=pending rn_run
eq "a later ask starts them no second time" "0" "$(grep -c 'ci.yml/dispatches' "$rn/log")"
RN_BREAK=yes rn_run
eq "a step that fails inside the tick is named, with its command" "1" "$(grep -c "^Requests could not be read through: reading the rush order (rush_order" "$rn/log")"
eq "a failed step still lets the drain carry on" "1" "$(grep -c '^carried-on' "$rn/log")"
# A pending word older than the checks' own time limit, left by a machine that died, counts as none (#3960).
cat > "$rn/bin/gh" <<'GH'
#!/bin/sh
printf 'gh %s\n' "$*" >> "$RN_LOG"
case "$*" in
  *"commits/sha48/statuses"*) printf 'pending\tRunning the checks this change needs\t%s\n' "${RN_SAID_AT:-2026-01-05T09:00:00Z}" ;;
  *"matching-refs/queue/checks-sha48"*) [ ! -e "$RN_DIR/marked" ] || echo refs/queue/checks-sha48 ;;
  *"git/refs"*) : > "$RN_DIR/marked" ;;
  *"pulls/48"*) printf 'open\tsha48\tclean\n' ;;
esac
exit 0
GH
rm -f "$rn/marked" "$rn/q/requests.started"
RN_ROLLUP=pending rn_run
eq "a run pending past the time limit has the checks started again" "1" "$(grep -c 'ci.yml/dispatches.*inputs\[pr\]=48' "$rn/log")"
rm -f "$rn/marked" "$rn/q/requests.started"
RN_SAID_AT=$(date -u +%Y-%m-%dT%H:%M:%SZ) RN_ROLLUP=pending rn_run
eq "a run still within its time limit is left to run" "0" "$(grep -c 'ci.yml/dispatches' "$rn/log")"
rm -f "$rn/q/requests.started"
# Pause and resume (spec 009): a pause holds a change for orchestration with one
# label and asks nobody anything; resume takes that label off, so nothing is left
# that still holds it. The change's labels live in a file the stub reads and writes.
cat > "$rn/bin/gh" <<'GH'
#!/bin/sh
printf 'gh %s\n' "$*" >> "$RN_LOG"
case "$*" in
  *"--jq .merged"*) echo true ;;
  *"-X POST"*"issues/48/labels"*) printf 'queue:paused\n' >> "$RN_DIR/labels" ;;
  *"-X DELETE"*"issues/48/labels/queue:paused"*) grep -vx 'queue:paused' "$RN_DIR/labels" > "$RN_DIR/labels.new"; mv "$RN_DIR/labels.new" "$RN_DIR/labels" ;;
  *"issues/48/labels"*) tr '\n' ',' < "$RN_DIR/labels" | sed 's/,$//'; echo ;;
  *"pulls/48"*"labels"*) cat "$RN_DIR/labels"; printf '\001Water the beds at dawn.\n' ;;
  *"pulls/48"*) printf 'open\tsha48\tclean\n' ;;
esac
exit 0
GH
cat > "$rn/bin/curl" <<'CURL'
#!/bin/sh
cat > /dev/null
case "$*" in
  *"-X POST"*) printf 'curl %s\n' "$*" >> "$RN_LOG" ;;
  *"queue/requests/open"*) printf '%s\n' "$RN_OPEN" ;;
esac
exit 0
CURL
chmod +x "$rn/bin/gh" "$rn/bin/curl"
printf 'bug\n' > "$rn/labels"
RN_OPEN=$(printf 'p1\tpause\t48\tmaya\tthe frost alert goes first') rn_run
eq "a pause puts the one pause label on the change" "1" "$(grep -cx 'queue:paused' "$rn/labels")"
eq "and answers with the state read back: paused" "1" "$(grep -c '{\"outcome\":\"paused\"}.*requests/p1/outcome' "$rn/log")"
eq "a pause asks nobody: no comment, no mention, no issue moved to waiting on the owner" "0 0 0" "$(grep -c 'comments' "$rn/log") $(grep -c '@[A-Za-z]' "$rn/log") $(grep -c 'state:' "$rn/log")"
eq "a paused change reads as paused, not held for a read" "paused, asking nobody" "$(held_reason "$(cat "$rn/labels")" 'Water the beds at dawn.')"
RN_OPEN=$(printf 'l1\tland-next\t48\tmaya\t') rn_run
eq "a land request on a paused change lands nothing" "0 0" "$(grep -c '^serial ' "$rn/log") $(grep -c '^batch ' "$rn/log")"
eq "and is answered not landed because it is paused, not with the pause's own word" "1 0" "$(grep -c '{\"outcome\":\"land-paused\"}.*requests/l1/outcome' "$rn/log") $(grep -c '{\"outcome\":\"paused\"}.*requests/l1/outcome' "$rn/log")"
RN_OPEN=$(printf 'r1\tresume\t48\tmaya\t') rn_run
eq "resume takes the pause label off and keeps the others" "0 1" "$(grep -cx 'queue:paused' "$rn/labels") $(grep -cx 'bug' "$rn/labels")"
eq "and answers with the state read back: resumed" "1" "$(grep -c '{\"outcome\":\"resumed\"}.*requests/r1/outcome' "$rn/log")"
eq "resume asks nobody either" "0 0" "$(grep -c 'comments' "$rn/log") $(grep -c 'state:' "$rn/log")"
eq "nothing is left that holds it" "" "$(held_reason "$(cat "$rn/labels")" 'Water the beds at dawn.')"
RN_OPEN=$(printf 'l2\tland-now\t48\tmaya\t') rn_run
eq "once resumed, a land request lands it" "1" "$(grep -c '^serial --serial.* 48' "$rn/log")"
eq "a resume whose label stays answers still paused, never resumed" "still-paused" "$( . "$root/templates/scripts/ci/queue/pause.sh"; pause_outcome resume "$(printf 'bug\nqueue:paused')")"
eq "a pause whose label is not on yet answers nothing, so it is tried again" "" "$( . "$root/templates/scripts/ci/queue/pause.sh"; pause_outcome pause 'bug')"
# A Land now on a paused change stops nobody's checks (#3897): the request is answered and dropped before the rush
# reads it, so no other change's running checks are cancelled; the same request on a change that is not paused does.
cat > "$rn/bin/gh" <<'GH'
#!/bin/sh
printf 'gh %s\n' "$*" >> "$RN_LOG"
case "$*" in
  *"--jq .merged"*) echo true ;;
  *"actions/runs?status=in_progress"*) printf '101\tin_progress\tpull_request\tfrost-alert\t51\tsha51\n' ;;
  *"pulls/48"*"labels"*) cat "$RN_DIR/labels"; printf '\001Water the beds at dawn.\n' ;;
  *"pulls/48"*) printf 'open\tsha48\tclean\n' ;;
esac
exit 0
GH
chmod +x "$rn/bin/gh"
printf 'bug\nqueue:paused\n' > "$rn/labels"
RN_OPEN=$(printf 'n1\tland-now\t48\tmaya\t') rn_run
eq "a Land now on a paused change cancels no run" "0" "$(grep -c 'runs/.*/cancel' "$rn/log")"
eq "it is answered not landed because it is paused, once" "1" "$(grep -c '{\"outcome\":\"land-paused\"}.*requests/n1/outcome' "$rn/log")"
eq "it lands nothing and the drain carries on" "0 1" "$(grep -c '^serial ' "$rn/log") $(grep -c '^carried-on' "$rn/log")"
eq "the log names a pause as a pause, not a hold" "1 0" "$(grep -c 'request: not landing #48, it is paused' "$rn/log") $(grep -c 'it is held' "$rn/log")"
printf 'bug\n' > "$rn/labels"
RN_OPEN=$(printf 'n2\tland-now\t48\tmaya\t') rn_run
eq "the same Land now on a change that is not paused cancels the other change's run" "1" "$(grep -c 'runs/101/cancel' "$rn/log")"
# A failing GitHub: the label write and the label read refused, in the queue's own call form (set -e on, the tick's
# own shell). Nothing is answered, nothing is said wrongly, and the drain carries on to what is next.
cat > "$rn/bin/gh" <<'GH'
#!/bin/sh
printf 'gh %s\n' "$*" >> "$RN_LOG"
case "$*" in
  *"issues/48/labels"*) echo "HTTP 502: bad gateway" >&2; exit 1 ;;
  *"--jq .merged"*) echo true ;;
esac
exit 0
GH
chmod +x "$rn/bin/gh"
RN_OPEN=$(printf 'f1\tpause\t48\tmaya\tthe frost alert goes first') rn_run
eq "a pause whose label write and read are both refused answers nothing, so it is tried again" "0" "$(grep -c 'requests/f1/outcome' "$rn/log")"
eq "and the drain is not stopped, and no failure is said for it" "1 0" "$(grep -c '^carried-on' "$rn/log") $(grep -c '^Requests could not be read through' "$rn/log")"
RN_OPEN=$(printf 'f2\tresume\t48\tmaya\t') rn_run
eq "a resume refused the same way answers nothing and the drain goes on" "0 1" "$(grep -c 'requests/f2/outcome' "$rn/log") $(grep -c '^carried-on' "$rn/log")"
# Its checks stopped for a rush are not started again after it, while it is paused; they start when it is resumed.
cat > "$rn/ro.sh" <<RNS
#!/bin/sh
here="$root/templates/scripts/ci"
. "\$here/lib.sh"
for ro_f in "\$here"/queue/rules-*.sh; do . "\$ro_f"; done
. "\$here/queue/requests.sh"
. "\$here/queue/rush.sh"
tab=\$(printf '\t'); flaky_dir="\$RN_DIR/q"; base=main
say() { printf '%s\n' "\$*" >> "\$RN_LOG"; }
gh_write() { gh "\$@"; }
rush_resume_one "\$1"
echo "out=\$ro_out" >> "\$RN_LOG"
RNS
cat > "$rn/bin/gh" <<'GH'
#!/bin/sh
printf 'gh %s\n' "$*" >> "$RN_LOG"
case "$*" in
  *"pulls/48"*) printf 'open\tfrost-alert\tsha48\t%s\n' "$RN_LABELS" ;;
  *"workflows/ci.yml/runs"*) printf '101\tsha48\tcompleted\tcancelled\n' ;;
esac
exit 0
GH
chmod +x "$rn/bin/gh"
: > "$rn/log"; printf '48\t101\t1\tsha48\t51\n' > "$rn/q/rush.paused"
( PATH="$rn/bin:$PATH"; export PATH; RN_LOG="$rn/log"; RN_DIR="$rn"; RN_LABELS="bug,queue:paused"; export RN_LOG RN_DIR RN_LABELS; sh "$rn/ro.sh" 48 ) >/dev/null 2>&1
eq "after a rush a paused change's checks are not started again, its pause is just ended and said" "0 1 1" "$(grep -c 'rerun-failed-jobs' "$rn/log") $(grep -c 'is paused on purpose, so its checks are not started again' "$rn/log") $(grep -c '^out=done' "$rn/log")"
: > "$rn/log"
( PATH="$rn/bin:$PATH"; export PATH; RN_LOG="$rn/log"; RN_DIR="$rn"; RN_LABELS="bug"; export RN_LOG RN_DIR RN_LABELS; sh "$rn/ro.sh" 48 ) >/dev/null 2>&1
eq "and one that is not paused is started again as before" "1" "$(grep -c 'runs/101/rerun-failed-jobs' "$rn/log")"
: > "$rn/log"
cat > "$rn/pr.sh" <<RNS
#!/bin/sh
here="$root/templates/scripts/ci"
. "\$here/lib.sh"
. "\$here/queue/pause.sh"
say() { printf '%s\n' "\$*" >> "\$RN_LOG"; }
gh_write() { gh "\$@"; }
pause_restart 48
RNS
( PATH="$rn/bin:$PATH"; export PATH; RN_LOG="$rn/log"; RN_DIR="$rn"; export RN_LOG RN_DIR; sh "$rn/pr.sh" ) >/dev/null 2>&1
eq "resumed, the checks stopped while it was paused are started again" "1 1" "$(grep -c 'runs/101/rerun-failed-jobs' "$rn/log") $(grep -c 'resume: #48.s checks, stopped while it was paused, are started again' "$rn/log")"
# A change just paused has its running checks stopped (#5518); a change with no run going is left alone.
cat > "$rn/bin/gh" <<'GH'
#!/bin/sh
printf 'gh %s\n' "$*" >> "$RN_LOG"
case "$*" in
  *"pulls/48"*) printf 'open\tfrost-alert\tsha48\n' ;;
  *"workflows/ci.yml/runs"*) printf '%s\n' "$RN_RUNS" ;;
  *"variables/CI_LINE_UNTIL"*) [ "${RN_SWITCH:-}" != unread ] || { echo "HTTP 502: bad gateway" >&2; exit 1; }; echo none ;;
  *"variables/CI_LINE"*) [ "${RN_SWITCH:-}" != unread ] || { echo "HTTP 502: bad gateway" >&2; exit 1; }; echo "${RN_SWITCH:-off}" ;;
esac
exit 0
GH
chmod +x "$rn/bin/gh"
sed 's/^pause_restart 48$/pause_stop 48/' "$rn/pr.sh" > "$rn/ps.sh"
: > "$rn/log"
( PATH="$rn/bin:$PATH"; export PATH; RN_LOG="$rn/log"; RN_DIR="$rn"; RN_RUNS="101"; export RN_LOG RN_DIR RN_RUNS; sh "$rn/ps.sh" ) >/dev/null 2>&1
eq "paused with the line off, the checks going on it are stopped and said" "1 1" "$(grep -c 'runs/101/cancel' "$rn/log") $(grep -c "pause: #48's running checks are stopped" "$rn/log")"
: > "$rn/log"
( PATH="$rn/bin:$PATH"; export PATH; RN_LOG="$rn/log"; RN_DIR="$rn"; RN_RUNS=""; export RN_LOG RN_DIR RN_RUNS; sh "$rn/ps.sh" ) >/dev/null 2>&1
eq "paused with no checks going, nothing is stopped" "0" "$(grep -c '/cancel' "$rn/log")"
# With the line for runners on, a paused change is sent to no machine again and what was sent runs to its end (spec
# 009): nothing is stopped, and the log says so; a switch that cannot be read stops nothing either.
: > "$rn/log"
( PATH="$rn/bin:$PATH"; export PATH; RN_LOG="$rn/log"; RN_DIR="$rn"; RN_RUNS="101"; RN_SWITCH=on; export RN_LOG RN_DIR RN_RUNS RN_SWITCH; sh "$rn/ps.sh" ) >/dev/null 2>&1
eq "paused with the line on, the checks already sent run to their end" "0 1" "$(grep -c '/cancel' "$rn/log") $(grep -c 'pause: #48 is paused; the line sends it to no machine, and checks already sent run to their end' "$rn/log")"
: > "$rn/log"
( PATH="$rn/bin:$PATH"; export PATH; RN_LOG="$rn/log"; RN_DIR="$rn"; RN_RUNS="101"; RN_SWITCH=unread; export RN_LOG RN_DIR RN_RUNS RN_SWITCH; sh "$rn/ps.sh" ) >/dev/null 2>&1
eq "paused with the line's switch unread, nothing is stopped and that is said" "0 1" "$(grep -c '/cancel' "$rn/log") $(grep -c "the line's switch could not be read" "$rn/log")"
# The two paths end to end, through the request itself rather than the inner step: a resume request on a change whose
# checks were stopped starts them again, and a land request on a paused change is answered not landed.
cat > "$rn/rp.sh" <<RNS
#!/bin/sh
here="$root/templates/scripts/ci"
. "\$here/lib.sh"
. "\$here/queue/rules-serial.sh"
. "\$here/queue/requests.sh"
flaky_dir="\$RN_DIR/q"
say() { printf '%s\n' "\$*" >> "\$RN_LOG"; }
gh_write() { gh "\$@"; }
requests_answer() { printf 'answer %s %s %s %s\n' "\$1" "\$2" "\$3" "\$4" >> "\$RN_LOG"; }
case "\$1" in
  resume) requests_pause r7 resume 48 ;;
  land) requests_drop_held "\$(printf 'l7\tland-next\t48\tmaya\t')"; printf 'kept %s\n' "\$(cat "\$flaky_dir/requests.kept")" >> "\$RN_LOG" ;;
esac
RNS
cat > "$rn/bin/gh" <<'GH'
#!/bin/sh
printf 'gh %s\n' "$*" >> "$RN_LOG"
case "$*" in
  *"-X DELETE"*"issues/48/labels/queue:paused"*) : ;;
  *"issues/48/labels"*) echo "bug" ;;
  *"pulls/48"*"labels"*) printf 'bug\nqueue:paused\001Water the beds at dawn.\n' ;;
  *"pulls/48"*) printf 'open\tfrost-alert\tsha48\n' ;;
  *"workflows/ci.yml/runs"*) printf '101\tsha48\tcompleted\tcancelled\n' ;;
esac
exit 0
GH
chmod +x "$rn/bin/gh"
: > "$rn/log"; : > "$rn/q/rush.paused"
( PATH="$rn/bin:$PATH"; export PATH; RN_LOG="$rn/log"; RN_DIR="$rn"; export RN_LOG RN_DIR; sh "$rn/rp.sh" resume ) >/dev/null 2>&1
eq "a resume request answers resumed and starts the checks its pause stopped" "1 1" "$(grep -c '^answer r7 resume 48 resumed' "$rn/log") $(grep -c 'runs/101/rerun-failed-jobs' "$rn/log")"
: > "$rn/log"
( PATH="$rn/bin:$PATH"; export PATH; RN_LOG="$rn/log"; RN_DIR="$rn"; export RN_LOG RN_DIR; sh "$rn/rp.sh" land ) >/dev/null 2>&1
eq "a land request on a paused change is answered not landed because it is paused, and goes no further" "1 1 0" "$(grep -c '^answer l7 land-next 48 land-paused' "$rn/log") $(grep -c 'not landed, because it is paused' "$rn/log") $(grep -c 'kept l7' "$rn/log")"

eq "a run queued past ten minutes no longer blocks a local landing" "" "$(remote_drain_reason "79	queued	1000" 1720)"
eq "a run in progress past ten minutes still blocks" "the Queue drain on GitHub started 12 minute(s) ago is still running (run 77)" "$(remote_drain_reason "77	in_progress	1000" 1720)"
eq "a run queued under ten minutes still blocks" "the Queue drain on GitHub started 3 minute(s) ago is queued (run 78)" "$(remote_drain_reason "78	queued	1540" 1720)"
eq "a stuck run is named" "the Queue drain on GitHub (run 79) has sat queued for 12 minute(s) and started no job" "$( . "$root/templates/scripts/ci/queue/state.sh"; remote_drain_stuck "79	queued	1000" 1720)"
eq "a run that started is not called stuck" "" "$( . "$root/templates/scripts/ci/queue/state.sh"; remote_drain_stuck "77	in_progress	1000" 1720)"
# A drain that fails while requests are open starts one more, once.
cat > "$rn/bin/gh" <<'GH'
#!/bin/sh
printf 'gh %s\n' "$*" >> "$RN_LOG"
case "$*" in
  *"variables/QUEUE_DRAIN_RETRIED"*"--jq"*) printf '%s\n' "$RN_RETRIED" ;;
esac
exit 0
GH
rn_retry() { : > "$rn/log"; ( PATH="$rn/bin:$PATH"; export PATH; RN_LOG="$rn/log"; RN_RETRIED=$1; export RN_LOG RN_RETRIED
  . "$root/templates/scripts/ci/queue/state.sh"; flaky_dir="$rn/q"; base=main; log_file="$rn/q/log"; drain_retry_once ) >/dev/null 2>&1; }
mkdir -p "$rn/proj/.github/workflows"; : > "$rn/proj/.github/workflows/queue-drain.yml"
: > "$rn/q/requests.open"
( cd "$rn/proj"; rn_retry 0 )
eq "a failed drain with requests open starts one more drain" "1" "$(grep -c 'queue-drain.yml/dispatches' "$rn/log")"
( cd "$rn/proj"; rn_retry "$(date +%s)" )
eq "a second failure inside the gap starts none" "0" "$(grep -c 'queue-drain.yml/dispatches' "$rn/log")"
rm -f "$rn/q/requests.open"
( cd "$rn/proj"; rn_retry 0 )
eq "a failed drain with no requests open starts none" "0" "$(grep -c 'queue-drain.yml/dispatches' "$rn/log")"
# A retry variable that does not exist answers 404 with a JSON body: it reads as not set, and the drain's exit goes on.
: > "$rn/q/requests.open"
( cd "$rn/proj"; rn_retry '{"message":"Not Found","documentation_url":"https://docs.github.com/rest/actions/variables#get-a-repository-variable","status":"404"}' ); rn_rc=$?
eq "a missing retry variable reads as not set: the retry starts and the exit is clean" "0 1" "$rn_rc $(grep -c 'queue-drain.yml/dispatches' "$rn/log")"
# The job's own token may not read a variable at all: a 403 body reads as not set as well.
( cd "$rn/proj"; rn_retry '{"message":"Resource not accessible by integration","documentation_url":"https://docs.github.com/rest/actions/variables#get-a-repository-variable","status":"403"}' ); rn_rc=$?
eq "a refused variable read reads as not set too" "0 1" "$rn_rc $(grep -c 'queue-drain.yml/dispatches' "$rn/log")"
rm -f "$rn/q/requests.open"

# A resume while a rush has the machines alone starts nothing at once: the rush's own restart does, once it has landed (#3897).
cat > "$rn/bin/gh" <<'GH'
#!/bin/sh
printf 'gh %s\n' "$*" >> "$RN_LOG"
case "$*" in
  *"pulls/48"*) printf 'open\tfrost-alert\tsha48\n' ;;
  *"workflows/ci.yml/runs"*) printf '101\tsha48\tcompleted\tcancelled\n' ;;
esac
exit 0
GH
chmod +x "$rn/bin/gh"
cat > "$rn/pr2.sh" <<RNS
#!/bin/sh
set -e
here="$root/templates/scripts/ci"
. "\$here/lib.sh"
. "\$here/queue/pause.sh"
flaky_dir="\$RN_DIR/q"
say() { printf '%s\n' "\$*" >> "\$RN_LOG"; }
gh_write() { gh "\$@"; }
rt_rush="\$RN_RUSH"
pause_restart 48
echo "alive" >> "\$RN_LOG"
RNS
: > "$rn/log"; : > "$rn/q/rush.paused"
( PATH="$rn/bin:$PATH"; export PATH; RN_LOG="$rn/log"; RN_DIR="$rn"; RN_RUSH=51; export RN_LOG RN_DIR RN_RUSH; sh "$rn/pr2.sh" ) >/dev/null 2>&1
eq "resumed while a rush has the machines, its stopped checks are not started at once, and the shell goes on under set -e" "0 1 1" "$(grep -c 'rerun-failed-jobs' "$rn/log") $(grep -c 'resumed while #51 has the machines' "$rn/log") $(grep -c '^alive' "$rn/log")"
eq "the rush's own record keeps it, so the rush starts it when it has landed" "48 101 sha48 51" "$(awk -F'\t' '{ print $1, $2, $4, $5 }' "$rn/q/rush.paused")"
: > "$rn/log"; : > "$rn/q/rush.paused"
( PATH="$rn/bin:$PATH"; export PATH; RN_LOG="$rn/log"; RN_DIR="$rn"; RN_RUSH=""; export RN_LOG RN_DIR RN_RUSH; sh "$rn/pr2.sh" ) >/dev/null 2>&1
eq "with no rush on, a resume starts them as before, and writes no record" "1 0" "$(grep -c 'runs/101/rerun-failed-jobs' "$rn/log") $(wc -l < "$rn/q/rush.paused" | tr -d ' ')"
# The same function with a gh that fails: the shell is not ended.
cat > "$rn/bin/gh" <<'GH'
#!/bin/sh
printf 'gh %s\n' "$*" >> "$RN_LOG"
exit 1
GH
chmod +x "$rn/bin/gh"; : > "$rn/log"
( PATH="$rn/bin:$PATH"; export PATH; RN_LOG="$rn/log"; RN_DIR="$rn"; RN_RUSH=51; export RN_LOG RN_DIR RN_RUSH; sh "$rn/pr2.sh" ) >/dev/null 2>&1
eq "a failing gh never ends the drain's shell (set -e) in the restart" "1" "$(grep -c '^alive' "$rn/log")"
# The queue's own sentence has a part for a change paused on purpose, and for one whose checks a rush stopped.
rn_say=$(. "$root/templates/scripts/ci/publish-lib.sh"; publish_say "$(printf '48\tWater the beds at dawn\tpaused-on-purpose\tpaused on purpose')" "" "" "" "" "" "" idle "")
eq "one change paused on purpose reads in the summary, not as a dangling colon" "1 0" "$(printf '%s\n' "$rn_say" | grep -c '1 pull request is open: 1 is paused on purpose (#48)\.') $(printf '%s\n' "$rn_say" | grep -c ': \.')"
rn_say=$(. "$root/templates/scripts/ci/publish-lib.sh"; publish_say "$(printf '48\tWater the beds\tpaused-on-purpose\tx\n51\tFrost alert\tpaused\ty\n52\tShade cloth\tgreen\tz')" "" "" "" "" "" "" idle "")
eq "a rush's pause and a pause on purpose are told apart, beside the green one" "yes" "$(printf '%s\n' "$rn_say" | grep -q '3 pull requests are open: 1 is green and waiting to merge (#52); 1 is paused on purpose (#48); 1 has its checks stopped for another change (#51)\.' && echo yes)"
