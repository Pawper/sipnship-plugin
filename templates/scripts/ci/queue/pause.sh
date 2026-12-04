#!/bin/sh
# Pause and resume a change (spec 009, "Pause and resume").
# Sourced by scripts/ci/queue/requests.sh; functions only.
#
# A pause holds a change for orchestration: one label, "queue:paused", which
# held_reason reads (PAUSED_WHY), so the change joins no batch and lands on no
# request. It asks nobody anything: no comment, no mention, no issue moved to
# waiting on the owner. Resume takes the one label off, which is everything
# the pause set, so the change is landable again. Each answers with the state
# read back from the change, never a hopeful word.

# pause_outcome KIND LABELS: what a pause or a resume answers, read from the
# change's labels after the write (one a line). A pause whose label is not on
# yet answers nothing, so it is tried again at the next tick.
pause_outcome() {
  if printf '%s\n' "$2" | tr -d '\r' | grep -qix 'queue:paused'; then
    [ "$1" = pause ] && echo paused || echo still-paused
  else
    [ "$1" = pause ] || echo resumed
  fi
  return 0
}

# held_answer WHY: the answer a land request gets on a held change: "paused"
# for a pause, "held" for every other hold.
held_answer() {
  if [ "$1" = "${PAUSED_WHY:-}" ]; then echo paused; else echo held; fi
}

# requests_pause ID KIND PR: honour a pause or a resume on an open change.
# Writes nothing but the label; the answer is the labels read back.
requests_pause() {
  case "$2" in
    pause) gh_write api -X POST "repos/{owner}/{repo}/issues/$3/labels" -f "labels[]=queue:paused" >/dev/null 2>&1 || true ;;
    resume) gh_write api -X DELETE "repos/{owner}/{repo}/issues/$3/labels/queue:paused" >/dev/null 2>&1 || true ;;
    *) return 0 ;;
  esac
  rp_labels=$(gh api "repos/{owner}/{repo}/issues/$3/labels" --jq '[.[].name] | join(",")' 2>/dev/null) || return 0
  rp_out=$(pause_outcome "$2" "$(printf '%s' "$rp_labels" | tr -d '\r' | tr ',' '\n')")
  [ -z "$rp_out" ] || requests_answer "$1" "$2" "$3" "$rp_out"
  return 0
}
