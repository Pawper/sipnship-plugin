#!/bin/sh
# File once: what the product files by itself, and the audit's repeated titles. Functions only.

# File once (#3899). Anything the product files by itself carries a hidden mark
# saying what it is about, and looks for an open issue with that mark first.
# KEY is one word, such as main-red. An open issue with the same title counts
# too, so one filed before the mark, or by hand, is not filed again;
# SELF_ISSUE_BY_MARK=1 turns that off where titles can rightly repeat.
self_issue_mark() { printf '<!-- sipnship-self:%s -->' "$1"; }

# self_issue_find KEY TITLE: the number of the open issue about KEY, or
# nothing. Fails when the open issues cannot be read, so nothing is filed blind.
self_issue_find() {
  sif_rows=$(gh api "repos/{owner}/{repo}/issues?state=open&per_page=100" --paginate \
    --jq '.[] | select(.pull_request | not) | [(.number | tostring), ((.body // "") | [scan("<!-- sipnship-self:[^ ]+ -->")] | join(" ")), .title] | @tsv') || return 1
  printf '%s\n' "$sif_rows" | tr -d '\r' | SIF_MARK=$(self_issue_mark "$1") SIF_TITLE=$2 awk -F'\t' -v by_mark="${SELF_ISSUE_BY_MARK:-}" '
    $1 !~ /^[0-9]+$/ { next }
    index($2, ENVIRON["SIF_MARK"]) { if (!m) m = $1; next }
    by_mark == "" && $3 == ENVIRON["SIF_TITLE"] { if (!t) t = $1 }
    END { if (m) print m; else if (t) print t }'
}

# self_issue KEY TITLE BODY_FILE LABEL...: prints "NUMBER filed", or "NUMBER
# open" when one is open already. SELF_ISSUE_AGAIN is one line added to the open
# one, at most once an hour; without it nothing is added.
self_issue() {
  si_key=$1; si_title=$2; si_body=$3; shift 3
  si_gh=gh
  if command -v gh_write >/dev/null 2>&1; then si_gh=gh_write; fi
  si_n=$(self_issue_find "$si_key" "$si_title") || { echo "The open issues could not be read, so \"$si_title\" is not filed now; the next run tries again." >&2; return 1; }
  if [ -n "$si_n" ]; then
    if [ -n "${SELF_ISSUE_AGAIN:-}" ]; then
      si_again="<!-- sipnship-self-again:$si_key -->"
      si_recent=$(gh api "repos/{owner}/{repo}/issues/$si_n/comments?per_page=100" --paginate \
        --jq ".[] | select((.body // \"\") | contains(\"$si_again\")) | select((.created_at | fromdate) > (now - 3600)) | .id") || si_recent=unread
      if [ -z "$si_recent" ]; then
        $si_gh api -X POST "repos/{owner}/{repo}/issues/$si_n/comments" -f body="$SELF_ISSUE_AGAIN
$si_again" >/dev/null 2>&1 || true
      fi
    fi
    printf '%s open\n' "$si_n"
    return 0
  fi
  si_tmp=${TMPDIR:-/tmp}/self-issue.$$.md
  { cat "$si_body"; printf '\n\n'; self_issue_mark "$si_key"; printf '\n'; } > "$si_tmp"
  si_count=$#
  for si_l in "$@"; do set -- "$@" -f "labels[]=$si_l"; done
  shift "$si_count"
  si_n=$($si_gh api -X POST "repos/{owner}/{repo}/issues" -f title="$si_title" -F body=@"$si_tmp" "$@" --jq .number) || { rm -f "$si_tmp"; return 1; }
  rm -f "$si_tmp"
  printf '%s filed\n' "$(printf '%s' "$si_n" | tr -d '\r')"
}

# self_issue_say KEY TITLE BODY LABEL...: self_issue with the body as words.
self_issue_say() {
  sis_f=${TMPDIR:-/tmp}/self-issue-body.$$.md
  printf '%s\n' "$3" > "$sis_f"
  sis_key=$1; sis_title=$2; shift 3
  sis_rc=0
  self_issue "$sis_key" "$sis_title" "$sis_f" "$@" || sis_rc=1
  rm -f "$sis_f"
  return "$sis_rc"
}

# repeated_titles ROWS: ROWS is "NUMBER<TAB>TITLE" for each open issue. One line
# for each title two or more of them share, naming the numbers; nothing when
# none do.
repeated_titles() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' '
    $1 ~ /^[0-9]+$/ { t = substr($0, index($0, "\t") + 1); k = tolower(t)
      if (!(k in n)) { order[++c] = k; title[k] = t }
      n[k]++; list[k] = list[k] (list[k] == "" ? "" : ", ") "#" $1 }
    END { for (i = 1; i <= c; i++) { k = order[i]; if (n[k] > 1) printf "- \"%s\" is open %d times: %s\n", title[k], n[k], list[k] } }'
}
