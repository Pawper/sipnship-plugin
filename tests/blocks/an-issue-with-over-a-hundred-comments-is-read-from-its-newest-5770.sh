section 'an issue with over a hundred comments is read from its newest end, not its oldest (#5770)'
. "$root/scripts/drive/comments-page-lib.sh"
# A stand-in for gh as GitHub answers it: an issue's comments come oldest first, whatever sort and direction ask, a page at a time.
nc_dir=$(mktemp -d)
cat > "$nc_dir/gh" <<'GH'
#!/bin/sh
shift; url=
while [ $# -gt 0 ]; do case "$1" in --jq) shift ;; repos/*) url=$1 ;; esac; shift; done
case "$url" in
  *"/comments?"*)
    q=${url#*\?}; pp=100; pg=1
    for kv in $(printf '%s' "$q" | tr '&' ' '); do case "$kv" in per_page=*) pp=${kv#per_page=} ;; page=*) pg=${kv#page=} ;; esac; done
    from=$(( (pg - 1) * pp + 1 )); to=$(( pg * pp )); [ "$to" -le "$NC_COUNT" ] || to=$NC_COUNT
    seq "$from" "$to" ;;
  *"/issues/"*) echo "$NC_COUNT" ;;
esac
GH
chmod +x "$nc_dir/gh"
nc_newest() { # the comment numbers a reader gets for an issue of $1 comments, and the newest of them
  ( NC_COUNT=$1; export NC_COUNT; PATH="$nc_dir:$PATH"; q=$(comments_page 900); sh "$nc_dir/gh" api "repos/{owner}/{repo}/issues/900/comments?$q" | tail -n 1 | tr '\n' ' '; printf '%s' "$q" ) }
eq "a short issue is read whole, as before" "40 per_page=100&page=1" "$(nc_newest 40)"
eq "an issue of exactly a hundred is one page" "100 per_page=100&page=1" "$(nc_newest 100)"
eq "an issue of 1,766 comments gives its newest one, not its oldest" "1766" "$(nc_newest 1766 | cut -d' ' -f1)"
for nc_n in 101 150 199 250 1766; do
  eq "$nc_n comments: the page ends at the newest and holds at least fifty" "yes" "$( ( NC_COUNT=$nc_n; export NC_COUNT; PATH="$nc_dir:$PATH"; q=$(comments_page 900); rows=$(sh "$nc_dir/gh" api "repos/{owner}/{repo}/issues/900/comments?$q" | wc -l); last=$(sh "$nc_dir/gh" api "repos/{owner}/{repo}/issues/900/comments?$q" | tail -n 1); [ "$last" = "$nc_n" ] && [ "$rows" -ge 50 ] && echo yes || echo "no $last $rows") )"
done
eq "a count that cannot be read falls back to the first page of a hundred" "per_page=100&page=1" "$( (PATH="$nc_dir:$PATH"; NC_COUNT=; export NC_COUNT; comments_page 900) )"
eq "every reader of one issue's comments takes its page from the count, never asks for the newest first" "0" "$(cd "$root/scripts/drive" && grep -c 'comments?per_page=100\(&\|"\)' claim.sh claim-stale.sh idle-lib.sh pr-read-lib.sh fix-owed.sh started-check.sh plan-leftovers-lib.sh | awk -F: '{ s += $2 } END { print s }')"
rm -rf "$nc_dir"
