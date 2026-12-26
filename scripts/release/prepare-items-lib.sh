#!/bin/sh
# What release/prepare.sh reads before it makes anything: the open issues and pull requests that name the version, a release
# that just landed, and whether the count of unreleased changes can be trusted. Sourced by prepare.sh, whose next, ref,
# count, issue and fail these read.

# One REST call for the open issues and pull requests (the issues list holds both): "NUMBER<TAB>TITLE<TAB>KIND<TAB>PERSON",
# KIND "issue" or "pull", PERSON "yes" when the issue is marked in progress. Any whose title names the number and says
# plugin or release is the release. Stand-ins: PREPARE_ISSUES lines are "NUMBER<TAB>TITLE[<TAB>in-progress]", PREPARE_PULLS
# lines "NUMBER<TAB>TITLE".
read_items() {
  if [ -n "${PREPARE_ISSUES:-}" ]; then
    items=$( { tr -d '\r' < "$PREPARE_ISSUES" | awk -F'\t' 'NF { print $1 "\t" $2 "\tissue\t" ($3 == "in-progress" ? "yes" : "no") }'
               [ -f "${PREPARE_PULLS:-/dev/null}" ] && tr -d '\r' < "$PREPARE_PULLS" | awk -F'\t' 'NF { print $1 "\t" $2 "\tpull\tno" }'; } 2>/dev/null )
  else
    # A list that could not be read is not an empty one: reading it as "nothing open" would file a second issue for a version.
    ri_rows=$(gh api --paginate "repos/{owner}/{repo}/issues?state=open&per_page=100" --jq '.[] | [.number, .title, (if .pull_request then "pull" else "issue" end), (if ([.labels[].name] | index("state:in-progress")) then "yes" else "no" end)] | @tsv' 2>/dev/null) || fail "the open issues could not be read${issue:+ (issue #$issue)}"
    items=$(printf '%s\n' "$ri_rows" | tr -d '\r')
  fi
  # Oldest number first: every preparation settles on the same issue for a version.
  items=$(printf '%s\n' "$items" | sort -n -k1,1)
}
# find_open KIND PERSON: the first open item of that kind (and, for PERSON yes or no, marked or not) naming the number.
find_open() {
  printf '%s\n' "$items" | awk -F'\t' -v v="$next" -v kind="$1" -v person="$2" '
    $3 != kind || (person != "any" && $4 != person) { next }
    { s = $2; i = index(s, v); if (!i) next
      c = substr(s, i + length(v), 1)
      if (c ~ /[0-9]/ || (c == "." && substr(s, i + length(v) + 1, 1) ~ /[0-9]/)) next
      if (tolower(s) !~ /(plugin|release)/) next
      print $1; exit }'
}
# find_all KIND: every open item of that kind naming the number, one per line (the duplicates of a release issue, #5556).
# An issue a person has in progress is never listed.
find_all() {
  printf '%s\n' "$items" | awk -F'\t' -v v="$next" -v kind="$1" '
    $3 != kind || $4 == "yes" { next }
    { s = $2; i = index(s, v); if (!i) next
      c = substr(s, i + length(v), 1)
      if (c ~ /[0-9]/ || (c == "." && substr(s, i + length(v) + 1, 1) ~ /[0-9]/)) next
      if (tolower(s) !~ /(plugin|release)/) next
      print $1 }'
}
# close_duplicates KEPT: closes every other open release issue for this version, each with one plain comment. PREPARE_CLOSE
# (a script run with NUMBER KEPT) stands in for the REST calls.
close_duplicates() {
  for cd_n in $(find_all issue); do
    [ "$cd_n" = "$1" ] || close_copy "$cd_n" "$1"
  done
}
# close_copy NUMBER KEPT: closes one copy of the release issue KEPT.
close_copy() {
  if [ -n "${PREPARE_CLOSE:-}" ]; then sh "$PREPARE_CLOSE" "$1" "$2" >/dev/null 2>&1 || true
  else
    gh api "repos/{owner}/{repo}/issues/$1/comments" -f body="This release is already filed as #$2; closing this copy so there is one." >/dev/null 2>&1 || true
    gh api -X PATCH "repos/{owner}/{repo}/issues/$1" -f state=closed -f state_reason=not_planned >/dev/null 2>&1 || true
  fi
}
# close_landed CUR: closes every open release issue (none a person has in progress) whose title names a version no newer than
# CUR, the version main or the public release already holds: that release landed, so the issue is a leftover copy. Each gets
# one plain comment. PREPARE_CLOSE (a script run with NUMBER and CUR) stands in for the REST calls.
close_landed() {
  for cl_n in $(printf '%s\n' "$items" | awk -F'\t' -v cur="$1" '
    function key(v, a) { split(v, a, "."); return a[1] * 1000000 + a[2] * 1000 + a[3] }
    $3 != "issue" || $4 == "yes" { next }
    tolower($2) !~ /(plugin|release)/ { next }
    { if (match($2, /[0-9]+\.[0-9]+\.[0-9]+/) && key(substr($2, RSTART, RLENGTH)) <= key(cur)) print $1 }'); do
    if [ -n "${PREPARE_CLOSE:-}" ]; then sh "$PREPARE_CLOSE" "$cl_n" "landed-$1" >/dev/null 2>&1 || true
    else
      gh api "repos/{owner}/{repo}/issues/$cl_n/comments" -f body="This release has already landed as $1; closing this leftover." >/dev/null 2>&1 || true
      gh api -X PATCH "repos/{owner}/{repo}/issues/$cl_n" -f state=closed -f state_reason=not_planned >/dev/null 2>&1 || true
    fi
  done
}
# count_doubt: why the count of unreleased changes cannot be trusted, or nothing. A published release read wrongly counts from
# far back in history, and a copy holding only part of the history counts from its cut edges.
count_doubt() {
  if [ "$(git rev-parse --is-shallow-repository 2>/dev/null)" = true ]; then echo "this copy holds only part of the history"; return 0; fi
  ct_back=${PREPARE_RELEASES_BACK:-30}
  ct_old=$(gitb log --format=%H -n "$ct_back" -G'"version"' "$ref" -- plugin/.claude-plugin/plugin.json 2>/dev/null | awk -v n="$ct_back" 'NR == n')
  [ -n "$ct_old" ] || return 0
  ct_most=$(gitb rev-list --count "$ct_old..$ref" -- plugin/ 2>/dev/null)
  case "$ct_most" in ''|*[!0-9]*) return 0 ;; esac
  [ "$count" -le "$ct_most" ] || echo "$count changes reaches back past the last $ct_back releases"
}
# landed_issue: a release issue for this version closed within PREPARE_LANDED_MINUTES (120), which a landed release's pull
# request does. One REST read, only when no issue is open and one is about to be filed. PREPARE_LANDED (lines
# "NUMBER<TAB>TITLE") stands in for it.
landed_issue() {
  if [ -n "${PREPARE_LANDED:-}" ]; then li_items=$(tr -d '\r' < "$PREPARE_LANDED" 2>/dev/null)
  else
    li_since=$(date -u -d "-${PREPARE_LANDED_MINUTES:-120} minutes" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null) || return 0
    li_items=$(gh api "repos/{owner}/{repo}/issues?state=closed&per_page=30&sort=updated&direction=desc&since=$li_since" --jq '.[] | select(.pull_request == null) | select(.closed_at >= "'"$li_since"'") | [.number, .title] | @tsv' 2>/dev/null | tr -d '\r')
  fi
  printf '%s\n' "$li_items" | awk -F'\t' -v v="$next" '
    { s = $2; i = index(s, v); if (!i) next
      c = substr(s, i + length(v), 1)
      if (c ~ /[0-9]/ || (c == "." && substr(s, i + length(v) + 1, 1) ~ /[0-9]/)) next
      if (tolower(s) !~ /(plugin|release)/) next
      print $1; exit }'
}
