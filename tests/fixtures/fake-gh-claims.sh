#!/bin/sh
# A stand-in for gh api: comments live in $FAKE/comments (ID, epoch, first line), open pull requests
# in $FAKE/pulls, every pull request's branch and state (any state) in $FAKE/pr-branches (#2259). The
# issue's own state and labels, for the release step that sets State by script (#2441), live in
# $FAKE/issue-info as "STATE<TAB>LABELS,CSV"; a PUT to its labels is recorded whole in $FAKE/put-labels.
[ "$1" = auth ] && exit 0
shift; method=GET; body=; url=; jqexpr=
while [ $# -gt 0 ]; do case "$1" in -X) method=$2; shift ;; -f) body=${2#body=}; shift ;; -F) case "$2" in body=@*) body=$(cat "${2#body=@}") ;; esac; shift ;; --jq) jqexpr=$2; shift ;; repos/*) url=$1 ;; esac; shift; done
case "$method $url" in
  "GET repos/{owner}/{repo}/issues/"[0-9]*"/comments"*) cat "$FAKE/comments" ;;
  "GET repos/{owner}/{repo}/issues/"[0-9]*)
    case "$jqexpr" in
      *labels*) [ -f "$FAKE/issue-info" ] && cat "$FAKE/issue-info" ;;
      *) echo open ;;
    esac ;;
  "GET repos/{owner}/{repo}/pulls?head={owner}:"*) hb=${url#*head=\{owner\}:}; hb=${hb%%&*}; awk -F'\t' -v b="$hb" '$1 == b' "$FAKE/pr-branches" ;;
  "GET repos/{owner}/{repo}/pulls/"[0-9]*) [ -f "$FAKE/pr-fail" ] && exit 1; echo "issue-217-compost" ;;
  "GET repos/{owner}/{repo}/pulls"*)
    case "$jqexpr" in
      *head.sha*) [ -f "$FAKE/pulls3" ] && cat "$FAKE/pulls3" ;;
      *) cat "$FAKE/pulls" ;;
    esac ;;
  "GET repos/{owner}/{repo}/actions/runs/"*) rid=${url##*/}; awk -F'\t' -v r="$rid" '$1 == r { print $2 }' "$FAKE/runs" 2>/dev/null ;;
  "POST repos/{owner}/{repo}/issues/"[0-9]*"/comments") n=$(( $(wc -l < "$FAKE/comments") + 901 )); fl=$(printf '%s' "$body" | head -n 1); rn=$(printf '%s\n' "$body" | sed -n 's/^Run: //p' | head -n 1); printf '%s\t%s\t%s\t%s\n' "$n" "$(date +%s)" "$fl" "$rn" >> "$FAKE/comments"; echo "$n" ;;
  "PATCH repos/{owner}/{repo}/issues/comments/"*) id=${url##*/}; fl=$(printf '%s' "$body" | head -n 1); awk -F'\t' -v OFS='\t' -v id="$id" -v b="$fl" '$1 == id { $3 = b } { print }' "$FAKE/comments" > "$FAKE/c.new"; mv "$FAKE/c.new" "$FAKE/comments" ;;
  "PUT repos/{owner}/{repo}/issues/"[0-9]*"/labels") cat > "$FAKE/put-labels" ;;
esac
