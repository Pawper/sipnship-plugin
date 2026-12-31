#!/bin/sh
# Bump the plugin to a new version in one step.
#
#   sh plugin/scripts/release/bump.sh X.Y.Z [--all] [--no-known] [--fix]
#
# Sets VERSION in .claude-plugin/plugin.json, package.json and every
# occurrence on the version badge line of README.md (the alt text and the
# badge URL), then refreshes templates/KNOWN.txt with
# scripts/sync/known-hashes.sh: the committed list plus the versions since
# it was last written (seconds), or with --all the full rebuild from
# history (minutes). It finds the
# repository root from its own location, so it works from any directory.
# Running it twice with the same version changes nothing the second time.
#
# Nobody tags the release. When the merge queue lands the pull request that
# carries the bump, it pushes the tag plugin-v<version> on that merge
# commit (tag_releases in scripts/ci/queue/deploy.sh), and the release
# workflow on that tag publishes the plugin.
#
# --no-known  skip regenerating KNOWN.txt (the tests use this).
# --fix       mark this release as a fix for something broken: connected
#             projects take it without waiting (specs/048-keeps-current). It
#             is marked by itself when a plugin commit since the last version
#             change says "Release-fix: yes" on a line of its own.
set -e

version=
known=yes
all=no
fix=no
for a in "$@"; do
  case "$a" in
    --no-known) known=no ;;
    --all) all=yes ;;
    --fix) fix=yes ;;
    *) version=$a ;;
  esac
done
bad() { echo "not a version: $version (expected X.Y.Z)" >&2; exit 2; }
case "$version" in
  "" | *[!0-9.]* | .* | *..* | *.) bad ;;
esac
[ "$(printf '%s' "$version" | tr -cd . | wc -c | tr -d ' ')" = 2 ] || bad

plugin=$(cd "$(dirname "$0")/../.." && pwd)
repo=$(cd "$plugin/.." && pwd)

# swap FILE SED-EXPRESSION: rewrite only when the result differs.
swap() {
  sed -e "$2" "$1" > "$1.new"
  if cmp -s "$1" "$1.new"; then rm -f "$1.new"; else cat "$1.new" > "$1"; rm -f "$1.new"; fi
}

# The commits this release carries, read before the version is written.
since=$(cd "$repo" && git log -1 --format=%H -G'"version"' -- plugin/.claude-plugin/plugin.json 2>/dev/null || true)
if [ -n "$since" ] && (cd "$repo" && git log --format=%B "$since..HEAD" -- plugin/ 2>/dev/null) | tr -d '\r' | grep -qiE '^Release-fix: *yes *$'; then fix=yes; fi
[ "$fix" != yes ] || printf '%s\n' "$version" > "$plugin/.claude-plugin/last-fix.txt"

swap "$plugin/.claude-plugin/plugin.json" '/^  "version":/s/"version": *"[^"]*"/"version": "'"$version"'"/'
swap "$plugin/package.json" '/^  "version":/s/"version": *"[^"]*"/"version": "'"$version"'"/'
swap "$plugin/README.md" '/img\.shields\.io\/badge\/version-/{s/alt="Version [^"]*"/alt="Version '"$version"'"/;s/badge\/version-[0-9][0-9.]*-/badge\/version-'"$version"'-/;}'

if [ "$known" = yes ]; then
  # The committed list plus what came since the commit that last wrote it:
  # seconds. The full rebuild from all of history (minutes) only with
  # --all, or when no list is committed yet.
  from=$(cd "$repo" && git log -1 --format=%H -- plugin/templates/KNOWN.txt 2>/dev/null || true)
  if [ "$all" = yes ] || [ -z "$from" ]; then
    echo "Regenerating templates/KNOWN.txt from all of history; this takes a few minutes."
    range=--all
  else
    echo "Refreshing templates/KNOWN.txt with the template versions since it was last written."
    range="$from..HEAD"
  fi
  (cd "$repo" && sh plugin/scripts/sync/known-hashes.sh "$range" > plugin/templates/KNOWN.txt.new && cat plugin/templates/KNOWN.txt.new > plugin/templates/KNOWN.txt && rm -f plugin/templates/KNOWN.txt.new)
fi

echo "Version is $version. Two commands are left:"
echo "  1. the suite:   the release pull request runs it whole in CI, so do not run it whole here (two runs side by side slow both); run the block near the files you changed with (cd plugin && sh tests/run.sh --block NAME), then read the checks"
echo "  2. the release: open the pull request; when the queue lands it, it tags plugin-v$version and the release workflow publishes"
