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
RN_BREAK=yes rn_run
eq "a step that fails inside the tick is named, with its command" "1" "$(grep -c "^Requests could not be read through: reading the rush order (rush_order" "$rn/log")"
eq "a failed step still lets the drain carry on" "1" "$(grep -c '^carried-on' "$rn/log")"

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

