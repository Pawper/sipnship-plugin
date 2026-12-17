#!/bin/sh
# node_run LOG ARGS...: one node:test run that a program its tests started cannot hold open for hours.
#
# `node --test` waits for a test file's process to end, and that process waits for anything the file left running (a
# helper program a failed check never reached the end of). `--test-timeout` only limits one test while it runs, so a
# file whose tests were all over could stay open for hours. Node still ends each file in its own way, so every result is
# reported; nothing is forced to exit (`--test-force-exit` drops tests that are still to report, and a run said success).
#
# On Linux the run is watched. Every program the run starts carries a mark in its environment, which only its own programs
# have: nothing else on the machine is ever read as a candidate or ended. The run is stuck when its log has stopped
# growing AND no marked program has used any processor time for NODE_RUN_STUCK seconds, a stretch far beyond the longest
# a healthy run was seen to sit (measured in the pull request that added this). Then, and only then, the programs a test
# file started (every marked program but the run and the test files it started) are ended, so the file closes by itself
# and its failure is reported in full. A file that still does not close 30 seconds later is ended too.
# After the run, a short job of the code under test that ends by itself is waited for up to its own time limit with room
# to spare (node_run_job_limit); what is still running after that is ended and named.
#
# Sets node_run_rc (node's exit code) and node_run_left (one line per program left behind and ended, empty when none).
# Where /proc cannot be read (Git Bash on Windows) nothing is watched and the run is left as it was.

NODE_RUN_STUCK=${NODE_RUN_STUCK:-600}
NODE_RUN_POLL=${NODE_RUN_POLL:-5}

node_run() {
  nr_log=$1; shift
  nr_mark="sipnship-test-run-$$-$(date +%s)-$(od -An -N4 -tu4 /dev/urandom 2>/dev/null | tr -d ' ')"
  node_run_left=
  SIPNSHIP_TEST_RUN=$nr_mark node --test "$@" >"$nr_log" 2>&1 &
  nr_pid=$!
  nr_watcher=
  if [ "$(uname -s)" = Linux ] && [ -r /proc/self/environ ]; then
    # The watcher runs beside the shell, which waits for node itself and so notices its end at once. The watcher carries no
    # mark (only node was given it), is ended the moment node has ended, and tells what it ended through a file.
    nr_state=$(mktemp)
    node_run_watch "$nr_pid" "$nr_mark" "$nr_log" "$*" "$nr_state" &
    nr_watcher=$!
  fi
  wait "$nr_pid"
  node_run_rc=$?
  if [ -n "$nr_watcher" ]; then
    kill "$nr_watcher" 2>/dev/null
    wait "$nr_watcher" 2>/dev/null
    node_run_left=$(cat "$nr_state" 2>/dev/null)
    # What the longest quiet stretch was, for measuring the limit from real runs.
    [ -z "${SIPNSHIP_NODE_RUN_TRACE:-}" ] || printf '%s\t%s\n' "$(cat "$nr_state.max" 2>/dev/null || echo 0)" "$*" >> "$SIPNSHIP_NODE_RUN_TRACE"
    node_run_after "$nr_mark" "$*"
  fi
}

# node_run_watch RUNNER MARK LOG WHAT STATE: beside the run, end what it left running once it is stuck (see above). It looks
# at the runner every second with no process started (`kill -0`), and at the log and the processor time every
# NODE_RUN_POLL seconds. What it ended is written to STATE, the longest quiet stretch to STATE.max.
node_run_watch() {
  nw_still=0; nw_size=-1; nw_cpu=-1; nw_max=0; nw_acted=; nw_ticks=0
  while kill -0 "$1" 2>/dev/null; do
    sleep 1
    nw_ticks=$((nw_ticks + 1))
    [ "$nw_ticks" -ge "$NODE_RUN_POLL" ] || continue
    nw_ticks=0
    nw_rows=$(node_run_marked "$2")
    nw_now_size=$(wc -c <"$3" 2>/dev/null | tr -d ' ')
    nw_now_cpu=$(printf '%s\n' "$nw_rows" | awk '{ s += $3 } END { print s + 0 }')
    if [ "$nw_now_size" = "$nw_size" ] && [ "$nw_now_cpu" = "$nw_cpu" ]; then nw_still=$((nw_still + NODE_RUN_POLL)); else nw_still=0; fi
    nw_size=$nw_now_size; nw_cpu=$nw_now_cpu
    if [ "$nw_still" -gt "$nw_max" ]; then nw_max=$nw_still; printf '%s' "$nw_max" > "$5.max"; fi
    node_run_alive "$1" || break # never act once the run is over
    if [ -z "$nw_acted" ] && [ "$nw_still" -ge "$NODE_RUN_STUCK" ]; then
      nw_left=$(printf '%s\n' "$nw_rows" | awk -v r="$1" '$1 != r && $2 != r')
      if [ -n "$nw_left" ]; then
        nw_acted=$(date +%s)
        node_run_end "$nw_left" "the run of $4, which had gone quiet for $nw_still seconds" "$5"
      fi
    elif [ -n "$nw_acted" ] && [ $(( $(date +%s) - nw_acted )) -ge 30 ]; then
      nw_files=$(printf '%s\n' "$nw_rows" | awk -v r="$1" '$2 == r')
      node_run_end "$nw_files" "the run of $4: the test file did not close after what it started was ended" "$5"
      nw_acted=$(date +%s)
    fi
  done
}

