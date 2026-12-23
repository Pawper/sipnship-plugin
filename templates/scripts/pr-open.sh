#!/bin/sh
# Open a pull request through REST, with the body read from a file, and
# print its address. Where the project is connected to the service, the
# service opens it as SipNShip, naming the agent, so the builder is not its
# author and is not mailed every later comment (#5238); where it is not, the
# builder's own sign-in opens it. gh pr create goes through GraphQL, whose secondary
# limit on concurrent calls trips first when many agents work at once;
# REST has its own budget. A body in a file also keeps the Bash call short
# enough for the task window.
#
# Usage: sh scripts/pr-open.sh "TITLE" BODY_FILE [BASE] [HEAD]
#   PR_LABELS=ci:full,queue:paused puts those labels on it as it opens.
#   BASE defaults to main; HEAD to the current branch.
#   PR_OPEN_OWN=1 opens it with the builder's own sign-in, never through the service.
set -e
here=$(cd "$(dirname "$0")" && pwd)
. "$here/pr-lib.sh"
title=$1; body_file=$2; base=${3:-main}; head=${4:-$(git rev-parse --abbrev-ref HEAD)}
[ -n "$title" ] && [ -n "$body_file" ] || { echo 'Usage: sh scripts/pr-open.sh "TITLE" BODY_FILE [BASE] [HEAD]' >&2; exit 2; }
[ -f "$body_file" ] || { echo "No such body file: $body_file (write it under .scratch/)" >&2; exit 2; }
[ "$head" != HEAD ] || { echo "Detached HEAD; name the head branch as the fourth argument." >&2; exit 2; }
stray=$(pr_stray_closers "$(cat "$body_file")")
if [ -n "$stray" ]; then
  echo "The body would close an issue by accident. GitHub closes #N after close, fix or resolve in any form, anywhere in the text:" >&2
  printf '  %s\n' "$stray" >&2
  echo 'Reword each as "files #N" or "see #N"; only a line starting "Closes #N" should close an issue. Nothing was opened.' >&2
  exit 2
fi
git ls-remote --exit-code --heads origin "$head" >/dev/null 2>&1 || { echo "The branch $head is not on origin yet; push it first." >&2; exit 2; }
# The open pull request from this branch, as NUMBER<tab>URL; nothing when there is none or the list cannot be read.
case "$head" in *:*) head_ref=$head ;; *) head_ref="{owner}:$head" ;; esac
pr_open_now() {
  pon=$(gh api "repos/{owner}/{repo}/pulls?head=$head_ref&state=open" --jq '.[] | "\(.number)\t\(.html_url)"' 2>/dev/null | tr -d '\r' | head -n 1) || pon=
  case "$pon" in [0-9]*) printf '%s' "$pon" ;; esac
}
say_already() { echo "A pull request for $head already exists:"; printf '#%s %s\n' "${1%%	*}" "${1#*	}"; }

# On a connected project the service opens it as the app (#5238, as issue-open.sh does for an issue); where it cannot,
# it is opened with the builder's own sign-in, which is said in one line and counted.
out=; app_reason=
if [ -f "$here/ci/service-auth.sh" ] && command -v curl >/dev/null 2>&1 && command -v node >/dev/null 2>&1 && [ -z "${PR_OPEN_OWN:-}" ]; then
  . "$here/ci/service-auth.sh"
  if service_sign_in; then
    # One already open is named now, so any found after a failed call below is one that call made.
    have=$(pr_open_now)
    if [ -n "$have" ]; then say_already "$have"; exit 0; fi
    # One key per pull request, sent again unchanged on a repeat, so the service opens it once.
    app_key=$(node -p 'require("crypto").randomUUID()' 2>/dev/null | tr -d '\r')
    app_send=${TMPDIR:-/tmp}/pr-open-send.$$.json
    node -e 'const [t, f, agent, key, base, head] = process.argv.slice(1); process.stdout.write(JSON.stringify({ kind: "pull", key: key || undefined, title: t, base, head, body: require("fs").readFileSync(f, "utf8"), agent }))' "$title" "$body_file" "${SIPNSHIP_AGENT:-an agent}" "$app_key" "$base" "$head" > "$app_send" 2>/dev/null || : > "$app_send"
    app_out=; app_code=; app_rc=0; app_tries=0
    # A slow or in-flight answer, a rate limit, a sign-in gap or a service briefly down is asked again with the same key.
    while [ -s "$app_send" ] && [ "$app_tries" -lt 3 ]; do
      app_rc=0
      app_out=$(printf 'Authorization: Bearer %s\n' "$sv_token" | curl -s --max-time 20 -w '\n%{http_code}' -X POST -H @- -H 'content-type: application/json' --data-binary @"$app_send" "${SIPNSHIP_URL:-https://sipnship.dev}/v1/repos/$sv_id/thing-open" 2>/dev/null) || app_rc=$?
      app_tries=$((app_tries + 1))
      app_code=$(printf '%s' "$app_out" | tail -n 1 | tr -d '\r')
      [ -n "$app_key" ] || break
      case "$app_code" in 200|201) break ;; esac
      service_retryable "$app_rc" "$app_code" || break
      [ "$app_tries" -lt 3 ] || break
      sleep "${SIPNSHIP_SETTLE:-5}"
      case "$app_code" in 401|403) service_sign_in || break ;; esac
    done
    rm -f "$app_send"
    case "$app_code" in
      200|201)
        app_num=$(printf '%s' "$app_out" | sed -n 's/.*"number":\([0-9][0-9]*\).*/\1/p' | head -n 1)
        app_url=$(printf '%s' "$app_out" | sed -n 's/.*"url":"\([^"]*\)".*/\1/p' | head -n 1)
        [ -z "$app_num" ] || out="$app_num	$app_url" ;;
    esac
    if [ -z "$out" ]; then
      # A call given up on may still have opened it: look, and after a timeout or an outage look once more, later.
      out=$(pr_open_now)
      if [ -z "$out" ]; then
        case "$app_rc:$app_code" in 28:*|52:*|56:*|*:502|*:503|*:504|*:524) sleep "${SIPNSHIP_SETTLE:-5}"; out=$(pr_open_now) ;; esac
      fi
    fi
    if [ -z "$out" ]; then
      app_why=
      ! command -v service_why >/dev/null 2>&1 || app_why=$(service_why "$app_rc" "$app_code" "$app_out")
      echo "The service could not open this pull request${app_why:+ ($app_why)}, so it is opened with your own sign-in instead." >&2
      app_reason=other
      ! command -v service_reason >/dev/null 2>&1 || app_reason=$(service_reason "$app_rc" "$app_code")
    fi
  fi
