#!/bin/sh
# What a project being brought up to date still owes to have rounds (#7070): the drive settings, the drive issue and
# the connection to SipNShip. A project set up before rounds existed has the checks and the queue and none of these,
# and the sync used to say nothing. Sourced by sync-templates.sh, whose apply, only, tpl and willwrite it reads.
# Needs gh signed in for the issue and the connection; without it those two are not judged. A project with no
# queue is told nothing: rounds start from the queue's own landings.

# find_rounds_owed: sets rounds_owed to the names still owed, space separated: settings, issue, connection.
rounds_owed=""
find_rounds_owed() {
  rounds_owed=""
  [ -z "$only" ] || return 0
  landing_has .github/workflows/queue-drain.yml || landing_has scripts/ci/merge-queue.sh || return 0
  landing_has .claude/project-drive.json || rounds_owed="$rounds_owed settings"
  command -v gh >/dev/null 2>&1 || return 0
  ro_issue=$(drive_issue_line)
  [ -n "$ro_issue" ] || rounds_owed="$rounds_owed issue"
  if [ -f "$tpl/scripts/ci/service-auth.sh" ]; then
    # The check the audit uses: SipNShip's own app has opened something here.
    ( . "$tpl/scripts/ci/service-auth.sh"; SIPNSHIP_CONNECTED_CHECK=1 service_project_connected ) || rounds_owed="$rounds_owed connection"
  fi
}

# report_rounds: the owed things in plain words; with --apply, files the drive issue (the settings file arrives
# with the rest of the sync, the connection is the builder's own sign-in and is never made here).
report_rounds() {
  [ -n "$rounds_owed" ] || return 0
  for ro_n in $rounds_owed; do
    case "$ro_n" in
      settings) echo "  rounds:   the project has no drive settings (.claude/project-drive.json), which say how many agents work at once. $([ "$apply" = yes ] && echo 'This sync adds the file.' || echo 'Run with --apply to add it.')" ;;
      issue)
        if [ "$apply" = yes ] && gh issue create --title Drive --label drive,state:parked --body "This is where rounds of work are kept for this project: each round proposes what to do next and waits for a reply here." >/dev/null 2>&1; then
          echo "  rounds:   the project had no drive issue, which holds each round's proposal and your replies. This sync filed one (titled Drive)."
        else
          echo "  rounds:   the project has no drive issue, which holds each round's proposal and your replies. Run with --apply to file it, or: gh issue create --title Drive --label drive,state:parked"
        fi ;;
      connection) echo "  rounds:   the project is not connected to SipNShip, and rounds are switched on from its dashboard, never from a timer on this computer. Connecting comes first: sign in at sipnship.dev and connect this repository." ;;
    esac
  done
  echo "  rounds:   until these are in place the project has no rounds, whatever else is current."
}
