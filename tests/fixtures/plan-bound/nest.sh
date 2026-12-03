#!/bin/sh
# A stand-in for a plan deep in nested reads (#3541). Each generation makes
# one nested read, which on Windows is a real process of its own sharing this
# script's command line, so the chain a bound has to end is as deep as a real
# plan's. The deepest generation keeps touching the marker file, so a test can
# see whether the bound reached the whole chain or only the shell at its top.
marker=$1; depth=${2:-0}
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
