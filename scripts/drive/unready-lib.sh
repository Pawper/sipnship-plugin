#!/bin/sh
# A published round stays approved while the board moves on (#6899): an issue it names may since have been set to
# waiting, blocked, parked or paused, or closed. Its start is held, saying which, before anything else is weighed.
# Sourced by approval.sh. The issues are read together in one call, each on its own only when that answers nothing for it.

# unready_why STATE LABELS (comma separated): why an issue in that state takes no start, or nothing. An issue with no
# State label, or in progress, is left to the checks that follow.
unready_why() {
  [ "$(printf '%s' "$1" | tr 'A-Z' 'a-z')" != closed ] || { echo "it has been closed"; return 0; }
  uw=",$(printf '%s' "$2" | tr -d '\r' | tr 'A-Z' 'a-z' | sed 's/state: /state:/g; s/ /-/g'),"
  case "$uw" in
    *,state:waiting-on-owner,*|*,state:waiting-on-you,*) echo "it is now waiting on you" ;;
    *,state:waiting-on-service,*) echo "it is now waiting on an outside service" ;;
    *,state:blocked,*) echo "it is now blocked" ;;
    *,state:parked,*) echo "it is now parked" ;;
    *,queue:paused,*) echo "it is now paused" ;;
  esac
}

# unready_read N...: "N<TAB>STATE<TAB>LABELS<TAB>COMMENTS<TAB>FIRST LINE" for each issue GitHub answered, in one GraphQL
# read; nothing when it fails. The count and the first line spare the look a read an issue later on (#7366).
unready_read() {
  ur_q=""; for ur_n in "$@"; do ur_q="$ur_q i$ur_n: issueOrPullRequest(number: $ur_n) { ... on Issue { number state body comments { totalCount } labels(first: 50) { nodes { name } } } }"; done
  gh api graphql -F owner='{owner}' -F name='{repo}' -f query="query(\$owner:String!,\$name:String!){repository(owner:\$owner,name:\$name){$ur_q}}" \
    --jq '.data.repository | to_entries[] | .value | select(. != null and .number != null) | [(.number | tostring), .state, ([.labels.nodes[].name] | join(",")), (.comments.totalCount // "" | tostring), ((.body // "") | split("\n")[0] // "" | gsub("[\r\t]"; " "))] | @tsv' 2>/dev/null | tr -d '\r'
}

# unready_left_out GOALS: GOALS with each issue that takes no start taken out of its dispatch and said in one "held:"
# line; a dispatch with no issue left goes. Other goals pass as they are. An issue that cannot be read is not held.
unready_left_out() {
  ul_nums=$(printf '%s\n' "$1" | awk -F'\t' '$1 ~ /^dispatch / { n = split(substr($1, 10), a, " "); for (i = 1; i <= n; i++) { sub(/:$/, "", a[i]); if (a[i] ~ /^[0-9]+$/) print a[i] } }')
  [ -n "$ul_nums" ] || { printf '%s\n' "$1"; return 0; }
  ul_read=$(unready_read $ul_nums)
  # Kept for the rest of this look (approval-time-lib.sh's issue_lines): NUMBER, comment count, first line.
  [ -z "${UNIT_LINES:-}" ] || printf '%s\n' "$ul_read" | awk -F'\t' -v OFS='\t' 'NF >= 5 { print $1, $4, $5 }' > "$UNIT_LINES" 2>/dev/null
  printf '%s\n' "$1" | while IFS= read -r ul_l; do
    ul_head=${ul_l%%	*}; ul_rest=${ul_l#"$ul_head"}
    case "$ul_head" in
      "dispatch "*)
        ul_keep=""; ul_colon=""; ul_words=${ul_head#dispatch }
        # "dispatch 41 42: words" in one field: the numbers end at the colon, the words are kept.
        case "$ul_words" in *:*) ul_colon=":${ul_words#*:}"; ul_words=${ul_words%%:*} ;; esac
        for ul_n in $ul_words; do
          case "$ul_n" in ''|*[!0-9]*) ul_keep="$ul_keep $ul_n"; continue ;; esac
          ul_is=$(printf '%s\n' "$ul_read" | awk -F'\t' -v n="$ul_n" '$1 == n { print $2 "\t" $3; exit }')
          [ -n "$ul_is" ] || ul_is=$(gh api "repos/{owner}/{repo}/issues/$ul_n" --jq '[.state, ([.labels[]?.name] | join(","))] | @tsv' </dev/null 2>/dev/null | tr -d '\r')
          ul_why=$(unready_why "$(printf '%s' "$ul_is" | cut -f1)" "$(printf '%s' "$ul_is" | cut -s -f2)")
          if [ -z "$ul_why" ]; then ul_keep="$ul_keep $ul_n"
          else printf 'held: issue #%s is not started: %s\n' "$ul_n" "$ul_why"; fi
        done
        [ -z "$ul_keep" ] || printf 'dispatch%s%s%s\n' "$ul_keep" "$ul_colon" "$ul_rest" ;;
      *) printf '%s\n' "$ul_l" ;;
    esac
  done
}
