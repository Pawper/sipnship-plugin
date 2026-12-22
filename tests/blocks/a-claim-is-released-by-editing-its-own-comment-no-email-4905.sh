section 'a claim is released by editing its own comment, so the builder gets no email (drive, #4905)'
# The service path of a post builds its request with node, so this block is only tried where node is.
# Maya's rooftop-garden app: a release for her plugin stayed unopened because each look's claim, posted through the service,
# was never listed by the next read. The look keeps each answer it reads and drops one only when a write goes through
# its own gh; a post made with curl never did, so the read after the post was the answer kept from before it. The
# stand-in below keeps answers the way the real gh's response cache does (by the request, in the folder it is given).
lc_dir=$(mktemp -d); mkdir -p "$lc_dir/bin" "$lc_dir/repo/scripts/ci" "$lc_dir/real"
cat > "$lc_dir/repo/scripts/ci/service-auth.sh" <<'AUTHEOF'
service_sign_in() { sv_token=t; sv_id=77; return 0; }
AUTHEOF
cat > "$lc_dir/real/gh" <<'GHEOF'
#!/bin/sh
# The real gh as far as the look can tell: with --cache, an answer already kept under XDG_CACHE_HOME for the same
# request is printed again and nothing is asked of GitHub.
[ "$1" = auth ] && exit 0
args="$*"; cached=no; case "$args" in *--cache*) cached=yes ;; esac
key=$(printf '%s' "$args" | sed 's/ --cache [0-9a-z]*$//' | cksum | cut -d' ' -f1)
if [ "$cached" = yes ] && [ -f "$XDG_CACHE_HOME/gh-$key" ]; then cat "$XDG_CACHE_HOME/gh-$key"; exit 0; fi
shift; method=GET; url=; body=
while [ $# -gt 0 ]; do case "$1" in -X) method=$2; shift ;; -f) body=${2#body=}; shift ;; -F) case "$2" in body=@*) body=$(cat "${2#body=@}") ;; esac; shift ;; --jq|--cache) shift ;; repos/*) url=$1 ;; esac; shift; done
out=
case "$method $url" in
  "GET repos/{owner}/{repo}/issues/"[0-9]*"/comments"*) echo x >> "$FAKE/reads"; out=$(cat "$FAKE/comments") ;;
  "GET repos/{owner}/{repo}/issues/"[0-9]*) out=open ;;
  "GET repos/{owner}/{repo}/pulls"*) : ;;
  "PATCH repos/{owner}/{repo}/issues/comments/"*) id=${url##*/}; fl=$(printf '%s' "$body" | head -n 1)
    awk -F'\t' -v OFS='\t' -v id="$id" -v b="$fl" '$1 == id { $3 = b } { print }' "$FAKE/comments" > "$FAKE/c.new"; mv "$FAKE/c.new" "$FAKE/comments" ;;
esac
[ -z "$out" ] || printf '%s\n' "$out"
if [ "$cached" = yes ]; then mkdir -p "$XDG_CACHE_HOME"; printf "%s" "$out" > "$XDG_CACHE_HOME/gh-$key"; fi
GHEOF
cat > "$lc_dir/bin/curl" <<'CURLEOF'
#!/bin/sh
# The service: a claim posted to it is on the issue at once, as GitHub's own list holds it.
data=; url=; method=GET
while [ $# -gt 0 ]; do case "$1" in -X) method=$2; shift ;; --data) data=$2; shift ;; http*) url=$1 ;; esac; shift; done
case "$method $url" in
  *"POST "*"/claim-comment") n=$(( $(wc -l < "$FAKE/comments") + 901 ))
    fl=$(printf '%s' "$data" | sed 's/.*"body":"//; s/\\n.*//; s/".*//')
    printf '%s\t%s\t%s\t\n' "$n" "$(date +%s)" "$fl" >> "$FAKE/comments"; printf '{"id":%s}\n201' "$n" ;;
  *"PATCH "*"/claim-comment/"*) id=${url##*/}; fl=$(printf '%s' "$data" | sed 's/.*"body":"//; s/\\n.*//; s/".*//')
    awk -F'\t' -v OFS='\t' -v id="$id" -v b="$fl" '$1 == id { $3 = b } { print }' "$FAKE/comments" > "$FAKE/c.new"; mv "$FAKE/c.new" "$FAKE/comments"; printf '200' ;;
  # Like the real service, it keeps no claim of its own here and says so (#5496).
  *"GET "*"/claim-lines/"*) printf '\n404' ;;
esac
CURLEOF
chmod +x "$lc_dir/real/gh" "$lc_dir/bin/curl"
# A look's own cache, begun the way the wake check begins it.
lc_look() { (
  cd "$lc_dir/repo" || exit 1
  FAKE="$lc_dir"; export FAKE; PATH="$lc_dir/bin:$lc_dir/real:$PATH"
  SIPNSHIP_HOME="$lc_dir/home"; export SIPNSHIP_HOME
  . "$root/scripts/drive/look-cache-lib.sh"
  look_cache_begin "$root/scripts/drive" || exit 1
  [ -d "${SIPNSHIP_LOOK_CACHE:-}" ] || { echo "no look cache"; exit 1; }
  CLAIM_SEE_SECONDS=0; export CLAIM_SEE_SECONDS
  "$@" 2>&1
  look_cache_end ) }
lc_reset() { : > "$lc_dir/comments"; : > "$lc_dir/reads"; rm -rf "$lc_dir/home"; }
lc_reset
lc_look sh "$root/scripts/drive/claim.sh" 217 claim drive-1 >/dev/null
eq "an agent that finishes releases its claim and adds no comment" "released drive-1|1" "$(lc_look sh "$root/scripts/drive/claim.sh" 217 release drive-1 | tail -n 1)|$(wc -l < "$lc_dir/comments" | tr -d ' ')"
eq "the claim's own comment now reads as released" "Claim released: drive-1" "$(cut -f3 "$lc_dir/comments")"
# A claim that is not listed cannot be edited: the release is left as a new note, as before.
lc_reset
eq "with no claim listed, the release is still said, as a note" "released drive-9" "$(lc_look sh "$root/scripts/drive/claim.sh" 217 release drive-9 | tail -n 1)"
# Two looks racing: the one that lost edits its own claim, and the winner's release leaves the loser's comment as it was.
lc_reset
lc_look sh "$root/scripts/drive/claim.sh" 217 claim drive-1 >/dev/null
lc_look sh "$root/scripts/drive/claim.sh" 217 claim wake-2 >/dev/null
lc_look sh "$root/scripts/drive/claim.sh" 217 release drive-1 >/dev/null
eq "a second claim is refused while the first holds, and the issue is free after the edit-release, with no comment added" "1|claimed wake-3" "$(wc -l < "$lc_dir/comments" | tr -d ' ')|$(lc_look sh "$root/scripts/drive/claim.sh" 217 claim wake-3 | tail -n 1)"
rm -rf "$lc_dir"
unset -f lc_look lc_reset
