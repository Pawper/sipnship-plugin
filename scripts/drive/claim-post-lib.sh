#!/bin/sh
# The claim comment itself, and its one edit-in-place (#3324, following
# #3320's note-post-lib.sh for the drive's other notes on an issue): posted
# as the app when the project is connected, with the builder's own sign-in
# as the fallback; a claim's lost race is edited back the same way it was
# made, since the app's own comment cannot be edited with the builder's
# sign-in, and a comment the builder's sign-in made needs no service call.
# Sourced by app-post-lib.sh's app_post_claim_text and app_patch_claim_text.
# Needs curl and node for the service path; with either missing the claim
# is posted and edited with the builder's own sign-in instead, silently.

# The sign-in helper is the repository's own, found from its root whatever folder the caller is in (#5234).
sv_auth_load() {
  sal_top=$(git rev-parse --show-toplevel 2>/dev/null | tr -d '\r')
  sal_file=${sal_top:+$sal_top/}scripts/ci/service-auth.sh
  [ -f "$sal_file" ] || sal_file=scripts/ci/service-auth.sh
  [ -f "$sal_file" ] || return 1
  [ -n "${QUEUE_SERVICE_AUTH_LOADED:-}" ] || { . "$sal_file"; QUEUE_SERVICE_AUTH_LOADED=1; }
}

# claim_post ISSUE FILE
# Prints "ID<TAB>VIA" (VIA "service" or "gh", so the caller edits it back
# the same way later) on one line; prints nothing and returns 1 when
# GitHub refused it outright. One line, not a side-channel variable: the
# caller reads this through a command substitution, a subshell of its own,
# so a plain variable set in here would never reach it back.
claim_post() {
  cp_issue=$1; cp_file=$2
  if cp_via_service "$cp_issue" "$cp_file"; then
    printf '%s\tservice\n' "$cp_id"
    return 0
  fi
  [ -z "$cp_service_say" ] || echo "$cp_service_say" >&2
  cp_gh_id=$(gh api -X POST "repos/{owner}/{repo}/issues/$cp_issue/comments" -F "body=@$cp_file" --jq .id 2>/dev/null)
  [ -n "$cp_gh_id" ] || return 1
  printf '%s\tgh\n' "$cp_gh_id"
}

# claim_patch ID FILE VIA
# Edits comment ID to FILE's text, the same way it was made (VIA "service"
# or "gh"). Returns 1 when the edit failed; the claim already stands either
# way, so losing this only means its own comment does not yet say so.
claim_patch() {
  cpt_id=$1; cpt_file=$2
  if [ "$3" = service ]; then
    cp_via_service_patch "$cpt_id" "$cpt_file"
  else
    gh api -X PATCH "repos/{owner}/{repo}/issues/comments/$cpt_id" -F "body=@$cpt_file" >/dev/null 2>&1
  fi
}

# cp_via_service ISSUE FILE
# Posts a new claim comment through the service. Returns 0 and sets cp_id
# when it took it; 1 with cp_service_say empty when this project is not
# connected (nothing to say: the plugin-only path is the normal one), and
# with cp_service_say holding the one line to print when it is connected and
# the call failed.
cp_via_service() {
  cp_service_say=""; cp_id=""
  command -v curl >/dev/null 2>&1 || return 1
  command -v node >/dev/null 2>&1 || return 1
  sv_auth_load || return 1
  service_sign_in || return 1
  cp_json=$(node -e 'process.stdout.write(JSON.stringify({ issue: Number(process.argv[1]), body: require("fs").readFileSync(process.argv[2], "utf8") }))' "$1" "$2" 2>/dev/null)
  [ -n "$cp_json" ] || { ! command -v service_note_fallback >/dev/null 2>&1 || service_note_fallback claim other; cp_service_say="The claim could not be written for the service, so it is posted with your own sign-in instead."; return 1; }
  # #4915: a refusal a second try can pass (a timeout, a rate limit, a service briefly down, a sign-in gap) is tried again, bounded at three calls, before any fallback.
  cp_tries=0
  while :; do
    cp_rc=0
    cp_out=$(printf 'Authorization: Bearer %s\n' "$sv_token" | curl -s --max-time 15 -w '\n%{http_code}' -X POST -H @- -H 'content-type: application/json' --data "$cp_json" "${SIPNSHIP_URL:-https://sipnship.dev}/v1/repos/$sv_id/claim-comment" 2>/dev/null) || cp_rc=$?
    cp_code=$(printf '%s' "$cp_out" | tail -n 1 | tr -d '\r')
    cp_tries=$((cp_tries + 1))
    [ "$cp_code" != 201 ] || break
    command -v service_retryable >/dev/null 2>&1 && service_retryable "$cp_rc" "$cp_code" || break
    [ "$cp_tries" -lt 3 ] || break
    sleep "${SIPNSHIP_SETTLE:-3}"
    case "$cp_code" in 401|403) service_sign_in || break ;; esac
  done
  if [ "$cp_code" = 201 ]; then
    cp_id=$(printf '%s' "$cp_out" | sed '$d' | node -e 'let r="";process.stdin.on("data",d=>r+=d);process.stdin.on("end",()=>{try{const n=JSON.parse(r).id;if(Number.isInteger(n))process.stdout.write(String(n))}catch{}})' 2>/dev/null)
    # A look's kept answers for this issue predate the claim: the read that decides who holds it must see it (#4865).
    [ -z "${SIPNSHIP_LOOK_CACHE:-}" ] || rm -rf "$SIPNSHIP_LOOK_CACHE/b-issue-$1" "$SIPNSHIP_LOOK_CACHE/b-lists" 2>/dev/null
    [ -n "$cp_id" ] && return 0
  fi
  cp_why=; ! command -v service_why >/dev/null 2>&1 || cp_why=$(service_why "$cp_rc" "$cp_code" "$cp_out")
  ! command -v service_note_fallback >/dev/null 2>&1 || service_note_fallback claim "$(service_reason "$cp_rc" "$cp_code")"
  cp_service_say="The service did not take the claim${cp_why:+ ($cp_why)}, so it is posted with your own sign-in instead."
  return 1
}

# cp_via_service_patch ID FILE: edits an existing claim comment through the
# service. Returns 1 silently on failure (the claim already stands; losing
# this edit only means its own comment does not yet say it stood down).
cp_via_service_patch() {
  command -v curl >/dev/null 2>&1 || return 1
  command -v node >/dev/null 2>&1 || return 1
  sv_auth_load || return 1
  service_sign_in || return 1
  cpp_json=$(node -e 'process.stdout.write(JSON.stringify({ body: require("fs").readFileSync(process.argv[1], "utf8") }))' "$2" 2>/dev/null)
  [ -n "$cpp_json" ] || return 1
  cpp_code=$(printf 'Authorization: Bearer %s\n' "$sv_token" | curl -s --max-time 15 -o /dev/null -w '%{http_code}' -X PATCH -H @- -H 'content-type: application/json' --data "$cpp_json" "${SIPNSHIP_URL:-https://sipnship.dev}/v1/repos/$sv_id/claim-comment/$1" 2>/dev/null)
  # An edit by comment id names no issue, so every kept answer goes, as for a write through the look's own gh (#4865).
  [ "$cpp_code" != 200 ] || [ -z "${SIPNSHIP_LOOK_CACHE:-}" ] || rm -rf "$SIPNSHIP_LOOK_CACHE"/b-* 2>/dev/null
  [ "$cpp_code" = 200 ]
}
