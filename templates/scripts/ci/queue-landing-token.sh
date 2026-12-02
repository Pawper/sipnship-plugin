#!/bin/sh
# Mints a landing's token from SipNShip's own app (spec 009, "The queue
# lands as the main SipNShip app, for every project"): the drain proves
# which run it is with GitHub Actions' own identity token
# (scripts/ci/service-auth.sh), and the service hands back an installation
# token scoped to this one repository and to what a landing needs
# (contents, pull requests and workflows), never the app's whole standing
# grant. Nothing is written anywhere while this runs; the token goes into
# the caller's own variable the same way `queue-app-token.sh` already does.
#
# Prints the token alone on standard output when one came back; says why
# on standard error and prints nothing otherwise, so a caller falls back
# to its own queue App or QUEUE_TOKEN. Always exits 0: this is one of
# several ways to sign in, never the only one, and a refusal here is never
# fatal (the project not yet connected, its installation not yet accepting
# the permissions a landing needs, or GitHub unreachable).
here=$(dirname "$0")
. "$here/service-auth.sh"
service_sign_in || { echo "Could not sign in to SipNShip to ask for a landing token." >&2; exit 0; }
body=$(printf 'Authorization: Bearer %s\n' "$sv_token" | curl -s --max-time 10 -X POST -H @- "${SIPNSHIP_URL:-https://sipnship.dev}/v1/repos/$sv_id/queue/landing-token" 2>/dev/null)
token=$(printf '%s' "$body" | sed -n 's/.*"token":[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)
if [ -n "$token" ]; then
  printf '%s\n' "$token"
else
  say=$(printf '%s' "$body" | sed -n 's/.*"say":[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)
  echo "${say:-SipNShip did not hand back a landing token.}" >&2
fi
exit 0
