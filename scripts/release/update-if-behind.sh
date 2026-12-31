#!/bin/sh
# First thing in a timed round and in a wake: bring the installed copy up to
# the newest published version when it is behind, by script, with no model
# deciding what kind of session this is. Prints one line and exits 0
# whatever happens, so a round is never stopped by it:
#   plugin: moved from 0.43.50 to 0.43.54
#   plugin: current at 0.43.54
#   plugin: current at 0.43.123, the newest the marketplace has; 0.43.180 is released but not published yet, so it cannot be updated
#   plugin: could not update from 0.43.50 to 0.43.54 (why)
#   plugin: not checked (why)
# The new scripts apply from the next start; a wake check whose own copy moved ends and leaves it to the next look.
#
#   sh plugin/scripts/release/update-if-behind.sh
#
# SIPNSHIP_PUBLISHED names the published version instead of asking GitHub
# (the suite's stand-in); UPDATE_INSTALLED names another update script;
# SIPNSHIP_RELEASED names the newest release cut from source instead of asking GitHub.
here=$(cd "$(dirname "$0")" && pwd)
plugin=$(cd "$here/../.." && pwd)
name=$(sed -n 's/^[[:space:]]*"name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$plugin/.claude-plugin/plugin.json" | head -n 1)
market=${SIPNSHIP_MARKETPLACE:-$name}
list=${SIPNSHIP_PLUGIN_LIST:-$HOME/.claude/plugins/installed_plugins.json}
. "$plugin/hooks/scripts/session-brief-versions.sh"
have=$(plugin_copies_read "$list" "$name@$market" | sed -n 's/^user=\([^ ]*\).*/\1/p')
if [ -z "$have" ]; then echo "plugin: not checked (no installed copy is listed in $list)"; exit 0; fi
pub=${SIPNSHIP_PUBLISHED:-}; rel=${SIPNSHIP_RELEASED:-}
# A look every few minutes asks GitHub for the two tag lists, which are read page by page and so are never answered as
# unchanged. The answer of the last ten minutes (UPDATE_CHECK_SECONDS) is used instead, while it says the copy is current;
# one that says it is behind is always read afresh before anything is updated (#5543).
kept="${SIPNSHIP_HOME:-$HOME/.sipnship}/published-versions"; now_s=$(date +%s); fresh=no
if [ -z "$pub" ] && [ -f "$kept" ]; then
  k_at=$(cut -f1 "$kept" 2>/dev/null | head -n 1); k_pub=$(cut -f2 "$kept" 2>/dev/null | head -n 1); k_rel=$(cut -f3 "$kept" 2>/dev/null | head -n 1)
  case "$k_at" in ''|*[!0-9]*) ;; *)
    if [ $(( now_s - k_at )) -ge 0 ] && [ $(( now_s - k_at )) -lt "${UPDATE_CHECK_SECONDS:-600}" ] && [ -n "$k_pub" ] && [ "$(ver_lt "$have" "$k_pub")" != yes ]; then pub=$k_pub; rel=$k_rel; fresh=yes; fi ;;
  esac
fi
if [ -z "$pub" ]; then
  # --paginate: GitHub's tags list is not sorted by version, only by the git ref's own order, so one
  # page of 30 can land entirely on tags lower than the true newest when enough exist (#3308); every
  # page is fetched and the newest is picked by sorting all of them, not just the first page's worth.
  pub=$(gh api --paginate "repos/Pawper/sipnship-plugin/tags?per_page=100" --jq '.[].name' 2>/dev/null | tr -d '\r' | sed 's/^plugin-//; s/^v//' | awk -F. 'NF == 3 && $1 ~ /^[0-9]+$/ && $2 ~ /^[0-9]+$/ && $3 ~ /^[0-9]+$/' | sort -t. -k1,1n -k2,2n -k3,3n | tail -n 1)
fi
if [ -z "$pub" ]; then echo "plugin: not checked (the newest published version could not be read)"; exit 0; fi
if [ "$(ver_lt "$have" "$pub")" != yes ]; then
  # Current against the marketplace is not current against the releases when publishing has stalled: say so.
  if [ -z "$rel" ] && [ -z "${SIPNSHIP_PUBLISHED:-}" ] && [ "$fresh" = no ]; then
    # Same reason as the pub lookup above (#3308): the whole tag list, not one page of it.
    rel=$(gh api --paginate "repos/Pawper/sipnship/tags?per_page=100" --jq '.[].name' 2>/dev/null | tr -d '\r' | sed -n 's/^plugin-v//p' | awk -F. 'NF == 3 && $1 ~ /^[0-9]+$/ && $2 ~ /^[0-9]+$/ && $3 ~ /^[0-9]+$/' | sort -t. -k1,1n -k2,2n -k3,3n | tail -n 1)
  fi
  if [ "$fresh" = no ] && [ -z "${SIPNSHIP_PUBLISHED:-}" ] && [ -z "${SIPNSHIP_RELEASED:-}" ] && mkdir -p "$(dirname "$kept")" 2>/dev/null; then printf '%s\t%s\t%s\n' "$now_s" "$pub" "$rel" > "$kept" 2>/dev/null; fi
  if [ -n "$rel" ] && [ "$(ver_lt "$pub" "$rel")" = yes ]; then
    echo "plugin: current at $have, the newest the marketplace has; $rel is released but not published yet, so it cannot be updated"
  else
    echo "plugin: current at $have"
  fi
  exit 0
fi
upd=${UPDATE_INSTALLED:-$here/update-installed.sh}
rc=0
if command -v timeout >/dev/null 2>&1; then out=$(timeout -k 5 180 sh "$upd" 2>&1) || rc=$?; else out=$(sh "$upd" 2>&1) || rc=$?; fi
now=$(plugin_copies_read "$list" "$name@$market" | sed -n 's/^user=\([^ ]*\).*/\1/p')
if [ "$rc" = 0 ] && [ -n "$now" ] && [ "$now" != "$have" ]; then echo "plugin: moved from $have to $now"; exit 0; fi
why=$(printf '%s\n' "$out" | tail -n 1 | tr -d '\r')
if [ "$rc" = 0 ]; then why="the update ran but the installed copy stayed at $have"; fi
echo "plugin: could not update from $have to $pub (${why:-no reason given})"
exit 0
