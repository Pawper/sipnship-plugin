#!/bin/sh
# A call GitHub refused for its rate limit is said as that, with the time it lifts on the builder's own clock (#5484):
# never as a sign-in that failed, and a lookup that failed is never a drive issue that is missing. Sourced by
# approval.sh, plan.sh, publish-round.sh, wake-passed.sh and wake-report.sh; brings its own two readers.
gl_here=${here:-$(dirname "$0")}
type gh_refusal >/dev/null 2>&1 || . "$gl_here/../../hooks/scripts/lib.sh"
type budget_refusal_line >/dev/null 2>&1 || . "$gl_here/../../hooks/scripts/budget-rest-lib.sh"

# gh_limit_reset ANSWER NOW: the epoch second the limit lifts, read from the headers of a refused `gh api -i` answer:
# Retry-After, else X-Ratelimit-Reset when nothing is left. Nothing when the answer names no time.
gh_limit_reset() {
  printf '%s\n' "$1" | tr -d '\r' | awk -v now="$2" '
    { l = tolower($0); v = l; sub(/^[^:]*:[ \t]*/, "", v) }
    l ~ /^retry-after:[ \t]*[0-9]+/ { retry = now + v }
    l ~ /^x-ratelimit-remaining:[ \t]*0[ \t]*$/ { empty = 1 }
    l ~ /^x-ratelimit-reset:[ \t]*[0-9]+/ { reset = v + 0 }
    END { if (retry) print retry; else if (empty && reset > now) print reset }'
}

# gh_limit_why [ERRTEXT]: after a call that failed, one plain line when GitHub is refusing for its rate limit, or
# nothing. ERRTEXT is what the failed call said, where it was kept. One more call, which a refusal does not count,
# reads the time from the headers: the budget's own reading can show nearly all of it left during a refusal.
gh_limit_why() {
  gl_now=$(date +%s); gl_said=$(gh_refusal "${1:-}"); gl_until=""
  if ! gl_probe=$(gh api -i "repos/{owner}/{repo}" 2>&1); then
    [ "$(gh_refusal "$gl_probe")" != yes ] || gl_said=yes
    gl_until=$(gh_limit_reset "$gl_probe" "$gl_now")
    [ -z "$gl_until" ] || gl_said=yes
  fi
  [ "$gl_said" = yes ] || return 0
  if [ -n "$gl_until" ]; then
    budget_refusal_mark "$gl_until"  # every other caller on this machine waits for it too (#3572)
    budget_refusal_line "$gl_until" "$gl_now"
  else
    echo "GitHub refused the call for its rate limit and named no time; try again in a few minutes."
  fi
}

# drive_lookup_why: why the drive issue could not be looked up. It may well be open.
drive_lookup_why() {
  dl_why=$(gh_limit_why)
  if [ -n "$dl_why" ]; then printf 'the drive issue could not be looked up (it may well be open). %s\n' "$dl_why"
  else echo "the drive issue could not be looked up (it may well be open); try again"; fi
}

# gh_call_fault TEXT: what a failed call's own words say went wrong on the way to GitHub, or nothing (#5975).
gh_call_fault() {
  case $(printf '%s' "$1" | tr 'A-Z' 'a-z') in
    *timeout*|*"timed out"*|*"deadline exceeded"*) echo "GitHub did not answer in time (timed out)" ;;
    *"error connecting to"*|*"could not resolve host"*|*"no such host"*|*"dial tcp"*|*"connection refused"*|*"connection reset"*|*"unexpected eof"*) echo "GitHub could not be reached" ;;
  esac
}

# board_unread_cause ERRTEXT RC: why a board read that was not refused for the rate limit gave nothing (#5975). It
# says "not signed in" only when the sign-in check itself fails.
board_unread_cause() {
  case "${2:-}" in 124|137) echo "the board read ran out of time (timed out)"; return 0 ;; esac
  bu_why=$(gh_call_fault "${1:-}"); [ -z "$bu_why" ] || { echo "$bu_why"; return 0; }
  bu_why=$(gh_signed_out_why); [ -z "$bu_why" ] || { echo "$bu_why"; return 0; }
  bu_said=$(printf '%s\n' "${1:-}" | tr -d '\r' | grep -v "^this token" | sed '/^[[:space:]]*$/d' | head -n 1 | cut -c1-160)
  if [ -n "$bu_said" ]; then echo "the board read was refused or failed, saying: $bu_said"
  else echo "the board read came back empty, as a read cut short does, though gh is signed in"; fi
}

# gh_signed_out_why: why a script that needs gh cannot go on, or nothing when it is signed in. A refusal for the rate
# limit reads as a failed sign-in, so it is told apart here (#5484).
gh_signed_out_why() {
  command -v gh >/dev/null 2>&1 || { echo "gh is not available or not signed in"; return 0; }
  gs_said=$(gh auth status 2>&1) && return 0
  gs_why=$(gh_limit_why "$gs_said"); [ -n "$gs_why" ] || gs_why=$(gh_call_fault "$gs_said"); echo "${gs_why:-gh is not available or not signed in}"
}

# plan_board_unread ERRTEXT: what the plan prints when the board read gave nothing, by why. ERRTEXT is what the read
# said, RC the code it ended with; token_refusal is board-checks-lib.sh's, which the plan has sourced. The cause in a
# few words is left in pb_cause for the plan's "not published:" line, which the look's last line carries (#5975).
plan_board_unread() {
  pb_why=$(gh_limit_why "$1")  # with the time it lifts (#5484)
  pb_cause="GitHub refused it for its rate limit"
  if [ "$(gh_refusal "$1")" = yes ]; then
    [ -z "$pb_why" ] || echo "$pb_why"
    echo "GitHub refused the board read for its rate limit (GraphQL's secondary limit; REST may still be fine); try the round again in a few minutes, and keep one queue and one drive at a time."
    echo "stop: rate-limited"
  elif [ "$(token_refusal "$1")" = yes ]; then
    pb_cause="GitHub refused it for this token's permissions"
    echo "GitHub refused the board read for this token's permissions ($(printf '%s\n' "$1" | tr -d '\r' | head -n 1 | cut -c1-160)); gh is signed in, but the token cannot read what the round needs. Give it Actions, Administration (read, to list runners), Commit statuses, Contents, Issues, Pull requests and Workflows."
    echo "stop: token permissions"
  elif [ -n "$pb_why" ]; then
    echo "$pb_why"
    echo "stop: rate-limited"
  else
    pb_cause=$(board_unread_cause "$1" "${2:-}")
    echo "$pb_cause; the round cannot read the project."
    echo "stop: unavailable"
  fi
}
