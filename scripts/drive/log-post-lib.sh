#!/bin/sh
# One way a log line reaches a project's standing issue (the drive's, the
# audit's or the merge queue's) from this machine (#2308, spec 005, "The log
# issues' author"). Where the project is connected to the service, the line is
# posted through the service as the app, so the builder is not its author and
# GitHub does not email them for it. Where it is not, or the service does not
# take the line, it is posted as before, with the builder's own gh sign-in, and
# a failed call says so in one line: a log line is never lost. Sourced by
# handoff.sh and publish-round.sh. Needs curl and node for the service path;
# with either missing it posts as before, silently, as a project with only the
# free plugin always does.

# The sign-in helper is the repository's own, found from its root whatever folder the caller is in (#5234).
sv_auth_load() {
  sal_top=$(git rev-parse --show-toplevel 2>/dev/null | tr -d '\r')
  sal_file=${sal_top:+$sal_top/}scripts/ci/service-auth.sh
  [ -f "$sal_file" ] || sal_file=scripts/ci/service-auth.sh
  [ -f "$sal_file" ] || return 1
  [ -n "${QUEUE_SERVICE_AUTH_LOADED:-}" ] || { . "$sal_file"; QUEUE_SERVICE_AUTH_LOADED=1; }
}

# log_post KIND ISSUE FILE
# KIND is drive, audit or queue; ISSUE the number of that log's issue; FILE
# holds the line. Prints the link to the comment (the gh path) or the issue's
# own link (the service path), and returns 1 when neither path took the line.
log_post() {
  lp_kind=$1; lp_issue=$2; lp_file=$3
  # After a fallback the next note says so in one line (app-post-lib.sh, #3320); a caller that has not loaded it posts as it always did.
  lp_post=$lp_file; ! command -v app_note_file >/dev/null 2>&1 || lp_post=$(app_note_file "$lp_file")
  if lp_via_service "$lp_kind" "$lp_post"; then
    ! command -v app_note_done >/dev/null 2>&1 || app_note_done "$lp_post" yes
    echo "https://github.com/$(lp_repo)/issues/$lp_via_issue"
    # The service keeps a log on the issue now carrying it; a line that landed on another one than was named says so (#7190).
    [ "$lp_via_issue" = "$lp_issue" ] || echo "The $lp_kind log now lives on #$lp_via_issue, not #$lp_issue; the line was posted there." >&2
    return 0
  fi
  # A call that timed out may have been taken: look before posting it again (#4795).
  [ -n "$lp_found" ] || lp_found=$(lp_look "$lp_issue" "$lp_post") || lp_found=
  if [ -n "$lp_found" ]; then
    ! command -v app_note_done >/dev/null 2>&1 || app_note_done "$lp_post" yes
    echo "$lp_found"
    return 0
  fi
  [ -z "$lp_service_say" ] || echo "$lp_service_say" >&2
  lp_reason=; [ -z "$lp_service_say" ] || ! command -v service_reason >/dev/null 2>&1 || lp_reason=$(service_reason "$lp_rc" "$lp_code")
  [ -z "$lp_service_say" ] || ! command -v service_note_fallback >/dev/null 2>&1 || service_note_fallback log "$lp_reason"
  gh api -X POST "repos/{owner}/{repo}/issues/$lp_issue/comments" -F "body=@$lp_file" --jq .html_url; lp_rc=$?
  if command -v app_note_done >/dev/null 2>&1; then if [ -n "$lp_service_say" ]; then app_note_done "$lp_post" no "$lp_reason"; else app_note_done "$lp_post" none; fi; fi
  return $lp_rc
}

# lp_look ISSUE FILE: after a call that may have been taken (a timeout, curl dying after it sent, or a 502, 503, 504 or
# 524), reads the issue's recent comments, one REST read, and prints the link of one made in the last ten minutes that
# holds the same text (#4795). Returns 1 when none does or the read fails: the caller then posts as before. The service
# may still post it after this look; only a key it honours once would close that.
lp_look() {
  case "${lp_code:-}" in 201) return 1 ;; 502|503|504|524) ;; *) [ "${lp_rc:-0}" != 0 ] || return 1 ;; esac
  command -v node >/dev/null 2>&1 || return 1
  lp_since=$(node -e 'process.stdout.write(new Date(Date.now() - 600000).toISOString())' 2>/dev/null) || return 1
  gh api "repos/{owner}/{repo}/issues/$1/comments?per_page=100&since=$lp_since" 2>/dev/null | node -e '
    let raw = "";
    process.stdin.on("data", (d) => { raw += d; });
    process.stdin.on("end", () => {
      try {
        const want = require("fs").readFileSync(process.argv[1], "utf8").replace(/\r/g, "").trim();
        const cutoff = Date.now() - 600000;
        for (const c of JSON.parse(raw).reverse()) {
          if (!want || Date.parse(c.created_at) < cutoff) continue;
          if (String(c.body || "").replace(/\r/g, "").includes(want)) { process.stdout.write(c.html_url); return; }
        }
      } catch {}
    });
  ' "$2" 2>/dev/null | grep .
}

