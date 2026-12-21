#!/bin/sh
# The rolled-over standing issue itself, and the comments it carries across
# (#3324, following #3320's note-post-lib.sh for the drive's other notes):
# posted as the app when the project is connected, with the builder's own
# sign-in as the fallback. Sourced by app-post-lib.sh's
# app_post_rollover_open and app_post_rollover_comment. Needs curl and node
# for the service path; with either missing the new issue is opened and its
# comments carried with the builder's own sign-in instead, silently.

# The sign-in helper is the repository's own, found from its root whatever folder the caller is in (#5234).
sv_auth_load() {
  sal_top=$(git rev-parse --show-toplevel 2>/dev/null | tr -d '\r')
  sal_file=${sal_top:+$sal_top/}scripts/ci/service-auth.sh
  [ -f "$sal_file" ] || sal_file=scripts/ci/service-auth.sh
  [ -f "$sal_file" ] || return 1
  [ -n "${QUEUE_SERVICE_AUTH_LOADED:-}" ] || { . "$sal_file"; QUEUE_SERVICE_AUTH_LOADED=1; }
}

# rollover_open TITLE BODYFILE LABELS
# Opens the new issue with TITLE, BODYFILE's text and LABELS (comma
# separated, or empty), through the service. Prints its number and returns
# 0, or prints nothing and returns 1 (not connected, or the service
# refused it, said on stderr: the caller reads this through a command
# substitution, a subshell of its own, so a plain variable set in here
# would never reach it back).
rollover_open() {
  command -v curl >/dev/null 2>&1 || return 1
  command -v node >/dev/null 2>&1 || return 1
  sv_auth_load || return 1
  service_sign_in || return 1
  ro_json=$(node -e 'process.stdout.write(JSON.stringify({ title: process.argv[1], body: require("fs").readFileSync(process.argv[2], "utf8"), labels: process.argv[3] ? process.argv[3].split(",").filter(Boolean) : [] }))' "$1" "$2" "$3" 2>/dev/null)
  [ -n "$ro_json" ] || return 1
  ro_rc=0
  ro_out=$(printf 'Authorization: Bearer %s\n' "$sv_token" | curl -s --max-time 15 -w '\n%{http_code}' -X POST -H @- -H 'content-type: application/json' --data "$ro_json" "${SIPNSHIP_URL:-https://sipnship.dev}/v1/repos/$sv_id/rollover-issue" 2>/dev/null) || ro_rc=$?
  ro_code=$(printf '%s' "$ro_out" | tail -n 1 | tr -d '\r')
  if [ "$ro_code" = 201 ]; then
    ro_num=$(printf '%s' "$ro_out" | sed '$d' | node -e 'let r="";process.stdin.on("data",d=>r+=d);process.stdin.on("end",()=>{try{const n=JSON.parse(r).number;if(Number.isInteger(n))process.stdout.write(String(n))}catch{}})' 2>/dev/null)
    [ -z "${SIPNSHIP_LOOK_CACHE:-}" ] || rm -rf "$SIPNSHIP_LOOK_CACHE/b-lists" "$SIPNSHIP_LOOK_CACHE/b-issue-$ro_num" 2>/dev/null  # a look's kept lists predate the new issue (#4865)
    [ -n "$ro_num" ] && { echo "$ro_num"; return 0; }
  fi
  ro_why=
  if command -v service_why >/dev/null 2>&1; then
    ro_why=$(service_why "$ro_rc" "$ro_code" "$ro_out")
    if ro_made=$(service_made_issue "$1" "$ro_rc" "$ro_code"); then echo "${ro_made%%	*}"; return 0; fi
  fi
  ! command -v service_note_fallback >/dev/null 2>&1 || service_note_fallback rollover "$(service_reason "$ro_rc" "$ro_code")"
  echo "The service did not take the new issue${ro_why:+ ($ro_why)}, so it is opened with your own sign-in instead." >&2
  return 1
}

# rollover_carry ISSUE FILE: carries one comment across to ISSUE, verbatim,
# through the service. Returns 1 silently on failure (the caller falls back
# to its own sign-in for this one comment).
rollover_carry() {
  command -v curl >/dev/null 2>&1 || return 1
  command -v node >/dev/null 2>&1 || return 1
  sv_auth_load || return 1
  service_sign_in || return 1
  rc_json=$(node -e 'process.stdout.write(JSON.stringify({ issue: Number(process.argv[1]), body: require("fs").readFileSync(process.argv[2], "utf8") }))' "$1" "$2" 2>/dev/null)
  [ -n "$rc_json" ] || return 1
  rc_rc=0
  rc_code=$(printf 'Authorization: Bearer %s\n' "$sv_token" | curl -s --max-time 15 -o /dev/null -w '%{http_code}' -X POST -H @- -H 'content-type: application/json' --data "$rc_json" "${SIPNSHIP_URL:-https://sipnship.dev}/v1/repos/$sv_id/rollover-comment" 2>/dev/null) || rc_rc=$?
  [ "$rc_code" = 201 ] || ! command -v service_note_fallback >/dev/null 2>&1 || service_note_fallback rollover-comment "$(service_reason "$rc_rc" "$rc_code")"
  [ "$rc_code" != 201 ] || [ -z "${SIPNSHIP_LOOK_CACHE:-}" ] || rm -rf "$SIPNSHIP_LOOK_CACHE/b-issue-$1" "$SIPNSHIP_LOOK_CACHE/b-lists" 2>/dev/null  # (#4865)
  [ "$rc_code" = 201 ]
}