fi
if [ -z "$out" ]; then
  send_body=$body_file
  if [ -n "$app_reason" ]; then
    # The builder's name on it is not its author: the body says so at its foot.
    send_body=${TMPDIR:-/tmp}/pr-open-own.$$.md
    { cat "$body_file"; printf '\n\n%s\n' "An agent wrote this. It was posted with your sign-in because SipNShip could not post it."; } > "$send_body"
  fi
  if out=$(gh api -X POST "repos/{owner}/{repo}/pulls" -f base="$base" -f head="$head" -f title="$title" -F body=@"$send_body" --jq '"\(.number)\t\(.html_url)"' 2>&1); then
    [ -z "$app_reason" ] || ! command -v service_note_fallback >/dev/null 2>&1 || service_note_fallback pull "$app_reason"
  else
    case "$out" in
      *"A pull request already exists"*)
        have=$(pr_open_now)
        # After a failed service call it is that call's own, opened late: carry on, so its labels and hold go on.
        if [ -n "$app_reason" ] && [ -n "$have" ]; then out=$have
        else
          if [ -n "$have" ]; then say_already "$have"; else echo "A pull request for $head already exists."; fi
          exit 0
        fi ;;
      *"rate limit"*|*"secondary"*) echo "GitHub refused the call for its rate limit; wait 90 seconds and run it again, never at once." >&2; exit 1 ;;
      *) printf '%s\n' "$out" >&2; exit 1 ;;
    esac
  fi
  [ "$send_body" = "$body_file" ] || rm -f "$send_body"
fi
pr_num=${out%%	*}
# Labels given in PR_LABELS (comma separated, e.g. PR_LABELS=ci:full,queue:paused) go on in the first call after it
# opens. A run reads the live labels when it classifies (#4491), so one added late is seen too; this keeps it early.
if [ -n "${PR_LABELS:-}" ]; then
  set --; ifs=$IFS; IFS=,
  for l in $PR_LABELS; do set -- "$@" -f "labels[]=$l"; done
  IFS=$ifs
  gh api -X POST "repos/{owner}/{repo}/issues/$pr_num/labels" "$@" >/dev/null 2>&1 || echo "Labels $PR_LABELS could not be set; add them by hand (a run reads them live)." >&2
fi
# A body that says "Queue: hold" is held the moment it opens, label or no: the label is added here, so the line
# and the label never disagree and the queue cannot land it unread.
if [ "$(pr_body_held "$(cat "$body_file")")" = yes ]; then
  if gh api -X POST "repos/{owner}/{repo}/issues/$pr_num/labels" -f 'labels[]=queue:hold' >/dev/null 2>&1; then
    echo "Its body says Queue: hold, so queue:hold is on it and the queue will not land it unread."
    # The hold's record, so a read that later lets it go is kept and not held again as a new design (#3543).
    # Posted as SipNShip, naming the agent, where the project is connected; with the builder's own sign-in only where it
    # is not, or the service refuses (#4246). note_post says so itself on the next note when it fell back.
    hold_note='Held for you to read, as its text asks, so it waits for your read before it goes into your project.
<!-- sipnship-design-held -->'
    if [ -f "$here/ci/note-post-lib.sh" ]; then
      ( . "$here/ci/note-post-lib.sh"; note_post "the agent that opened it" "$pr_num" "$hold_note" ) >/dev/null 2>&1 || true
    else
      gh api -X POST "repos/{owner}/{repo}/issues/$pr_num/comments" -f body="$hold_note" >/dev/null 2>&1 || true
    fi
  else
    echo "Its body says Queue: hold but queue:hold could not be set; set it by hand." >&2
  fi
fi
echo "Opened pull request #$pr_num: ${out#*	}"
