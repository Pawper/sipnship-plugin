#!/bin/sh
# Setup lands its own first change (#6962), so the person presses nothing. A
# project has no queue until that change is on its main branch, so nothing else
# can land it. This merges only then: once main has the queue it refuses, and
# every later change lands through the queue.
#
# Usage, from the project folder:
#   sh land-first.sh PR --runners N    (N as finish.sh is given it)
# Ends 0 when the change is on main, 3 when its checks are not finished (run it
# again in a few minutes), 1 when it must not be merged as it stands.
pr=${1:-}
runners=
[ "${2:-}" = --runners ] && runners=${3:-}
case "$pr:$runners" in
  *[!0-9:]*|:*|*:) echo "Usage: sh land-first.sh PR --runners N" >&2; exit 2 ;;
esac

stop() { printf 'First change: %s\n' "$1"; exit "${2:-1}"; }
last() { printf '%s' "$1" | tail -n 1; }
tab=$(printf '\t')

line=$(gh api "repos/{owner}/{repo}/pulls/$pr" --jq '[.state, (.merged | tostring), .base.ref, .head.sha, (.mergeable | tostring), (.draft | tostring)] | @tsv' 2>&1) \
  || stop "GitHub could not be read, so nothing was merged. $(last "$line")"
IFS=$tab read -r state merged base sha mergeable draft <<EOF
$line
EOF
[ "$merged" != true ] || stop "it is already on $base." 0
[ "$state" = open ] || stop "it is closed, so nothing was merged."
[ "$draft" != true ] || stop "it is still a draft, so nothing was merged."
[ "$mergeable" != false ] || stop "it conflicts with $base, so nothing was merged. Bring $base into its branch and push."

if out=$(gh api "repos/{owner}/{repo}/contents/scripts/ci/merge-queue.sh?ref=$base" --jq .path 2>&1); then
  stop "$base already has its queue, so this change lands through it: nothing was merged."
fi
case "$out" in *"HTTP 404"*) ;; *) stop "GitHub could not be read, so nothing was merged. $(last "$out")" ;; esac

checks=$(gh api "repos/{owner}/{repo}/commits/$sha/check-runs?per_page=100" --jq '.check_runs[] | [.status, (.conclusion // "-"), .name] | @tsv' 2>&1) \
  || stop "its checks could not be read, so nothing was merged. $(last "$checks")"
[ -n "$checks" ] || stop "none of its checks has started yet." 3
bad=$(printf '%s\n' "$checks" | awk -F'\t' '$1 == "completed" && $2 != "success" && $2 != "skipped" && $2 != "neutral" { print $3; exit }')
[ -z "$bad" ] || stop "the check \"$bad\" did not pass, so nothing was merged. Fix it on the change's branch and push."
[ -z "$(printf '%s\n' "$checks" | awk -F'\t' '$1 == "in_progress"')" ] || stop "its checks are still running." 3

# A check still waiting for a machine: before the project has any build machine (they are added after this merge,
# by finish.sh) nothing could ever run it, so it does not keep the change out.
waiting=$(printf '%s\n' "$checks" | awk -F'\t' '$1 != "completed" { n++ } END { print n + 0 }')
if [ "$waiting" -gt 0 ]; then
  have=$(gh api 'repos/{owner}/{repo}/actions/runners?per_page=100' --jq '.total_count' 2>/dev/null) \
    || stop "GitHub could not be read, so nothing was merged."
  [ "$runners" -gt 0 ] && [ "$have" = 0 ] || stop "its checks have not finished." 3
fi

out=$(gh api -X PUT "repos/{owner}/{repo}/pulls/$pr/merge" -f "sha=$sha" -f merge_method=merge 2>&1) \
  || stop "GitHub did not merge it. $(last "$out")"
if [ "$waiting" -gt 0 ]; then
  stop "it is on $base. Checks that wait for build machines run once the project has them." 0
fi
stop "its checks passed, and it is on $base." 0