# node_run_end ROWS WHAT [STATE]: end each "pid ppid ticks command" row, and add it to node_run_left. What is about to be
# ended is written to STATE BEFORE any of it is ended: once the last program is gone the run can finish within
# milliseconds, and the shell then reads STATE and ends the watcher, so a name written afterwards could be lost, and a file
# whose own tests passed would then fail nothing. NODE_RUN_END_DELAY (seconds) holds the watcher after the ending, for the
# block that proves the order.
node_run_end() {
  ne_new=$(printf '%s\n' "$1" | awk -v w="$2" 'NF { pid = $1; $1 = $2 = $3 = ""; sub(/^ +/, ""); print pid " " $0 " (left running by " w ")" }')
  [ -n "$ne_new" ] || return 0
  node_run_left="${node_run_left:+$node_run_left
}$ne_new"
  [ -z "${3:-}" ] || printf '%s' "$node_run_left" > "$3"
  printf '%s\n' "$1" | while read -r ne_pid ne_ppid ne_ticks ne_cmd; do
    [ -n "$ne_pid" ] || continue
    kill -9 "$ne_pid" 2>/dev/null
  done
  [ -z "${NODE_RUN_END_DELAY:-}" ] || sleep "$NODE_RUN_END_DELAY"
}

# node_run_alive PID: the process is running (a finished one the shell has not yet waited for is not).
node_run_alive() {
  na_state=$(sed -n 's/^.*) \(.\) .*/\1/p' "/proc/$1/stat" 2>/dev/null)
  [ -n "$na_state" ] && [ "$na_state" != Z ]
}

# node_run_after MARK WHAT: once the run has ended, wait for what is on its way out, then end what remains.
node_run_after() {
  na_limit=$(node_run_job_limit)
  na_t0=$(date +%s)
  while [ -n "$(node_run_marked "$1")" ] && [ $(( $(date +%s) - na_t0 )) -lt "$na_limit" ]; do sleep 1; done
  na_rows=$(node_run_marked "$1")
  [ -z "$na_rows" ] || node_run_end "$na_rows" "the run of $2"
}

# node_run_job_limit: how long the longest short job of the code under test may take, with room to spare. The session
# sample waits at most its gap plus its delay, and then bounds its one request by `timeout N`; both are read from the
# script itself, so a change to them moves this. Doubled; 60 seconds when the script cannot be read.
node_run_job_limit() {
  nj_file="$root/hooks/scripts/session-sample.sh"
  nj_gap=$(sed -n 's/^gap=\${SIPNSHIP_SAMPLE_GAP:-\([0-9]*\)}.*/\1/p' "$nj_file" 2>/dev/null | head -n 1)
  nj_delay=$(sed -n 's/^delay=\${SIPNSHIP_SAMPLE_DELAY:-\([0-9]*\)}.*/\1/p' "$nj_file" 2>/dev/null | head -n 1)
  nj_bound=$(sed -n 's/.*bound="timeout \([0-9]*\)".*/\1/p' "$nj_file" 2>/dev/null | head -n 1)
  if [ -n "$nj_gap" ] && [ -n "$nj_delay" ] && [ -n "$nj_bound" ]; then echo $(( (nj_gap + nj_delay + nj_bound) * 2 )); else echo 60; fi
}

# node_run_marked MARK: "pid ppid processor-ticks command" for every live process of this user whose environment holds
# the mark.
node_run_marked() {
  nm_mark=$1
  for nm_dir in /proc/[0-9]*; do
    nm_pid=${nm_dir#/proc/}
    [ "$nm_pid" = "$$" ] && continue
    tr '\0' '\n' 2>/dev/null <"$nm_dir/environ" | grep -qx "SIPNSHIP_TEST_RUN=$nm_mark" || continue
    nm_stat=$(cat "$nm_dir/stat" 2>/dev/null) || continue
    # The name may hold spaces and brackets: the fields are counted after the last ")".
    set -- $(printf '%s' "$nm_stat" | sed 's/^.*) //')
    [ "$1" = Z ] && continue
    printf '%s %s %s %s\n' "$nm_pid" "$2" "$(( ${12:-0} + ${13:-0} ))" "$(tr '\0' ' ' 2>/dev/null <"$nm_dir/cmdline" | cut -c1-160)"
  done
}
