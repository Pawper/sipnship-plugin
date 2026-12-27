#!/bin/sh
# One way an agent's note on an ordinary issue reaches it from this machine
# (#2486, spec 022, "How an ask reaches the builder"). Where the project is
# connected to the service, the note is posted through the service as the app,
# marked with the agent that wrote it, and it never names the builder, so
# GitHub emails no one for it; the service follows up on an ask, once, by name.
# Where it is not connected, it is posted with the builder's own gh sign-in as
# before, silently; where it is connected and the service does not take the
# note, it is posted as before and says so in one line: a note is never lost.
# Sourced by comment.sh. Needs curl and node for the service path; with either
# missing it posts as before, silently, as a project with only the free plugin
# always does.

# The sign-in helper is the repository's own, found from its root whatever folder the caller is in (#5234).
sv_auth_load() {
  sal_top=$(git rev-parse --show-toplevel 2>/dev/null | tr -d '\r')
  sal_file=${sal_top:+$sal_top/}scripts/ci/service-auth.sh
  [ -f "$sal_file" ] || sal_file=scripts/ci/service-auth.sh
  [ -f "$sal_file" ] || return 1
  [ -n "${QUEUE_SERVICE_AUTH_LOADED:-}" ] || { . "$sal_file"; QUEUE_SERVICE_AUTH_LOADED=1; }
}

# note_post ISSUE FILE
# Prints the link to the comment (the gh path) or the issue's own link (the
# service path), and returns 1 when neither path took the note.
note_post() {
  np_issue=$1; np_file=$2
  # After a fallback the next note says so in one line (app-post-lib.sh, #3320); a caller that has not loaded it posts as it always did.
  np_post=$np_file; ! command -v app_note_file >/dev/null 2>&1 || np_post=$(app_note_file "$np_file")
  if np_via_service "$np_issue" "$np_post"; then
    ! command -v app_note_done >/dev/null 2>&1 || app_note_done "$np_post" yes
    echo "https://github.com/$(np_repo)/issues/$np_issue"
    return 0
  fi
  # A call that timed out may have been taken: look before posting it again (#4795).
  [ -n "$np_found" ] || np_found=$(np_look "$np_issue" "$np_post") || np_found=
  if [ -n "$np_found" ]; then
    ! command -v app_note_done >/dev/null 2>&1 || app_note_done "$np_post" yes
    echo "$np_found"
    return 0
  fi
  [ -z "$np_service_say" ] || echo "$np_service_say" >&2
  np_reason=; [ -z "$np_service_say" ] || ! command -v service_reason >/dev/null 2>&1 || np_reason=$(service_reason "$np_rc" "$np_code")
  [ -z "$np_service_say" ] || ! command -v service_note_fallback >/dev/null 2>&1 || service_note_fallback note "$np_reason"
  gh api -X POST "repos/{owner}/{repo}/issues/$np_issue/comments" -F "body=@$np_file" --jq .html_url; np_rc=$?
  if command -v app_note_done >/dev/null 2>&1; then if [ -n "$np_service_say" ]; then app_note_done "$np_post" no "$np_reason"; else app_note_done "$np_post" none; fi; fi
  return $np_rc
}

# np_look ISSUE FILE: after a call that may have been taken (a timeout, curl dying after it sent, or a 502, 503, 504 or
# 524), reads the issue's recent comments, one REST read, and prints the link of one made in the last ten minutes that
# holds the same text (#4795). Returns 1 when none does or the read fails: the caller then posts as before. The service
# may still post the note after this look; only a key it honours once would close that.
np_look() {
  case "${np_code:-}" in 201) return 1 ;; 502|503|504|524) ;; *) [ "${np_rc:-0}" != 0 ] || return 1 ;; esac
  command -v node >/dev/null 2>&1 || return 1
  np_since=$(node -e 'process.stdout.write(new Date(Date.now() - 600000).toISOString())' 2>/dev/null) || return 1
  gh api "repos/{owner}/{repo}/issues/$1/comments?per_page=100&since=$np_since" 2>/dev/null | node -e '
    let raw = "";
    process.stdin.on("data", (d) => { raw += d; });
    process.stdin.on("end", () => {
      try {
        const want = require("fs").readFileSync(process.argv[1], "utf8").replace(/\r/g, "").trim();
        const cutoff = Date.now() - 600000;
        for (const c of JSON.parse(raw).reverse()) {
          if (!want || Date.parse(c.updated_at || c.created_at) < cutoff) continue;
          if (String(c.body || "").replace(/\r/g, "").includes(want)) { process.stdout.write(c.html_url); return; }
        }
      } catch {}
    });
  ' "$2" 2>/dev/null | grep .
}

