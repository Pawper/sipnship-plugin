#!/bin/sh
# A test never writes into a real checkout's queue state (.scratch/queue), and
# never writes the git settings of the repository the suite runs from: a
# sign-in header left there stops every fetch and push from every worktree.
# Sourced by tests/run.sh, which writes both down before the first block and
# compares after the last. One Node program reads them (tests/suite-guard.mjs).

# guard_take ROOT FILE: write down, in FILE, what the run must leave as it is.
guard_take() { node "$parts_lib_root/tests/suite-guard.mjs" take "$1" "$2"; }

# guard_check ROOT FILE [SENT]: three lines: the queue's picture as written
# down, the picture now, and the names of the settings that changed, never a
# value; with SENT a fourth, what that file says was sent to the service.
guard_check() { node "$parts_lib_root/tests/suite-guard.mjs" check "$1" "$2" ${3:+"$3"}; }
