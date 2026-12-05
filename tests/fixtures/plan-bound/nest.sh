#!/bin/sh
# A stand-in for a plan deep in nested reads (#3541). Each generation makes
# one nested read, which on Windows is a real process of its own sharing this
# script's command line, so the chain a bound has to end is as deep as a real
# plan's. The deepest generation keeps touching the marker file, so a test can
# see whether the bound reached the whole chain or only the shell at its top.
# The top generation also writes its parent's pid (the bound's own process) beside the marker, so a test can fire the bound
# once the chain is deep enough, by signalling that process, rather than guessing how many seconds the chain needs (#4072).
marker=$1; depth=${2:-0}
[ "$depth" -ne 0 ] || printf '%s' "$PPID" > "$marker.bound"
if [ "$depth" -lt 4 ]; then
  inner=$(sh "$0" "$marker" $((depth + 1)))
  printf '%s' "$inner"
  exit 0
fi
i=0
while [ "$i" -lt 60 ]; do
  date +%s > "$marker"
  sleep 1
  i=$((i + 1))
done