# np_repo: this checkout's owner/name, from its origin remote.
np_repo() {
  git remote get-url origin 2>/dev/null | tr -d '\r' | sed -n 's#.*github\.com[:/]\([^/]*\)/\([^/]*\)$#\1/\2#p' | sed 's/\.git$//'
}

# np_is_ask FILE: succeeds when the note is a question waiting on the builder,
# a choice marked "Recommended." or marked instructions, as the service reads one.
np_is_ask() {
  grep -Eq '(^|[^A-Za-z])Recommended\.|^Instructions:' "$1" 2>/dev/null
}

# np_via_service ISSUE FILE
# Returns 0 when the service took the note; returns 1 with np_service_say empty
# when this project is not connected, and with np_service_say holding the one
# line to print when it is connected and the call failed. The agent's name is
# SIPNSHIP_AGENT when the session sets it, else "an agent".
np_via_service() {
  np_service_say=""; np_found=; np_rc=0; np_code=
  command -v curl >/dev/null 2>&1 || return 1
  command -v node >/dev/null 2>&1 || return 1
  sv_auth_load || return 1
  service_sign_in || return 1
  np_ask=false; np_is_ask "$2" && np_ask=true
  np_json=$(node -e 'process.stdout.write(JSON.stringify({ issue: Number(process.argv[1]), body: require("fs").readFileSync(process.argv[2], "utf8"), agent: process.argv[3], ask: process.argv[4] === "true" }))' "$1" "$2" "${SIPNSHIP_AGENT:-an agent}" "$np_ask" 2>/dev/null)
  [ -n "$np_json" ] || { np_code=unwritten; np_service_say="The note could not be written for the service, so it is posted with your own sign-in instead."; return 1; }
  # #5234: a refusal a second try can pass (a timeout, a rate limit, a service busy or briefly down, a sign-in gap) is
  # tried again, bounded at three calls, as a claim is. A call that may have been taken is looked for first (#4795).
  np_tries=0; np_max=30
  while :; do
    np_rc=0
    np_out=$(printf 'Authorization: Bearer %s\n' "$sv_token" | curl -s --max-time "$np_max" -w '\n%{http_code}' -X POST -H @- -H 'content-type: application/json' --data "$np_json" "${SIPNSHIP_URL:-https://sipnship.dev}/v1/repos/$sv_id/issue-note" 2>/dev/null) || np_rc=$?
    np_code=$(printf '%s' "$np_out" | tail -n 1 | tr -d '\r')
    [ "$np_code" != 201 ] || break
    np_tries=$((np_tries + 1))
    [ "$np_tries" -lt 3 ] && command -v service_retryable >/dev/null 2>&1 && service_retryable "$np_rc" "$np_code" || break
    np_found=$(np_look "$1" "$2") && [ -n "$np_found" ] && return 1
    np_found=; np_max=15
    sleep "${SIPNSHIP_SETTLE:-3}"
    case "$np_code" in 401|403) service_sign_in || break ;; esac
  done
  [ "$np_code" = 201 ] && { [ -z "${SIPNSHIP_LOOK_CACHE:-}" ] || rm -rf "$SIPNSHIP_LOOK_CACHE"/b-* 2>/dev/null; return 0; }  # a look's kept answers predate the note (look-cache-lib.sh, #2863)
  np_why=; ! command -v service_why >/dev/null 2>&1 || np_why=$(service_why "$np_rc" "$np_code" "$np_out")
  np_service_say="The service did not take the note${np_why:+ ($np_why)}, so it is posted with your own sign-in instead."
  return 1
}
