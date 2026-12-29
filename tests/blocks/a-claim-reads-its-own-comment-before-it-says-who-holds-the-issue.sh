section 'a claim reads its own comment before it says who holds the issue (drive, #4861)'
# Maya's rooftop-garden app: a release for her plugin was opened as an issue, and every look's claim on it stood down with
# "another starter claimed it first" though nobody else was on it: the list read right after the post did not hold the
# claim yet, so nobody seemed to hold the issue. A claim now reads until its own comment is listed; one that never is
# gives itself back and says so, and a claim that really lost says who holds the issue.
ro_dir=$(mktemp -d); mkdir -p "$ro_dir/bin"
cat > "$ro_dir/bin/gh" <<'GHEOF'
#!/bin/sh
# A stand-in for gh api: comments live in $FAKE/comments (ID, epoch, first line, run). While $FAKE/hide holds a number above
# 0, each read of the list leaves out the newest comment and counts down (a list that has not caught up with the post yet).
# A file $FAKE/rival makes a post bring an older claim of another starter with it, one the first look did not see.
[ "$1" = auth ] && exit 0
shift; method=GET; body=; url=
while [ $# -gt 0 ]; do case "$1" in -X) method=$2; shift ;; -f) body=${2#body=}; shift ;; -F) case "$2" in body=@*) body=$(cat "${2#body=@}") ;; esac; shift ;; --jq) shift ;; repos/*) url=$1 ;; esac; shift; done
case "$method $url" in
  "GET repos/{owner}/{repo}/issues/"[0-9]*"/comments"*)
    h=$(cat "$FAKE/hide" 2>/dev/null); h=${h:-0}
    if [ "$h" -gt 0 ]; then echo "$((h - 1))" > "$FAKE/hide"; echo x >> "$FAKE/reads"; sed '$d' "$FAKE/comments"; else echo x >> "$FAKE/reads"; cat "$FAKE/comments"; fi ;;
  "GET repos/{owner}/{repo}/issues/"[0-9]*) echo open ;;
  "GET repos/{owner}/{repo}/pulls"*) : ;;
  "POST repos/{owner}/{repo}/issues/"[0-9]*"/comments")
    [ ! -f "$FAKE/rival" ] || printf '900\t%s\tClaim: rival-1\t\n' "$(date +%s)" >> "$FAKE/comments"
    n=$(( $(wc -l < "$FAKE/comments") + 901 )); fl=$(printf '%s' "$body" | head -n 1)
    printf '%s\t%s\t%s\t\n' "$n" "$(date +%s)" "$fl" >> "$FAKE/comments"; echo "$n" ;;
  "PATCH repos/{owner}/{repo}/issues/comments/"*) id=${url##*/}; fl=$(printf '%s' "$body" | head -n 1); printf '%s\n' "$body" > "$FAKE/last-patch"
    awk -F'\t' -v OFS='\t' -v id="$id" -v b="$fl" '$1 == id { $3 = b } { print }' "$FAKE/comments" > "$FAKE/c.new"; mv "$FAKE/c.new" "$FAKE/comments" ;;
esac
GHEOF
chmod +x "$ro_dir/bin/gh"
ro_reset() { : > "$ro_dir/comments"; : > "$ro_dir/reads"; rm -f "$ro_dir/hide" "$ro_dir/rival" "$ro_dir/last-patch"; }
ro_claim() { (cd "$ro_dir" && FAKE="$ro_dir" CLAIM_SEE_SECONDS=0 PATH="$ro_dir/bin:$PATH" sh "$root/scripts/drive/claim.sh" "$@" 2>&1); }
ro_reset
eq "a claim on a free issue is made, as before" "claimed drive-1" "$(ro_claim 217 claim drive-1)"
ro_reset; echo 2 > "$ro_dir/hide"
eq "a list that has not caught up with the claim is read again, and the claim stands" "claimed drive-1" "$(ro_claim 217 claim drive-1)"
eq "and the issue is held by it afterwards" "taken: another starter claimed it (drive-1)" "$(ro_claim 217 claim wake-2)"
ro_reset; echo 99 > "$ro_dir/hide"
eq "a claim the list never shows is not confirmed, and says why in plain words" "taken: the claim could not be confirmed (it was not listed after 6 reads)" "$(ro_claim 217 claim drive-1)"
eq "it gave itself back, so the next starter is not turned away by it" "claimed drive-9" "$(echo 0 > "$ro_dir/hide"; ro_claim 217 claim drive-9)"
eq "the given-back claim says it could not be confirmed" "Claim released: drive-1" "$(sed -n '1p' "$ro_dir/comments" | cut -f3)"
ro_reset; echo 3 > "$ro_dir/hide"; ro_claim 217 claim drive-1 >/dev/null
eq "a claim that is shown late takes no more reads than it needs" "4" "$(grep -c x "$ro_dir/reads")"
ro_reset; : > "$ro_dir/rival"
eq "a claim that really lost to an older one names who holds the issue" "taken: another starter claimed it first (rival-1)" "$(ro_claim 217 claim drive-1)"
eq "and the edit of its own comment says who" "Held by: rival-1" "$(sed -n '3p' "$ro_dir/last-patch")"
ro_reset
eq "a claim that is shown at once is read once after the post, not six times" "claimed drive-1 2" "$(ro_claim 217 claim drive-1) $(grep -c x "$ro_dir/reads")"
ro_reset
eq "no live claim: nobody holds the issue, and the look says nothing" "" "$(ro_claim 217 holder)"
printf '901\t%s\tClaim: old-1\t\n' "$(( $(date +%s) - 3600 ))" > "$ro_dir/comments"
eq "a live claim is named with how long it has held the issue" "old-1 3600" "$(ro_claim 217 holder | awk -F'\t' '{ print $1, ($2 >= 3600 && $2 < 3700) ? 3600 : $2 }')"
printf '901\t%s\tClaim: old-1\t\n902\t%s\tClaim released: old-1\t\n' "$(( $(date +%s) - 3600 ))" "$(( $(date +%s) - 60 ))" > "$ro_dir/comments"
eq "a claim given back holds nothing" "" "$(ro_claim 217 holder)"
unset -f ro_claim ro_reset

# A unit of several issues is claimed as a whole (#5311): two starters once took two of four each.
un_dir=$(mktemp -d); mkdir -p "$un_dir/bin"
cat > "$un_dir/bin/gh" <<'GHEOF'
#!/bin/sh
# A stand-in for gh api that keeps each issue's comments apart, in $FAKE/c-N (ID, epoch, first line, run).
[ "$1" = auth ] && exit 0
shift; method=GET; body=; url=
while [ $# -gt 0 ]; do case "$1" in -X) method=$2; shift ;; -f) body=${2#body=}; shift ;; -F) case "$2" in body=@*) body=$(cat "${2#body=@}") ;; esac; shift ;; --jq) shift ;; repos/*) url=$1 ;; esac; shift; done
n=${url#*/issues/}; n=${n%%/*}
case "$method $url" in
  "GET repos/{owner}/{repo}/issues/"[0-9]*"/comments"*) cat "$FAKE/c-$n" 2>/dev/null || : ;;
  "GET repos/{owner}/{repo}/issues/"[0-9]*) echo open ;;
  "POST repos/{owner}/{repo}/issues/"[0-9]*"/comments")
    id=$(( $(cat "$FAKE"/c-* 2>/dev/null | wc -l) + 901 ))
    printf '%s\t%s\t%s\t\n' "$id" "$(date +%s)" "$(printf '%s' "$body" | head -n 1)" >> "$FAKE/c-$n"; echo "$id" ;;
  "PATCH repos/{owner}/{repo}/issues/comments/"*) id=${url##*/}; fl=$(printf '%s' "$body" | head -n 1)
    for f in "$FAKE"/c-*; do awk -F'\t' -v OFS='\t' -v id="$id" -v b="$fl" '$1 == id { $3 = b } { print }' "$f" > "$FAKE/new"; mv "$FAKE/new" "$f"; done ;;
esac
GHEOF
chmod +x "$un_dir/bin/gh"
un_claim() { (cd "$un_dir" && FAKE="$un_dir" CLAIM_SEE_SECONDS=0 PATH="$un_dir/bin:$PATH" sh "$root/scripts/drive/claim.sh" "$@" 2>/dev/null); }
eq "a unit free of claims is claimed whole, under one token" "claimed drive-1|Claim: drive-1|Claim: drive-1" "$(un_claim 218,217 claim drive-1)|$(cut -f3 "$un_dir/c-217")|$(cut -f3 "$un_dir/c-218")"
eq "its lowest number is claimed first, whatever order it is named in" "901" "$(cut -f1 "$un_dir/c-217")"
eq "the agent's check of the whole unit passes with its own token" "free" "$(un_claim 217,218 check drive-1)"
eq "a second starter is refused at the first issue and holds nothing" "taken: #217: another starter claimed it (drive-1)|1" "$(un_claim 217,218 claim wake-2)|$(wc -l < "$un_dir/c-218" | tr -d ' ')"
rm -f "$un_dir"/c-*
un_claim 218 claim other-9 >/dev/null
eq "one issue of the unit already taken: nothing of the unit is claimed, and the line names it" "taken: #218: another starter claimed it (other-9)" "$(un_claim 217,218 claim drive-3)"
eq "the claim it had got is given back" "Claim released: drive-3" "$(cut -f3 "$un_dir/c-217")"
eq "so the next starter can take that issue" "claimed drive-4" "$(un_claim 217 claim drive-4)"
un_claim 219,220 claim drive-5 >/dev/null
eq "a release of the unit ends each claim" "#219: released drive-5
#220: released drive-5" "$(un_claim 219,220 release drive-5)"
rm -rf "$un_dir"
unset -f un_claim
