#!/bin/sh
# What paid jobs cost on this computer, told to the SipNShip service (POST /v1/repos/{id}/spend/paid), which answers the
# month's total from every computer, so a monthly limit holds across them and Cost shows each job (#6292). The report comes
# on standard input, as console/paid-month.js writes it; the answer goes to standard output. Numbers only: no prompt, code
# or key. Exits 1 when there is no way to sign in or the service does not take it; the caller keeps its own count and sends
# the same jobs next time.
#
# Usage, from the project root: sh "$CLAUDE_PLUGIN_ROOT/scripts/drive/paid-spend.sh" < report.json
here=$(dirname "$0")
[ -f "$here/../../templates/scripts/ci/service-auth.sh" ] && . "$here/../../templates/scripts/ci/service-auth.sh"
type service_sign_in >/dev/null 2>&1 || exit 1
report=$(cat)
[ -n "$report" ] || exit 1
service_sign_in || exit 1
printf 'Authorization: Bearer %s\n' "$sv_token" \
  | curl -sf --max-time 5 -X POST -H @- -H 'content-type: application/json' --data-binary "$report" \
    "${SIPNSHIP_URL:-https://sipnship.dev}/v1/repos/$sv_id/spend/paid" || exit 1
