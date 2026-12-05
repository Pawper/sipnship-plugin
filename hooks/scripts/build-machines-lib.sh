#!/bin/sh
# The build machines among a project's runners, for the session brief and the drive's plan: every runner but the
# sign-off place, which only signs off and idles nearly always. Counted, it would read as one online while every
# build machine is off, so the brief's "none is online" would never be said and the drive would plan on a machine
# that cannot build. Which runner is the place is decided by the queue's own helper (signoff-lib.sh, shipped under
# templates/scripts/ci), from the project's ci.yml. Functions only.

# build_machines RUNNERS LIB: the runners ("name<TAB>status<TAB>busy<TAB>labels" a line) that are build machines, as
# their first three fields. Every runner where LIB is missing or the workflow names no place. Ends 0.
build_machines() {
  if [ -f "$2" ]; then (. "$2"; signoff_build_runners "$1" "$(signoff_marks)"); else printf '%s\n' "$1" | tr -d '\r'; fi | cut -f1-3 | sed '/^$/d'
  return 0
}

# build_machines_online LIB: how many build machines GitHub lists online now; nothing when the list cannot be read.
build_machines_online() {
  bmo=$(gh api 'repos/{owner}/{repo}/actions/runners?per_page=100' --jq '.runners[] | [.name, .status, (.busy | tostring), ([.labels[].name] | join(","))] | @tsv' 2>/dev/null) || return 0
  build_machines "$bmo" "$1" | awk -F'\t' '$2 == "online" { n++ } END { print n + 0 }'
}
