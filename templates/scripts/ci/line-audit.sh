#!/bin/sh
# The runner line in the nightly audit (spec 009, "The line for runners"): says, in plain words, when the switch
# (CI_LINE) is on and the order of the checks could not be given back to GitHub if SipNShip stopped: SipNShip's hold
# (CI_LINE_UNTIL) ran out twenty minutes ago or more and the switch is still on; the switch was turned on by hand with
# no hold, so nothing turns it off by itself; the queue has no sign-in that may change the switch; or the small run that
# looks at the hold (.github/workflows/line-lease.yml) is missing or has not finished a look in half an hour. Says
# nothing while the switch is off, except when SipNShip says it has been off longer than its rest.
# Usage: sh scripts/ci/line-audit.sh
#   CI_LINE and CI_LINE_UNTIL: the variables as the audit's run read them. LINE_SIGNIN: "no" when the queue has no
#   sign-in that may write them (neither QUEUE_TOKEN nor the queue's own App); anything else is taken as yes.
#   GH_REPO and GH_TOKEN: to read the looks' runs. LINE_AUDIT_NOW: now in seconds (tests). Never fails; exits 0.
here=$(cd "$(dirname "$0")" && pwd)
sw=$(printf '%s' "${CI_LINE:-}" | tr -d '\r' | tr '[:upper:]' '[:lower:]')
# Off, after the line wrote it: the service says when it has been off longer than its rest. No call for a project
# that never had the line (the variable unset).
if [ "$sw" = off ] && [ -f "$here/queue/line-off.sh" ]; then
  . "$here/queue/line-off.sh"
  off=$(line_off_word overdue "$(line_off_read "$here")")
  [ -z "$off" ] || printf '%s\n' "$off"
fi
[ "$sw" = on ] || exit 0
# The queue's own rule for when a hold has run out; a project without the queue has no line to speak of.
[ -f "$here/queue/rules-line.sh" ] || exit 0
. "$here/queue/rules-line.sh"
now=${LINE_AUDIT_NOW:-$(date -u +%s)}
until=$(printf '%s' "${CI_LINE_UNTIL:-}" | tr -d '\r')
said=""
add() { said="$said- $1
"; }
gone="new pushes would then wait for checks nobody starts"
case "$(line_lease_lapsed "$until" "$now")" in
  leave) add "It was turned on by hand, with no hold of SipNShip's on it, so nothing turns it off by itself if SipNShip stops choosing; $gone." ;;
  yes)
    if ! at=$(date -u -d "$until" +%s 2>/dev/null); then
      add "Its hold on the order cannot be read, so it counts as run out, and the order was not given back; new pushes may be waiting for checks nobody starts."
    elif [ $((now - at)) -ge 1200 ]; then
      add "Its hold on the order ran out $(( (now - at) / 60 )) minutes ago and the order was not given back, so new pushes may be waiting for checks nobody starts."
    fi ;;
esac
[ "${LINE_SIGNIN:-}" != no ] || add "The queue has no sign-in that may change the project's settings on GitHub, so it cannot give the order back if SipNShip stops; $gone."
# The small run that looks at the hold every five minutes: missing, or no look finished in half an hour. Its last hour
# of runs, newest first: a run skipped in the last half hour means the switch was off then, so the looks have not had
# half an hour to finish one, and nothing is said of them yet.
if [ -n "${GH_REPO:-}" ]; then
  if runs=$(gh api "repos/$GH_REPO/actions/workflows/line-lease.yml/runs?per_page=12" --jq '.workflow_runs[] | "\(.conclusion // "") \(.updated_at)"' 2>&1); then
    runs=$(printf '%s\n' "$runs" | tr -d '\r')
    last=$(printf '%s\n' "$runs" | awk '$1 == "success" { print $2; exit }')
    fresh=no
    for skipped in $(printf '%s\n' "$runs" | awk '$1 == "skipped" { print $2 }'); do
      t=$(date -u -d "$skipped" +%s 2>/dev/null) || continue
      [ $((now - t)) -ge 1800 ] || fresh=yes
    done
    at=""; [ -z "$last" ] || at=$(date -u -d "$last" +%s 2>/dev/null) || at=""
    if [ "$fresh" = yes ]; then :
    elif [ -z "$at" ]; then
      add "The small run that looks at its hold every five minutes has not finished a look in the last half hour, so the order cannot be given back if SipNShip stops; $gone."
    elif [ $((now - at)) -ge 1800 ]; then
      add "The small run that looks at its hold every five minutes last finished a look $(( (now - at) / 60 )) minutes ago, so the order cannot be given back if SipNShip stops; $gone."
    fi
  else
    case "$runs" in *"HTTP 404"*|*"Not Found"*)
      add "The small run that looks at its hold every five minutes is not set up here, so the order cannot be given back if SipNShip stops; $gone." ;;
    esac
  fi
fi
[ -n "$said" ] || exit 0
printf 'SipNShip keeps the order in which your build machines take checks, and:\n%s' "$said"
exit 0