# lp_repo: this checkout's owner/name, from its origin remote.
lp_repo() {
  git remote get-url origin 2>/dev/null | tr -d '\r' | sed -n 's#.*github\.com[:/]\([^/]*\)/\([^/]*\)$#\1/\2#p' | sed 's/\.git$//'
}

# lp_via_service KIND FILE
# Posts through the service. Returns 0 and sets lp_via_issue when it took the
# line; returns 1 with lp_service_say empty when this project is not connected
# (nothing to say: the plugin-only path is the normal one), and with
# lp_service_say holding the one line to print when it is connected and the
# call failed.
lp_via_service() {
  lp_service_say=""; lp_found=; lp_via_issue=""; lp_rc=0; lp_code=
  command -v curl >/dev/null 2>&1 || return 1
  command -v node >/dev/null 2>&1 || return 1
  sv_auth_load || return 1
  service_sign_in || return 1
  lp_json=$(node -e 'process.stdout.write(JSON.stringify({ kind: process.argv[1], body: require("fs").readFileSync(process.argv[2], "utf8") }))' "$1" "$2" 2>/dev/null)
  [ -n "$lp_json" ] || { lp_code=unwritten; lp_service_say="The log line could not be written for the service, so it is posted with your own sign-in instead."; return 1; }
  # #5234: a refusal a second try can pass (a timeout, a rate limit, a service busy or briefly down, a sign-in gap) is
  # tried again, bounded at three calls, as a claim is. A call that may have been taken is looked for first (#4795).
  lp_tries=0; lp_max=30
  while :; do
    lp_rc=0
    lp_out=$(printf 'Authorization: Bearer %s\n' "$sv_token" | curl -s --max-time "$lp_max" -w '\n%{http_code}' -X POST -H @- -H 'content-type: application/json' --data "$lp_json" "${SIPNSHIP_URL:-https://sipnship.dev}/v1/repos/$sv_id/log-comment" 2>/dev/null) || lp_rc=$?
    lp_code=$(printf '%s' "$lp_out" | tail -n 1 | tr -d '\r')
    [ "$lp_code" != 201 ] || break
    lp_tries=$((lp_tries + 1))
    [ "$lp_tries" -lt 3 ] && command -v service_retryable >/dev/null 2>&1 && service_retryable "$lp_rc" "$lp_code" || break
    lp_found=$(lp_look "$lp_issue" "$2") && [ -n "$lp_found" ] && return 1
    lp_found=; lp_max=15
    sleep "${SIPNSHIP_SETTLE:-3}"
    case "$lp_code" in 401|403) service_sign_in || break ;; esac
  done
  if [ "$lp_code" = 201 ]; then
    [ -z "${SIPNSHIP_LOOK_CACHE:-}" ] || rm -rf "$SIPNSHIP_LOOK_CACHE"/b-* 2>/dev/null  # a look's kept answers predate the line (look-cache-lib.sh, #2863)
    lp_via_issue=$(printf '%s' "$lp_out" | sed '$d' | node -e 'let r="";process.stdin.on("data",d=>r+=d);process.stdin.on("end",()=>{try{const n=JSON.parse(r).issue;if(Number.isInteger(n))process.stdout.write(String(n))}catch{}})' 2>/dev/null)
    [ -n "$lp_via_issue" ] && return 0
  fi
  lp_why=; ! command -v service_why >/dev/null 2>&1 || lp_why=$(service_why "$lp_rc" "$lp_code" "$lp_out")
  lp_service_say="The service did not take the log line${lp_why:+ ($lp_why)}, so it is posted with your own sign-in instead."
  return 1
}
