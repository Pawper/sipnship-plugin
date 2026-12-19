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
# #3439: GitHub subscribes the author of a thread to it, so an issue opened with the builder's own sign-in mailed
# them every note the app posted on it. Where the project is connected to the service it opens the issue as the
# app, with a line saying which agent wrote it; where it is not, or the service does not take it, it is filed
# with the builder's own sign-in as before, and says so in one line when the project is connected.
app_here=$(cd "$(dirname "$0")" && pwd)
if [ -f "$app_here/ci/service-auth.sh" ] && command -v curl >/dev/null 2>&1 && command -v node >/dev/null 2>&1 && [ -z "${ISSUE_OPEN_OWN:-}" ]; then
  . "$app_here/ci/service-auth.sh"
  if service_sign_in; then
    # #4794: one key per filing, sent again unchanged on a repeat, so the service opens the issue once and answers a repeat with the number it made.
    app_key=$(node -p 'require("crypto").randomUUID()' 2>/dev/null | tr -d '\r')
    app_json=$(node -e 'const a = process.argv.slice(5); process.stdout.write(JSON.stringify({ kind: "issue", key: process.argv[4] || undefined, title: process.argv[1], body: require("fs").readFileSync(process.argv[2], "utf8"), agent: process.argv[3], labels: a.filter((x) => x.startsWith("labels[]=")).map((x) => x.slice(9)) }))' "$title" "$body_file" "${SIPNSHIP_AGENT:-an agent}" "$app_key" x "$@" 2>/dev/null)
    app_out=; app_rc=0; app_tries=0
    # A slow or in-flight answer is asked again with the same key, which cannot open a second issue; only a service that cannot be reached falls back.
    while [ -n "$app_json" ] && [ "$app_tries" -lt 3 ]; do
      app_rc=0
      app_out=$(printf 'Authorization: Bearer %s\n' "$sv_token" | curl -s --max-time 20 -w '\n%{http_code}' -X POST -H @- -H 'content-type: application/json' --data "$app_json" "${SIPNSHIP_URL:-https://sipnship.dev}/v1/repos/$sv_id/thing-open" 2>/dev/null) || app_rc=$?
      app_tries=$((app_tries + 1))
      [ -n "$app_key" ] || break
      case "$app_rc:$(printf '%s' "$app_out" | tail -n 1 | tr -d '\r')" in 28:*|*:409|*:502|*:503|*:504|*:524) [ "$app_tries" -ge 3 ] || sleep "${SIPNSHIP_SETTLE:-5}" ;; *) break ;; esac
    done
    case "$(printf '%s' "$app_out" | tail -n 1 | tr -d '\r')" in 200|201) app_ok=1 ;; *) app_ok= ;; esac
    if [ -n "$app_ok" ]; then
      app_num=$(printf '%s' "$app_out" | sed -n 's/.*"number":\([0-9][0-9]*\).*/\1/p' | head -n 1)
      app_url=$(printf '%s' "$app_out" | sed -n 's/.*"url":"\([^"]*\)".*/\1/p' | head -n 1)
      echo "Filed issue #$app_num: $app_url"
      exit 0
    fi
    app_code=$(printf '%s' "$app_out" | tail -n 1 | tr -d '\r'); app_why=
    if command -v service_why >/dev/null 2>&1; then
      app_why=$(service_why "$app_rc" "$app_code" "$app_out")
      if app_made=$(service_made_issue "$title" "$app_rc" "$app_code"); then
        echo "Filed issue #${app_made%%	*}: ${app_made#*	}"
        exit 0
      fi
    fi
    echo "The service could not open this issue${app_why:+ ($app_why)}, so it is filed with your own sign-in instead." >&2
  fi
fi
out=$(gh api -X POST "repos/{owner}/{repo}/issues" -f title="$title" -F body=@"$body_file" "$@" --jq '"\(.number)\t\(.html_url)"' 2>&1) || {
  case "$out" in
    *"rate limit"*|*"secondary"*) echo "GitHub refused the call for its rate limit; wait 90 seconds and run it again, never at once." >&2; exit 1 ;;
    *) printf '%s\n' "$out" >&2; exit 1 ;;
  esac
}
echo "Filed issue #${out%%	*}: ${out#*	}"
