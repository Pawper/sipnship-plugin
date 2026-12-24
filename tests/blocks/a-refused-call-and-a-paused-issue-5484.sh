section 'a refused call is said as refused, and a paused issue is started by nobody (drive, #5484, #3663, #3794)'
# Maya's rooftop-garden app: GitHub refused the hour's calls and the drive said its own issue was missing; and a held
# watering schedule, which no agent had started, was claimed and built anyway.
rf_dir=$(mktemp -d); mkdir -p "$rf_dir/bin"
rf_reset=$(( $(date +%s) + 120 ))
cat > "$rf_dir/bin/gh" <<GHEOF
#!/bin/sh
case "\$*" in
  "api -i "*) printf 'HTTP/2.0 403 Forbidden\nX-Ratelimit-Remaining: 0\nX-Ratelimit-Reset: $rf_reset\n\n{"message":"API rate limit exceeded"}\n'; exit 1 ;;
  *) echo "HTTP 403: API rate limit exceeded" >&2; exit 1 ;;
esac
GHEOF
chmod +x "$rf_dir/bin/gh"
rf_run() { (cd "$rf_dir" && SIPNSHIP_BUDGET_LOG="$rf_dir/budget.txt" PATH="$rf_dir/bin:$PATH" sh "$root/scripts/drive/$@" 2>&1); }
rf_out=$(rf_run approval.sh)
eq "the approval step says the hour's calls are refused, not that nobody is signed in" "1" "$(printf '%s\n' "$rf_out" | grep -c "^nothing: GitHub has refused this hour's calls; your drive is waiting until ")"
eq "and the reset it read is kept for every other caller" "$rf_reset" "$(cat "$rf_dir/gh-refused-until.txt" 2>/dev/null)"
printf '1. dispatch 214\tWatering schedule\tareas: watering\n' > "$rf_dir/round.txt"
printf 'watering src/water/\n' > "$rf_dir/areas.txt"
rf_out=$(rf_run publish-round.sh --areas "$rf_dir/areas.txt" "$rf_dir/round.txt")
eq "the publish step never calls a failed lookup a missing drive issue" "0 1" "$(printf '%s\n' "$rf_out" | grep -c 'no open issue is labeled drive') $(printf '%s\n' "$rf_out" | grep -c 'could not be looked up (it may well be open)')"
here_was=${here:-}; here="$root/scripts/drive"; . "$root/scripts/drive/gh-limit-lib.sh"; here=$here_was
eq "a Retry-After names the time when there is one" "1060" "$(gh_limit_reset "$(printf 'HTTP/2.0 403\nRetry-After: 60\n')" 1000)"
eq "an answer with calls left names no time" "" "$(gh_limit_reset "$(printf 'X-Ratelimit-Remaining: 4000\nX-Ratelimit-Reset: 2000\n')" 1000)"
eq "a plain failure is not called a refusal" "" "$(gl_dir=$rf_dir; printf '#!/bin/sh\necho "HTTP 404" >&2; exit 1\n' > "$gl_dir/bin/gh"; SIPNSHIP_BUDGET_LOG="$gl_dir/budget.txt" PATH="$gl_dir/bin:$PATH" gh_limit_why "HTTP 401: Bad credentials")"

. "$root/scripts/drive/paused-lib.sh"
rf_tab=$(printf '\t')
rf_facts=$(printf 'issue\t217\tWatering schedule\tstate:ready,queue:paused\t\t\nissue\t218\tShade map\tstate:ready\t\t\nissue\t219\tSeed list\tstate:in-progress,queue:paused\t\t\n')
eq "the plan holds the paused Ready issue only, with why" "hold${rf_tab}217${rf_tab}Watering schedule${rf_tab}Paused on purpose: no agent starts it until it is resumed" "$(paused_ready_holds "$rf_facts")"
cat > "$rf_dir/bin/gh" <<'GHEOF'
#!/bin/sh
[ "$1" = auth ] && exit 0
case "$*" in
  *"/comments"*) : ;;
  *"/issues/217 --jq .state") echo open ;;
  *"/issues/218 --jq .state") echo open ;;
  *"/issues/217 "*) echo "state:ready,queue:paused" ;;
  *"/issues/218 "*) echo "state:ready" ;;
esac
GHEOF
chmod +x "$rf_dir/bin/gh"
rf_claim() { (cd "$rf_dir" && CLAIM_HOLD_OFF=1 PATH="$rf_dir/bin:$PATH" sh "$root/scripts/drive/claim.sh" "$@" 2>/dev/null); }
eq "a paused issue no agent has started is refused to every starter" "taken: Paused on purpose: no agent starts it until it is resumed" "$(rf_claim 217 check)"
eq "and an issue that is not paused stays free" "free" "$(rf_claim 218 check)"
unset -f rf_run rf_claim
# A report from a user of the builder's app (spec 035) is refused by the same door and held by the plan.
rp_out=$(. "$root/scripts/drive/paused-lib.sh"; gh() { echo "${RP_LABELS}"; }; RP_LABELS=bug,state:from-users; paused_issue_why 9; printf '%s\n' "$PAUSED_ISSUE_WHY" >/dev/null; RP_LABELS=state:ready; paused_issue_why 9)
eq "claiming a user's report is refused, a ready issue is not" "A report from a user of your app, which is never work by itself: make a task from it first" "$rp_out"
eq "the plan holds one that also reads Ready, and no other" "hold 9 1" "$(. "$root/scripts/drive/paused-lib.sh"; paused_ready_holds "$(printf 'issue\t9\tWater\tstate:ready,state:from-users\nissue\t10\tSoil\tstate:ready\n')" | awk -F'\t' '{ n++ } $2 == 9 { print $1, $2 } END { print n }' | tr '\n' ' ' | sed 's/ $//')"
# The nightly audit names a report once, the day it passes 30 days with no answer.
fa_old=$(. /dev/null; FEEDBACK_AUDIT_NOW=$((40 * 86400)); GH_REPO=maya/garden; export FEEDBACK_AUDIT_NOW GH_REPO; fa_bin=$(mktemp -d); printf '#!/bin/sh\nprintf "3\\t%s\\n4\\t%s\\n5\\t%s\\n"\n' $((40 * 86400 - 30 * 86400 - 60)) $((40 * 86400 - 32 * 86400)) $((40 * 86400 - 86400)) > "$fa_bin/gh"; chmod +x "$fa_bin/gh"; PATH="$fa_bin:$PATH" sh "$root/templates/scripts/ci/feedback-audit.sh"; mv "$fa_bin" "$fa_bin.done")
eq "the audit names only the report that just passed 30 days" "A report from a user of your app, #3, has waited 30 days with no answer." "$fa_old"
eq "the nightly audit runs it" "1" "$(grep -c 'sh scripts/ci/feedback-audit.sh' "$root/templates/scripts/ci/nightly-audit.sh")"
