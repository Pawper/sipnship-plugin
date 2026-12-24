#!/bin/sh
# Count one drive look's GitHub calls, by script and by kind of read, with no
# call to GitHub (#2863): the wake check runs every script of a look as it
# does on a builder's machine, each wrapped so the suite's stand-in gh
# (fixtures/look-count/gh) knows which script called, against a small board
# of Maya's rooftop-garden app in a project folder of its own.
#
#   sh tests/look-count.sh [OUT_DIR]
#
# Prints "calls: N (answered from the look's own reads: M)", then one
# "script<TAB>NAME<TAB>N" line per script and one "kind<TAB>KIND<TAB>N" line
# per kind of read, most first; leaves the stand-in's log in OUT_DIR/log.
# LOOK_CACHE=off counts the look with its shared reads turned off. Run again over the same OUT_DIR, it is the look
# a wake later on a builder's machine: what GitHub answers as unchanged (a 304) is free, so it is not a call.
here=$(cd "$(dirname "$0")" && pwd)
pl=$(cd "$here/.." && pwd)
d=${1:-$(mktemp -d)}
mkdir -p "$d" && d=$(cd "$d" && pwd)
mkdir -p "$d/bin" "$d/proj" "$d/w" "$d/home/.claude/plugins"
cp "$here/fixtures/look-count/gh" "$d/bin/gh"; chmod +x "$d/bin/gh"
# No service: a send to it fails at once, as it does for a project with only the free plugin.
printf '#!/bin/sh\nexit 7\n' > "$d/bin/curl"; chmod +x "$d/bin/curl"
for s in spend-send:drive/spend-send.sh update:release/update-if-behind.sh prepare:release/prepare.sh \
  fix-side:drive/fix-side.sh claim-stale:drive/claim-stale.sh fix-owed:drive/fix-owed.sh fix-main-owed:drive/fix-main-owed.sh \
  plan:drive/plan.sh approval:drive/approval.sh work-requests:drive/work-requests.sh; do
  printf '#!/bin/sh\nLOOK_SCRIPT=%s exec sh "%s" "$@"\n' "${s%%:*}" "$pl/scripts/${s#*:}" > "$d/w/${s%%:*}.sh"
done
ver=$(sed -n 's/^[[:space:]]*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$pl/.claude-plugin/plugin.json" | head -n 1)
name=$(sed -n 's/^[[:space:]]*"name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$pl/.claude-plugin/plugin.json" | head -n 1)
printf '{\n "plugins": {\n  "%s@%s": [\n   {\n    "scope": "user",\n    "version": "%s"\n   }\n  ]\n }\n}\n' "$name" "$name" "$ver" > "$d/home/.claude/plugins/installed_plugins.json"
( cd "$d/proj" && git init -q -b main 2>/dev/null && git -c user.name=maya -c user.email=maya@example.com commit -q --allow-empty -m start \
  && git remote add origin https://github.com/maya/rooftop-garden.git ) >/dev/null 2>&1
: > "$d/log"
# It counts calls, never time: a step the look cuts on a busy machine takes its calls, and what it would start,
# with it, so every bound of the look is set far above what a slow run takes.
( cd "$d/proj" && WAKE_STEP_SECONDS=900 WAKE_PRE_SECONDS=100000 WAKE_PLAN_SECONDS=900 WAKE_APPROVAL_SECONDS=900 WAKE_PREPARE_SECONDS=900 HOME="$d/home" SIPNSHIP_HOME="$d/home/.sipnship" GIT_ALLOW_PROTOCOL=file LOOK_LOG="$d/log" LOOK_FIXTURES="$here/fixtures/look-count" LOOK_PUBLISHED="$ver" \
  PATH="$d/bin:$PATH" LOOK_SCRIPT=wake-check WAKE_SPEND="$d/w/spend-send.sh" WAKE_UPDATE="$d/w/update.sh" WAKE_PREPARE="$d/w/prepare.sh" \
  WAKE_FIX_SIDE="$d/w/fix-side.sh" WAKE_CLAIM_STALE="$d/w/claim-stale.sh" WAKE_FIX_OWED="$d/w/fix-owed.sh" WAKE_FIX_MAIN_OWED="$d/w/fix-main-owed.sh" \
  WAKE_PLAN="$d/w/plan.sh" WAKE_APPROVAL="$d/w/approval.sh" WAKE_REQUESTS="$d/w/work-requests.sh" \
  sh "$pl/scripts/drive/wake-check.sh" > "$d/out" 2>&1 )
awk -F'\t' '$5 == "call" { n++ } $5 == "cached" { c++ } END { printf "calls: %d (answered from the look'"'"'s own reads: %d)\n", n, c }' "$d/log"
awk -F'\t' '$5 == "call" { n[$1]++ } END { for (s in n) printf "script\t%s\t%d\n", s, n[s] }' "$d/log" | sort -t"$(printf '\t')" -k3,3nr -k2,2
awk -F'\t' '$5 != "call" { next }
  { p = $3; sub(/^repos\/\{owner\}\/\{repo\}\//, "", p)
    if ($2 != "GET") k = "writes (comments, labels)"
    else if (p == "graphql") k = "the board (one GraphQL read)"
    else if (p ~ /labels=drive/ || p ~ /^issues\/900([\/?]|$)/) k = "the drive issue and its comments"
    else if (p == "rate_limit") k = "the budget reading (free)"
    else if (p ~ /^pulls\?/) k = "the open pull request list"
    else if (p ~ /^pulls\/[0-9]+$/) k = "one pull request"
    else if (p ~ /^commits\/[^\/]+\/check-runs/) k = "a head commit'"'"'s checks"
    else if (p ~ /^commits\//) k = "a commit'"'"'s time"
    else if (p ~ /^actions\//) k = "Actions runs, jobs and runners"
    else if (p ~ /^issues\/[0-9]+\/(comments|events)/) k = "an issue'"'"'s comments"
    else if (p ~ /^issues\/[0-9]+$/) k = "one issue"
    else if (p ~ /^issues[?\/]/) k = "issue and comment lists"
    else if (p ~ /tags|releases/) k = "the plugin'"'"'s published versions"
    else if (p ~ /^git\//) k = "branches"
    else k = "other (" p ")"
    n[k]++ }
  END { for (k in n) printf "kind\t%s\t%d\n", k, n[k] }' "$d/log" | sort -t"$(printf '\t')" -k3,3nr -k2,2
