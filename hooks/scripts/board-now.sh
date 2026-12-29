#!/bin/sh
# One network call for the whole board. Prints tab-separated facts:
#
#   pr      NUMBER  TITLE  ROLLUP  MERGEABLE  HEAD_BRANCH  FILES(comma separated)  UPDATED_AT
#   issue   NUMBER  TITLE  LABELS(comma separated)  UPDATED_AT  BODY(shortened)  PATHS(comma separated)  TOUCHES
#   total   ISSUES_OPEN
#
# PATHS is every path-shaped word of the issue's whole text, so an issue written
# the usual way (what happened first, its Spec line last) is placed by a path
# past the 300th character; the plan reads it with the same rule it reads a
# body with (bundle-lib.sh body_paths), at no extra call per issue (#2273).
# TOUCHES(its first line's list) is what follows "Touches:" when the body's
# first line is one, whole however long, else empty: an issue that lists its
# files is planned from that list alone (bundle-lib.sh listed_files, #2444).
# Read from the raw body, not bodyText: bodyText is rendered and cached apart
# from the stored text, so a Touches line just added can still read empty for
# a time after the edit even though the raw body already carries it (#3283).
# The convention is plain text with no markdown to render, so nothing is lost.
#
# BODY is the first 300 characters, then every wait, named design, awaited
# read and "Design: #N" line written anywhere in the body, so a cut never
# hides or halves one (board_body_facts, hold-reasons-lib.sh, #3024).
#
# ROLLUP is the head commit's check rollup: SUCCESS, FAILURE, ERROR,
# PENDING, EXPECTED, or NONE when there are no checks. UPDATED_AT is the
# item's last-updated time, which the board digest compares against the
# time each saved summary was written. The session brief, the drive's plan
# and the board reader all read this; none makes another call per pull
# request or per issue. Exits non-zero and prints nothing when gh is
# missing, signed out or offline, so callers can say "(unavailable)".
#
# A token that may not read check results (a fine-grained token cannot be
# given the Checks permission) is refused for that one field. The board is
# then read again without it and each pull request's checks come from the
# Actions runs and commit statuses (board-checks-lib.sh), so the board never
# fails for one refused field; a line on stderr says so.
command -v gh >/dev/null 2>&1 || exit 1
# A read made in the last BOARD_NOW_TTL seconds (default 30) is answered from the copy kept in .scratch/board, so a
# coordinator that looks again at once (the brief, the plan, the reader, each on its own) spends one call, not several
# (#4237). BOARD_NOW_TTL=0 always reads fresh. Only a whole, successful read is kept; the copy never leaves the checkout.
bn_ttl=${BOARD_NOW_TTL:-30}
bn_top=$(git rev-parse --show-toplevel 2>/dev/null) || bn_top=""
bn_keep=""
if [ -n "$bn_top" ] && [ "$bn_ttl" -gt 0 ] 2>/dev/null; then
  bn_keep="$bn_top/.scratch/board/now.cache"
  bn_age=$(( $(date +%s) - $(date -r "$bn_keep" +%s 2>/dev/null || echo 0) ))
  if [ -s "$bn_keep" ] && [ "$bn_age" -ge 0 ] && [ "$bn_age" -lt "$bn_ttl" ]; then cat "$bn_keep"; exit 0; fi
fi
here_bn=$(dirname "$0")
. "$here_bn/board-checks-lib.sh"
. "$here_bn/../../scripts/drive/hold-reasons-lib.sh"; . "$here_bn/../../scripts/drive/held-running-lib.sh"
# The board read's own GitHub calls are counted by name, "coordinator" (#3412), unless a caller that counts itself (the
# wake check) already began. Never a gate: with no counter shipped, nothing is wrapped.
if [ -f "$here_bn/../../templates/scripts/ci/queue/gh-count.sh" ]; then . "$here_bn/../../templates/scripts/ci/queue/gh-count.sh"; bn_cdir=$(mktemp -d "${TMPDIR:-/tmp}/bn-XXXXXX"); queue_count_gh_begin "$bn_cdir" coordinator; trap 'rm -rf "$bn_cdir"' EXIT; fi

