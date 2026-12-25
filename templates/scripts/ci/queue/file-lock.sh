#!/bin/sh
# The queue's own lock file taken in one exclusive step (#4496). Sourced by
# queue/state.sh; functions only.
#
# Same idea as plugin/hooks/scripts/lock-lib.sh (a file made under the shell's
# `set -C`, O_EXCL, exclusive on Windows and on the Linux build machines where
# `mkdir` is not), kept as its own few lines because the queue's scripts are
# copied to other projects (plugin/templates/), which do not carry the plugin's
# hooks. The file keeps its record: "pid<TAB>started_epoch<TAB>mode".

# queue_make_new FILE [TEXT]: the queue's one exclusive make, for a lock or any record that only one caller may
# take: success when FILE did not exist and now holds TEXT (this process's number when none is given).
queue_make_new() { ( set -C; printf '%s\n' "${2:-$$}" > "$1" ) 2>/dev/null; }

# queue_lock_make: write this queue's record only if the lock file does not exist.
queue_lock_make() { queue_make_new "$lock_file" "$(printf '%s\t%s\t%s' "$$" "$(date +%s)" "--$mode")"; }

# queue_lock_claim: success when this queue now holds the lock file. A file whose
# holder is gone or too old (queue_lock_reason prints nothing) is taken over
# under a guard file, so that of several queues finding it stale exactly one
# removes it, and a lock a faster queue has just taken is never removed.
queue_lock_claim() {
  queue_lock_make && return 0
  qc_l=$(cat "$lock_file" 2>/dev/null || true)
  qc_pid=${qc_l%%	*}
  qc_alive=no; [ -n "$qc_pid" ] && kill -0 "$qc_pid" 2>/dev/null && qc_alive=yes
  [ -z "$(queue_lock_reason "$qc_l" "$(date +%s)" "$qc_alive")" ] || return 1
  if ! queue_make_new "$lock_file.brk"; then
    # a guard left by a queue that died is cleared after a minute
    [ -z "$(find "$lock_file.brk" -mmin +1 2>/dev/null)" ] || rm -f "$lock_file.brk" 2>/dev/null
    return 1
  fi
  qc_rc=1
  if [ "$(cat "$lock_file" 2>/dev/null || true)" = "$qc_l" ]; then rm -f "$lock_file" 2>/dev/null; queue_lock_make && qc_rc=0; fi
  rm -f "$lock_file.brk" 2>/dev/null
  return "$qc_rc"
}

# queue_lock_lost: another queue took the lock file between our look and our take.
# Lets go of the lock on GitHub that was just taken, says who holds it, and ends.
queue_lock_lost() {
  remote_lock_release
  queue_busy_say "$(queue_lock_reason "$(cat "$lock_file" 2>/dev/null || true)" "$(date +%s)" yes)"
}
