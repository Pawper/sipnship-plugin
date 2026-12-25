#!/bin/sh
# No test writes the git settings of the repository the suite runs from: a
# sign-in header left there stops every fetch and push from every worktree.
# Sourced by tests/run.sh, which compares the settings before the first block
# and after the last.

# own_settings DIR: the local settings of the repository holding DIR, or nothing
# outside one. Branch entries are left out: other work on the same repository
# writes them while a suite runs.
own_settings() { git -C "$1" config --local --list 2>/dev/null | grep -v '^branch\.'; }

# own_settings_changed BEFORE AFTER: the names of the settings that differ
# between two readings, space separated, or nothing. Never a value: a setting
# can hold a sign-in.
own_settings_changed() {
  OS_BEFORE=$1 OS_AFTER=$2 awk '
    BEGIN {
      n = split(ENVIRON["OS_BEFORE"], b, "\n"); for (i = 1; i <= n; i++) seen[b[i]]++
      m = split(ENVIRON["OS_AFTER"], a, "\n"); for (i = 1; i <= m; i++) seen[a[i]]--
      for (l in seen) if (seen[l] != 0) { k = l; sub(/=.*/, "", k); name[k] = 1 }
      for (k in name) print k
    }' </dev/null | sort | tr '\n' ' ' | sed 's/ $//'
}