# board_query COMMIT_FIELD: the query, with the field read from the head commit.
board_query() {
  printf '%s' 'query($owner:String!,$name:String!){repository(owner:$owner,name:$name){
  pullRequests(states:OPEN,first:30,orderBy:{field:UPDATED_AT,direction:DESC}){nodes{
    number title mergeable headRefName updatedAt
    commits(last:1){nodes{commit{'"$1"'}}}
    files(first:50){nodes{path}}
  }}
  issues(states:OPEN,first:100,orderBy:{field:UPDATED_AT,direction:DESC}){totalCount nodes{
    number title updatedAt bodyText body labels(first:10){nodes{name}}
  }}
}}'
}

# board_read COMMIT_FIELD: the facts; the fourth field of a pull request is its
# rollup, or its head commit's oid when the rollup was not asked for.
board_read() {
  br_raw=$(gh api graphql -F owner='{owner}' -F name='{repo}' -f query="$(board_query "$1")" --jq '
  .data.repository as $r
  | ($r.pullRequests.nodes[] | [
      "pr", .number, (.title | gsub("[\\t\\n\\r]"; " ")),
      (.commits.nodes[0].commit | (.statusCheckRollup.state // .oid // "NONE")),
      .mergeable, .headRefName,
      ([.files.nodes[]?.path] | join(",")),
      .updatedAt
    ] | @tsv),
    ($r.issues.nodes[] | [
      "issue", .number, (.title | gsub("[\\t\\n\\r]"; " ")),
      ([.labels.nodes[].name] | join(",")),
      .updatedAt,
      ((.bodyText // "") | gsub("[\\t\\r]"; " ") | gsub("\\n"; "\u001e")),
      ([(.bodyText // "") | gsub("[^A-Za-z0-9_.*/-]+"; " ") | split(" ")[] | select(test("/") and (test("//") | not) and (test("^[#/]") | not))] | unique | join(",") | .[0:1500]),
      ((.body // "") | split("\n")[0] | if test("^[ ]*Touches:") then (sub("^[ ]*Touches:[ ]*"; "") | gsub("[\\t\\r]"; " ") | .[0:1500]) else "" end)
    ] | @tsv),
    (["total", $r.issues.totalCount] | @tsv)
') || return 1
  board_body_facts "$br_raw"
}

# bn_save OUT: keeps a whole read for the next look within the window.
bn_save() {
  [ -n "$bn_keep" ] && [ -n "$1" ] || return 0
  { mkdir -p "$(dirname "$bn_keep")" && printf '%s\n' "$1" > "$bn_keep.$$" && mv "$bn_keep.$$" "$bn_keep"; } 2>/dev/null || true
}

# One trap for both: a second EXIT trap replaces the first, which left the counting folder behind (#6445).
bn_err=$(mktemp "${TMPDIR:-/tmp}/sipnship.XXXXXX"); trap 'rm -f "$bn_err"; [ -z "${bn_cdir:-}" ] || rm -rf "$bn_cdir"' EXIT
if bn_out=$(board_read 'statusCheckRollup{state}' 2>"$bn_err"); then
  printf '%s\n' "$bn_out"
  bn_save "$bn_out"
elif [ "$(token_refusal "$(cat "$bn_err")")" = yes ]; then
  echo "this token can't read check results; the checks are read from the Actions runs and commit statuses instead" >&2
  bn_out=$(board_read 'oid' 2>"$bn_err") || { cat "$bn_err" >&2; exit 1; }
  bn_out=$(pr_rollups "$bn_out")
  printf '%s\n' "$bn_out"
  bn_save "$bn_out"
else
  cat "$bn_err" >&2
  exit 1
fi
