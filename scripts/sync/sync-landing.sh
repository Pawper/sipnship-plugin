#!/bin/sh
# Whether a project's queue can land a green change by itself, said once in
# plain words by the template sync (#6890). A queue that cannot leaves a green
# update waiting for a person's yes, and a session that runs the queue itself
# is refused by the desktop app's safety check. Sourced by sync-templates.sh,
# whose apply, only and willwrite it reads. Needs gh signed in; without it,
# or on a project with no queue, it says nothing.

# landing_has PATH: the project has the file, or this sync writes it.
landing_has() { [ -f "$1" ] || case "$willwrite" in *" $1 "*) return 0 ;; *) return 1 ;; esac; }

# report_landing: one line for each thing that stops a green change landing
# with no session command. With --apply it turns on landing with the
# workflow's own token when no value is set and no queue sign-in is kept, as
# finish.sh does at setup; a value the person set is kept.
report_landing() {
  [ -z "$only" ] || return 0
  landing_has .github/workflows/queue-drain.yml || return 0
  command -v gh >/dev/null 2>&1 || return 0
  rl_missing=""
  landing_has .github/workflows/queue-wake.yml || rl_missing="the wake workflow (.github/workflows/queue-wake.yml), which starts a drain the moment a change turns green; without it a green change waits for the next scheduled drain, and GitHub drops those"
  rl_var=QUEUE_LAND_WITH_WORKFLOW_TOKEN
  if rl_val=$(gh api "repos/{owner}/{repo}/actions/variables/$rl_var" --jq .value 2>&1); then rl_state=set
  else
    case "$rl_val" in *"HTTP 404"*) rl_state=none; rl_val="" ;; *) rl_state=unread ;; esac
  fi
  if [ "$rl_state" != unread ] && [ "$rl_val" != yes ]; then
    rl_names=$(gh api "repos/{owner}/{repo}/actions/secrets?per_page=100" --jq '.secrets[].name' 2>/dev/null) || rl_names="?"
    if [ "$rl_names" != "?" ] && ! printf '%s\n' "$rl_names" | grep -qxE 'QUEUE_TOKEN|QUEUE_APP_ID'; then
      if [ "$rl_state" = none ] && [ "$apply" = yes ] && gh variable set "$rl_var" --body yes >/dev/null 2>&1; then
        echo "  landing:  the queue had no sign-in of its own, so a green change would have waited for a person's yes. It now lands with the workflow's own token ($rl_var=yes), no session command needed."
      elif [ "$rl_state" = none ]; then
        echo "  landing:  the queue has no sign-in of its own (no queue App, no QUEUE_TOKEN, $rl_var not set), so unless the project is connected to SipNShip a green change waits for a person's yes. Run with --apply to turn on landing with the workflow's own token, or: gh variable set $rl_var --body yes"
      else
        echo "  landing:  $rl_var is set to \"$rl_val\" and the queue has no sign-in of its own, so a green change waits for a person's yes. It was left as set; to land with no one asked, set it to yes."
      fi
    fi
  fi
  [ -z "$rl_missing" ] || echo "  landing:  the project is missing $rl_missing. Run the sync with --apply to add it."
  return 0
}
