#!/bin/sh
# For the nightly audit: names yesterday when more than a few minutes went on work nobody needed (closed
# batches, closed changes, replaced versions, empty deploys), with what they were. The service keeps the
# count, holds the limit and writes the line; this only asks. Prints nothing when the day is within the
# limit, and when the project is not connected to the service, the service does not answer, or it does not
# know the question yet. Needs curl; signs in as the queue does (scripts/ci/service-auth.sh).
here=$(dirname "$0")
[ -f "$here/service-auth.sh" ] || exit 0
command -v curl >/dev/null 2>&1 || exit 0
. "$here/service-auth.sh"
service_sign_in || exit 0
out=$(printf 'Authorization: Bearer %s\n' "$sv_token" | curl -s --max-time 30 -w '\n%{http_code}' -H @- "${SIPNSHIP_URL:-https://sipnship.dev}/v1/repos/$sv_id/unneeded" 2>/dev/null) || exit 0
[ "$(printf '%s' "$out" | tail -n 1 | tr -d '\r')" = 200 ] || exit 0
printf '%s\n' "$out" | sed '$d' | tr -d '\r' | sed '/^$/d'
exit 0
