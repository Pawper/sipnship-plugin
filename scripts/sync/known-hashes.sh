#!/bin/sh
# Write templates/KNOWN.txt: one "PATH HASH" line for every released
# version of every plugin-owned file, from this repository's history (the
# plugin's own history came along when it moved here, under templates/;
# since then it is under plugin/templates/). The template sync calls a
# project's file the plugin's only when its content matches one of these,
# so a project's own file of the same name is never replaced.
#
# Two forms, both run from the repository root:
#   sh plugin/scripts/sync/known-hashes.sh FROM..HEAD
#     The committed list plus the versions the range added: each owned
#     file at each commit in the range that changed it (a merge counts,
#     against either parent), and the working-tree version. Seconds, not
#     minutes; the queue runs it after a merge that changes a template.
#     Over a range whose start the committed list already covered, the
#     output is byte-identical to the full rebuild.
#   sh plugin/scripts/sync/known-hashes.sh --all > plugin/templates/KNOWN.txt
#     The full rebuild from all of history, for releases.
# The plugin's tests fail when a current template is missing from it.
set -e
here=$(dirname "$0")
. "$here/sync-lib.sh"
. "$here/known-lib.sh"
[ -f "$here/../../templates/scripts/ci/git-bounded-lib.sh" ] && . "$here/../../templates/scripts/ci/git-bounded-lib.sh"
type git_bounded >/dev/null 2>&1 || git_bounded() { gb_s=$1; shift; if command -v timeout >/dev/null 2>&1; then timeout -k 5 "$gb_s" git "$@"; else git "$@"; fi; }
tmp=$(mktemp "${TMPDIR:-/tmp}/sipnship.XXXXXX")
# A git ended before it answered stops the rebuild with nothing printed: a list
# made from part of the history would make the sync call a plugin file a project's own.
fail() { echo "known-hashes: $1 did not finish in time; nothing was written." >&2; : > "$tmp.failed"; exit 1; }
owned=$(cat plugin/templates/OWNED.txt)
# Files the templates no longer carry, whose released versions the sync
# must still know so it removes an unedited copy: the hosted Runner watch,
# which failed at every schedule in a private repository whose hosted
# minutes are used up.
retired=".github/workflows/runner-watch.yml"
case "$1" in
  --all)
    {
      for p in $(owned_paths "$owned") $retired; do
        for old in "templates/$p" "plugin/templates/$p"; do
          revs=$(git_bounded "${KNOWN_HASHES_BOUND:-300}" log --all --full-history --format=%H -- "$old") || fail "reading the history of $old"
          for rev in $revs; do
            t=$(git_bounded 30 show "$rev:$old" 2>/dev/null) || continue
            printf '%s %s\n' "$p" "$(norm_hash "$t")"
          done
        done
        if [ -f "plugin/templates/$p" ]; then printf '%s %s\n' "$p" "$(norm_hash "$(cat "plugin/templates/$p")")"; fi
      done
    } | sort -u > "$tmp"
    ;;
  *..*)
    paths=$(owned_paths "$owned"; for r in $retired; do echo "$r"; done)
    {
      tr -d '\r' < plugin/templates/KNOWN.txt 2>/dev/null || true
      # KNOWN_HASHES_ONLY, when set, is the template paths (under plugin/templates/, one a line) to read: the quick
      # checks pass the ones the change touched, so the history of the others is not walked (#3905). The output then
      # holds the committed list and those paths only.
      specs=plugin/templates/
      if [ -n "${KNOWN_HASHES_ONLY:-}" ]; then specs=$(printf '%s\n' "$KNOWN_HASHES_ONLY" | sed '/^$/d; s#^#plugin/templates/#' | tr '\n' ' '); fi
      revs=$(git_bounded "${KNOWN_HASHES_BOUND:-120}" rev-list --full-history "$1" -- $specs) || fail "reading the range $1"
      # One git call names every version the range added, as a path and its
      # blob. A batch's range names the same version at many commits, and most
      # are in the committed list already: a blob id that is a line of it is its
      # own normalised hash (the same content), so only the rest are read. Reading
      # each version at each commit took over 3 minutes of one batch (#6119).
      raw=$(printf '%s\n' "$revs" | sed '/^$/d' | git_bounded "${KNOWN_HASHES_BOUND:-120}" diff-tree --stdin -m -r --root --no-commit-id --no-renames -- $specs) || fail "reading the files of the range $1"
      printf '%s\n' "$raw" | OWN="$paths" awk -v list=plugin/templates/KNOWN.txt '
        BEGIN {
          n = split(ENVIRON["OWN"], a, /[ \r\n]+/); for (i = 1; i <= n; i++) own[a[i]] = 1
          while ((getline l < list) > 0) { sub(/\r$/, "", l); known[l] = 1 }
        }
        /^:/ {
          tab = index($0, "\t"); p = substr($0, tab + 1); sub(/^plugin\/templates\//, "", p)
          split(substr($0, 1, tab - 1), f, " ")
          if (f[4] ~ /^0+$/ || !(p in own) || ((p " " f[4]) in known) || seen[p " " f[4]]++) next
          print p " " f[4]
        }' | while read -r p blob; do
        t=$(git_bounded 30 cat-file blob "$blob" 2>/dev/null) || continue
        printf '%s %s\n' "$p" "$(norm_hash "$t")"
      done
      # The working-tree version of each owned file the range or the
      # working tree changed; every other one is in the committed list.
      for f in $( { git_bounded 60 diff --name-only "${1%%..*}" -- $specs; git ls-files --others --exclude-standard -- $specs; } | sort -u); do
        p=${f#plugin/templates/}
        printf '%s\n' "$paths" | grep -qxF "$p" || continue
        if [ -f "$f" ]; then printf '%s %s\n' "$p" "$(norm_hash "$(cat "$f")")"; fi
      done
    } | sort -u > "$tmp"
    ;;
  *)
    rm -f "$tmp"
    echo "usage: known-hashes.sh --all | FROM..HEAD" >&2
    exit 2
    ;;
esac
[ ! -e "$tmp.failed" ] || { rm -f "$tmp" "$tmp.failed"; exit 1; }
cat "$tmp"; rm -f "$tmp"
