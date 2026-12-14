#!/bin/sh
# The one way anything here takes a lock between processes. Sourced; functions only.
#
# Never `mkdir` as a lock. On the Linux build machines `mkdir` is the Rust
# rewrite (uutils coreutils), and two processes making one folder at the same
# instant both succeeded (95 to 100 rounds in 100, on the Linux disk, /tmp and
# a mounted Windows drive). Creating a file that must not exist, which the shell
# itself does with `set -C` (O_EXCL, no program started), was exclusive in every
# place tried: dash and bash, Linux, a mounted Windows drive, Git Bash.
#
# A lock is a file holding two lines: the holder's pid and the epoch second it
# was taken. A lock older than its bound is a holder that died, and is broken.

# _lock_make FILE: create FILE holding this process and now, only if it does not exist.
_lock_make() { ( set -C; printf '%s\n%s\n' "$$" "$(date +%s)" > "$1" ) 2>/dev/null; }

# _lock_old FILE BOUND: success when FILE exists and its stamp is older than BOUND
# seconds (a stamp that cannot be read counts as old once a second has passed).
_lock_old() {
  lo_at=$(sed -n 2p "$1" 2>/dev/null | tr -d '\r')
  if [ -z "$lo_at" ] && [ -e "$1" ]; then sleep 1; lo_at=$(sed -n 2p "$1" 2>/dev/null | tr -d '\r'); fi
  [ -e "$1" ] || return 1
  case "$lo_at" in ''|*[!0-9]*) lo_at=0 ;; esac
  [ $(( $(date +%s) - lo_at )) -gt "$2" ]
}

# lock_take FILE [BOUND_SECONDS]: success when this process now holds FILE.
# Without a bound a held lock is never broken. Never prints.
#
# Breaking a dead holder's lock is itself taken under a guard file, so that of
# several processes that find it stale exactly one removes it, and a lock a
# faster process has just taken is never removed by a slower one.
lock_take() {
  _lock_make "$1" && return 0
  [ -n "${2:-}" ] || return 1
  _lock_old "$1" "$2" || return 1
  if ! _lock_make "$1.brk"; then
    _lock_old "$1.brk" 60 && rm -f "$1.brk" 2>/dev/null # a guard left by a process that died
    return 1
  fi
  lt_rc=1
  if _lock_old "$1" "$2"; then rm -f "$1" 2>/dev/null; _lock_make "$1" && lt_rc=0; fi
  rm -f "$1.brk" 2>/dev/null
  return "$lt_rc"
}

# lock_holder FILE: "PID EPOCH" of whoever holds it, or nothing.
lock_holder() {
  [ -f "$1" ] || return 0
  printf '%s %s\n' "$(sed -n 1p "$1" 2>/dev/null | tr -d '\r')" "$(sed -n 2p "$1" 2>/dev/null | tr -d '\r')"
}

# lock_give FILE: let go, only when this process holds it.
lock_give() {
  [ "$(sed -n 1p "$1" 2>/dev/null | tr -d '\r')" = "$$" ] || return 0
  rm -f "$1" 2>/dev/null
  return 0
}
