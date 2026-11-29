#!/bin/sh
# File an issue through REST, with the body read from a file and its State
# label in the same call, and print its address. gh issue create goes
# through GraphQL, whose hourly budget seven agents can spend in an
# afternoon; REST has its own. A body in a file also keeps the Bash call
# short enough for the task window.
#
# Usage: sh scripts/issue-open.sh "TITLE" BODY_FILE state:ready [LABEL...]
set -e
title=$1; body_file=$2; shift 2 2>/dev/null || true
[ -n "$title" ] && [ -n "$body_file" ] && [ $# -gt 0 ] || { echo 'Usage: sh scripts/issue-open.sh "TITLE" BODY_FILE state:ready [LABEL...]' >&2; exit 2; }
[ -f "$body_file" ] || { echo "No such body file: $body_file (write it under .scratch/)" >&2; exit 2; }
case " $* " in *" state:"*) ;; *) echo "Every issue carries its State at filing: add state:ready (or state:in-progress, state:waiting-on-owner, state:waiting-on-service, state:parked, state:dated, state:after-launch)." >&2; exit 2 ;; esac
# A ready issue with no files or area named sat for hours, four times in five days, because nothing said why
# the plan held it until a person pressed Start now by hand and the reason came out (#3196). The body's first
# line is read the way the plan itself reads it (plugin/scripts/drive/guess-lib.sh's listed_files): a body
# that does not open with a Touches line is refused, naming the line to add. An agent filing a leftover names
# the files it just worked in. A caller with no files to name yet (a person's feedback filed from the
# dashboard, or the drive's own settling of a round whose leftover note named no files) may set
# ISSUE_OPEN_TOUCHES_LATER=1: the issue files without the line, and whoever can work the files out (the
# coordinator, right after filing; otherwise the plan, which holds the issue and says why until someone does)
# does it from there.
io_tab=$(printf '\t')
first_line=$(sed -n '1p' "$body_file" | tr -d '\r')
trimmed=$(printf '%s' "$first_line" | sed "s/^[ ${io_tab}]*//")
case "$trimmed" in
  Touches:*) ;;
  *)
    [ -n "${ISSUE_OPEN_TOUCHES_LATER:-}" ] || { echo "An issue is filed with its first line naming what it touches: add \"Touches: PATH PATH\" (files, or an area's name) to the body before filing. An agent filing a leftover names the files it just worked in." >&2; exit 2; }
    ;;
esac
# Each label becomes its own quoted argument, so a label with a space in it
# ("state: ready", as one project names them) stays one label; built into
# a string, it was split in two and gh refused the call. A state label is
# filed in the project's own form, whichever way it was typed.
. "$(dirname "$0")/ci/lib.sh"
LABEL_FORM=$(project_label_form)
# A new issue is filed Ready. In progress says an agent is on it, and a leftover filed that way with nobody on it
# sat unseen for 47 minutes while the drive said it had no ready work (#2365): it is refused unless the caller names
# the claim it holds on the issue (ISSUE_OPEN_CLAIM=TOKEN), so someone really is on it.
for l in "$@"; do
  [ "$(state_slug "$l")" = in-progress ] || continue
  [ -n "${ISSUE_OPEN_CLAIM:-}" ] || { echo "A new issue is filed Ready (state:ready), a leftover too: In progress says an agent is on it, and nobody is on a new issue. File it Ready, or pass the claim you hold with ISSUE_OPEN_CLAIM=TOKEN." >&2; exit 2; }
done
n=$#
for l in "$@"; do
  slug=$(state_slug "$l"); [ -z "$slug" ] || l=$(state_label "$slug" "$LABEL_FORM")
  set -- "$@" -f "labels[]=$l"
done
shift "$n"
out=$(gh api -X POST "repos/{owner}/{repo}/issues" -f title="$title" -F body=@"$body_file" "$@" --jq '"\(.number)\t\(.html_url)"' 2>&1) || {
  case "$out" in
    *"rate limit"*|*"secondary"*) echo "GitHub refused the call for its rate limit; wait 90 seconds and run it again, never at once." >&2; exit 1 ;;
    *) printf '%s\n' "$out" >&2; exit 1 ;;
  esac
}
echo "Filed issue #${out%%	*}: ${out#*	}"
