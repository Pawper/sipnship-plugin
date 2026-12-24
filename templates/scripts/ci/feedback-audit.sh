#!/bin/sh
# For the nightly audit: each report from a user of the app (state:from-users) that has just passed 30 days with no
# answer, one line each (spec 035). Each is named once: only on the day it turns 30 days old, so a report is not
# repeated every night. A report closed or moved to another State is answered. REST only, one call. Prints nothing
# when all is well or GitHub cannot be asked. Needs GH_REPO. FEEDBACK_AUDIT_NOW (tests) is the time now, in seconds.
repo=${GH_REPO:-}
[ -n "$repo" ] || exit 0
now=${FEEDBACK_AUDIT_NOW:-$(date +%s)}
old=$((now - 30 * 86400))
older=$((now - 31 * 86400))
gh api "repos/$repo/issues?labels=state:from-users&state=open&per_page=100" --paginate \
  --jq '.[] | select(.pull_request == null) | [.number, (.created_at | fromdateiso8601)] | @tsv' 2>/dev/null \
  | tr -d '\r' | awk -F'\t' -v old="$old" -v older="$older" '$2 != "" && $2 <= old && $2 > older { print "A report from a user of your app, #" $1 ", has waited 30 days with no answer." }'
