#!/bin/sh
# Say when one of the project's own workflows has stopped working: one line
# per workflow, nothing when all is well. The session brief and the nightly
# audit both run it, so they never disagree. Two things are said:
#   - it has failed every time, five runs in a row or two or more reaching
#     back an hour, with no success between (workflow_failing); a failed run
#     with no job in it means GitHub could not read the workflow's file,
#   - it passed before its last change on main and has failed every run
#     since, even once (workflow_breaks): a template sync once broke a
#     project's nightly audit and nothing said so for two days.
#
# Usage: sh scripts/ci/workflow-breaks.sh [BASE]
# Reads each workflow's last change from git (origin/BASE as fetched, default
# main), the newest hundred runs and the newest hundred on BASE in two REST
# calls, and one more call for each workflow that keeps failing.
here=$(dirname "$0")
. "$here/lib.sh"
. "$here/workflow-failing-lib.sh"
base=${1:-main}
command -v gh >/dev/null 2>&1 || exit 0
tab=$(printf '\t')
changes=""
for wf in .github/workflows/*.yml; do
  [ -f "$wf" ] || continue
  c=$(git log -1 --first-parent --format='%ct%x09%cs%x09%s' "origin/$base" -- "$wf" 2>/dev/null | tr -d '\r')
  [ -n "$c" ] || continue
  changes="$changes$wf$tab$c
"
done

# runs QUERY [JQ_STEP]: finished runs as "path<TAB>conclusion<TAB>created_epoch<TAB>id".
runs() {
  gh api "repos/{owner}/{repo}/actions/runs?per_page=100$1" \
    --jq '.workflow_runs[] | select(.status == "completed") '"${2:-}"' | "\(.path)\t\(.conclusion // "")\t\(.created_at)\t\(.id)"' 2>/dev/null | tr -d '\r' \
    | while IFS="$tab" read -r r_path r_conc r_at r_id; do
      r_epoch=$(date -u -d "$r_at" +%s 2>/dev/null || date -u -j -f %Y-%m-%dT%H:%M:%SZ "$r_at" +%s 2>/dev/null || echo 0)
      printf '%s\t%s\t%s\t%s\n' "$r_path" "$r_conc" "$r_epoch" "$r_id"
    done
}

changed=""
[ -z "$changes" ] || changed=$(workflow_breaks "$(runs "")" "$changes")

# Only BASE's own runs say a workflow keeps failing: a red check on a
# change's branch is the change's fault, not the workflow's.
failing=$(workflow_failing "$(runs "&branch=$base&status=completed" '| select((.event // "") | startswith("pull_request") | not)')" "$(date +%s)")
while IFS="$tab" read -r path count since id; do
  [ -n "$path" ] && [ -f "$path" ] || continue
  name=${path##*/}
  when=$(date -d "@$since" '+%Y-%m-%d %H:%M' 2>/dev/null || date -r "$since" '+%Y-%m-%d %H:%M' 2>/dev/null)
  line="$name has failed every run ($count in a row) since $when"
  jobs=$(gh api "repos/{owner}/{repo}/actions/runs/$id/jobs?per_page=1" --jq .total_count 2>/dev/null | tr -d '\r')
  [ "$jobs" != 0 ] || line="$line: no job starts, so GitHub could not read .github/workflows/$name"
  # Also broken by its last change: one line for the file, with the change.
  change=$(printf '%s\n' "$changed" | awk -v p="$name has failed " 'index($0, p) == 1 { sub(/^.*since it was changed/, "changed"); print }')
  if [ -n "$change" ]; then
    line="$line; it passed until it was $change"
    changed=$(printf '%s\n' "$changed" | awk -v p="$name has failed " 'index($0, p) != 1')
  fi
  printf '%s\n' "$line"
done <<EOF
$failing
EOF
[ -z "$changed" ] || printf '%s\n' "$changed"
