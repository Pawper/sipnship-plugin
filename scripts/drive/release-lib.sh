#!/bin/sh
# The plugin release the plan proposes, read from the remote's main and
# checked against work already underway. Sourced by plan.sh after drive-lib.sh.

# checkout_level_with_main is also run from wake-check.sh, before drive-lib.sh
# is ever sourced (#3315), so this file binds its own git reads rather than
# counting on gitb (drive-lib.sh) already being defined.
type gitb >/dev/null 2>&1 || gitb() { if command -v timeout >/dev/null 2>&1; then timeout -k 5 "${GIT_BOUND_SECONDS:-120}" git "$@"; else git "$@"; fi; }

# own_plugin_checkout
# "yes" when the current directory holds the plugin's own source (a project
# that develops the plugin in its own folder, this one included) rather than
# only consuming a published copy installed elsewhere: a
# plugin/.claude-plugin/plugin.json file relative to it. "no" otherwise.
own_plugin_checkout() {
  if [ -f plugin/.claude-plugin/plugin.json ]; then echo yes; else echo no; fi
}

# release_prepare_script DEFAULT
# Which release/prepare.sh script the drive runs (#3315): the current
# checkout's own copy (plugin/scripts/release/prepare.sh, from the project
# root) when this project holds the plugin's own source, so a fix that
# lands in the release step can mend it at once rather than wait on a
# release of its own, which the step itself would then be needed to
# prepare — it could never mend itself. DEFAULT (the installed copy's own
# path) for every other project, which only ever consumes the plugin and
# never develops or releases it; that project is untouched.
release_prepare_script() {
  if [ "$(own_plugin_checkout)" = yes ]; then printf '%s\n' "$(pwd)/plugin/scripts/release/prepare.sh"
  else printf '%s\n' "$1"
  fi
}

# checkout_behind_main
# How many commits the current checkout's HEAD sits behind the remote's
# main, after a quiet, bounded fetch; empty when it cannot be read (no
# remote, no network) or when it is already level. Read-only.
type gitb >/dev/null 2>&1 || gitb() { if command -v timeout >/dev/null 2>&1; then timeout -k 5 "${GIT_BOUND_SECONDS:-120}" git "$@"; else git "$@"; fi; }
checkout_behind_main() {
  git remote get-url origin >/dev/null 2>&1 || return 0
  if command -v timeout >/dev/null 2>&1; then timeout -k 5 30 git fetch -q origin main >/dev/null 2>&1 || true
  else git fetch -q origin main >/dev/null 2>&1 || true
  fi
  git rev-parse --verify -q origin/main >/dev/null 2>&1 || return 0
  cb_n=$(gitb rev-list --count HEAD..origin/main 2>/dev/null)
  case "$cb_n" in ''|0|*[!0-9]*) return 0 ;; esac
  printf '%s\n' "$cb_n"
}

# checkout_level_with_main
# Brings the current checkout's HEAD level with the remote's main by a
# fast-forward only, when it is behind and the checkout is on main
# (specs/025-drive-wake, #3315): the drive's own checkout, left behind for
# hours with nothing saying so, reads every fact the tick gathers after it
# as stale as it was itself. Prints nothing while off main, already level,
# or once it has moved; one line, "checkout: N commit(s) behind main and
# could not be brought level with it", when a fast-forward is not possible
# (local changes, a diverged history, or no network), so the tick says
# plainly when what it reads may still be stale. Never stops the tick.
checkout_level_with_main() {
  [ "$(git rev-parse --abbrev-ref HEAD 2>/dev/null)" = main ] || return 0
  cl_behind=$(checkout_behind_main)
  [ -n "$cl_behind" ] || return 0
  if git merge --ff-only -q origin/main >/dev/null 2>&1; then return 0; fi
  printf 'checkout: %s commit%s behind main and could not be brought level with it\n' "$cl_behind" "$([ "$cl_behind" = 1 ] && echo '' || echo s)"
}

# release_ref
# The ref the unreleased plugin commits are counted on: the remote's main after
# a quiet, bounded fetch, so a checkout nobody fast-forwarded proposes the same
# release as a fresh one. Falls back to the local main (or HEAD) when there is
# no remote or the fetch fails; the plan never stops for it.
release_ref() {
  if git remote get-url origin >/dev/null 2>&1; then
    if command -v timeout >/dev/null 2>&1; then timeout -k 5 30 git fetch -q origin main >/dev/null 2>&1 || true
    else git fetch -q origin main >/dev/null 2>&1 || true; fi
    if git rev-parse --verify -q origin/main >/dev/null 2>&1; then echo origin/main; return 0; fi
  fi
  echo main
}

# plugin_version_at REF
# The plugin's version as REF holds it (the local file when REF has none).
plugin_version_at() {
  pv_json=$(gitb show "$1:plugin/.claude-plugin/plugin.json" 2>/dev/null || cat plugin/.claude-plugin/plugin.json 2>/dev/null)
  json_field "$pv_json" version
}

# published_plugin_version: the public plugin repository's newest published
# tag's version (X.Y.Z), one REST call; nothing when it cannot be read. The
# queue tags a release but makes no GitHub Release object, so this reads
# tags (sorted here, since the API names no order), never releases/latest.
published_plugin_version() {
  gh api "repos/Pawper/sipnship-plugin/tags?per_page=30" --jq '.[].name' 2>/dev/null | tr -d '\r' | sed 's/^plugin-//; s/^v//' | awk -F. 'NF == 3 && $1 ~ /^[0-9]+$/ && $2 ~ /^[0-9]+$/ && $3 ~ /^[0-9]+$/' | sort -t. -k1,1n -k2,2n -k3,3n | tail -n 1
}

# newer_plugin_version A B: the greater of two X.Y.Z versions, by ver_lt
# (hooks/scripts/session-brief-versions.sh); either empty passes the other
# through. The release number always comes from the newer of main's own
# version and what is already published, never from main alone, so a main
# that went backwards (a release landed out of order) still gets the next
# number past what readers already see as released (#2052).
newer_plugin_version() {
  if [ -z "$1" ]; then printf '%s\n' "$2"; return 0; fi
  if [ -z "$2" ]; then printf '%s\n' "$1"; return 0; fi
  if [ "$(ver_lt "$1" "$2")" = yes ]; then printf '%s\n' "$2"; else printf '%s\n' "$1"; fi
}

# open_release_issue FACTS VERSION
# FACTS are board-now.sh's lines. Prints "NUMBER<TAB>TITLE" of an open issue,
# in any State, whose title names VERSION and says plugin or release: a unit
# is already making that release (or it waits its turn), so none is proposed.
open_release_issue() {
  [ -n "$2" ] || return 0
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v v="$2" '
    $1 == "issue" && !found {
      s = $3; i = index(s, v); if (!i) next
      c = substr(s, i + length(v), 1)
      if (c ~ /[0-9]/ || (c == "." && substr(s, i + length(v) + 1, 1) ~ /[0-9]/)) next
      if (tolower(s) !~ /(plugin|release)/) next
      print $2 "\t" $3; found = 1
    }'
}

# release_red_issue: the number of the open issue labeled release-red (a plugin release that failed to publish, opened by the release workflow itself), or nothing; one REST call, nothing when it cannot be read.
release_red_issue() {
  gh api "repos/{owner}/{repo}/issues?labels=release-red&state=open&per_page=1" --jq '.[0].number // ""' 2>/dev/null | tr -d '\r'
}

# release_red_say ISSUE NEXT: the plan's note while a failed release is open: no release is proposed, and the one that follows carries everything since.
release_red_say() {
  if [ "${3:-}" = cause ]; then
    printf 'note: the last release did not publish (issue #%s), so no release is proposed; the next one, %s, goes out once the cause is repaired and carries everything since\n' "$1" "$2"
    return 0
  fi
  printf 'note: the last release did not publish (issue #%s), so no release is proposed; the next one, %s, goes out when the key works again and carries everything since\n' "$1" "$2"
}

# release_red_state_of ISSUE: "refused" when the open failed-release issue waits on the owner (only a refused key opens it so, release-red.sh), "cause" for any other failure, then a tab and the issue's opening time; nothing when it cannot be read. RELEASE_RED_DETAIL stands in for the read, for the tests.
release_red_state_of() {
  if [ -n "${RELEASE_RED_DETAIL+x}" ]; then printf '%s\n' "$RELEASE_RED_DETAIL"; return 0; fi
  gh api "repos/{owner}/{repo}/issues/$1" --jq '(if ([.labels[].name | ascii_downcase | select(test("^state: ?waiting-on-owner$"))] | length) > 0 then "refused" else "cause" end) + "\t" + .created_at' 2>/dev/null | tr -d '\r'
}

# release_red_repaired ISSUE SINCE REF: yes when a commit landed on REF after SINCE (the issue's opening time) that names the issue, the repair it asked for; nothing otherwise.
release_red_repaired() {
  [ -n "$2" ] || return 0
  [ -n "$(gitb log -1 --format=%H --since="$2" -E --grep="#$1([^0-9]|$)" "$3" 2>/dev/null)" ] && echo yes
  return 0
}

# release_unpublished_say MAIN PUBLISHED: "the newest release has not been published" when main holds a newer plugin version than the public repository shows, else nothing. The drive's "current" reading compares with what was made, not only what was published (#3231).
release_unpublished_say() {
  [ -n "$1" ] && [ -n "$2" ] && [ "$(ver_lt "$2" "$1")" = yes ] || return 0
  printf 'the newest release has not been published: the plugin is made at %s, the public repository shows %s\n' "$1" "$2"
}

# release_wait_reason REF
# The one rule for when a release is not yet due (#3813), read by prepare.sh and by release_proposal alike; nothing
# is printed when it is due. One release carries every plugin change landed since the last, so it waits while another
# plugin change is on its way to main, and goes when none is, or when the oldest unreleased plugin change has waited
# the gap (RELEASE_GAP_MINUTES, 20 by default), whichever comes first. The gap is a ceiling for every change, an
# urgent one included, so nothing waits past it. A plugin change is on its way when an open pull request that is not a
# release, not a draft and not held or paused touches plugin/ (REST: the list, then the files of each, at most 40).
# Stand-ins: RELEASE_NOW (epoch seconds), RELEASE_OLDEST (epoch seconds of the oldest unreleased plugin commit),
# RELEASE_COMING (a file with one number per line, the plugin pull requests on their way).
release_wait_reason() {
  rw_ref=${1:-main}
  rw_gap=${RELEASE_GAP_MINUTES:-20}; case "$rw_gap" in ''|*[!0-9]*) rw_gap=20 ;; esac
  rw_now=${RELEASE_NOW:-$(date +%s)}
  rw_old=${RELEASE_OLDEST:-}
  if [ -z "$rw_old" ]; then
    rw_rel=$(gitb log -1 --format=%H -G'"version"' "$rw_ref" -- plugin/.claude-plugin/plugin.json 2>/dev/null)
    rw_pub=$(plugin_published_latest); [ -z "$rw_pub" ] || rw_pubc=$(plugin_version_commit "$rw_pub" "$rw_ref" plugin/.claude-plugin/plugin.json); [ -z "${rw_pubc:-}" ] || rw_rel=$rw_pubc
    [ -z "$rw_rel" ] || rw_old=$(gitb log --format=%ct "$rw_rel..$rw_ref" -- plugin/ 2>/dev/null | tail -n 1)
  fi
  case "$rw_old" in ''|*[!0-9]*) return 0 ;; esac
  rw_age=$(( (rw_now - rw_old) / 60 ))
  [ "$rw_age" -lt "$rw_gap" ] || return 0
  rw_coming=$(release_coming_plugin_changes)
  [ -n "$rw_coming" ] || return 0
  rw_n=$(printf '%s\n' "$rw_coming" | wc -l | tr -d ' ')
  printf 'waiting for %s other plugin change%s on the way to main; the release goes with them or in %s minutes, whichever comes first\n' "$rw_n" "$([ "$rw_n" = 1 ] || echo s)" "$(( rw_gap - rw_age ))"
}

# release_coming_plugin_changes: the numbers of open pull requests that touch plugin/ and are not held back (see above).
release_coming_plugin_changes() {
  if [ -n "${RELEASE_COMING:-}" ]; then tr -d '\r' < "$RELEASE_COMING" 2>/dev/null | grep -E '^[0-9]+$'; return 0; fi
  gh api "repos/{owner}/{repo}/pulls?state=open&per_page=100" --jq '.[] | select(.draft | not) | select(.title | startswith("Release the plugin") | not) | select(([.labels[].name] | index("queue:paused") or index("queue:hold")) | not) | .number' 2>/dev/null | tr -d '\r' | head -n 40 | while read -r rc_pr; do
    [ -n "$rc_pr" ] || continue
    gh api "repos/{owner}/{repo}/pulls/$rc_pr/files?per_page=100" --jq '.[].filename' 2>/dev/null | grep -q '^plugin/' && echo "$rc_pr"
  done
  return 0
}

# release_proposal FACTS PULLS
# The one line the plan adds for a plugin release, or nothing: the release goal
# when plugin commits sit unreleased on the remote's main and no open pull
# request or open issue already carries it; an unnumbered hold line naming the
# issue when one does.
release_proposal() {
  rp_ref=$(release_ref)
  rp_main=$(plugin_version_at "$rp_ref"); rp_pub=$(published_plugin_version)
  rp_ver=$(newer_plugin_version "$rp_main" "$rp_pub")
  rp_line=$(release_goal "$rp_ver" "$(plugin_unreleased_count "$rp_ref")")
  if [ -z "$rp_line" ]; then
    rp_say=$(release_unpublished_say "$rp_main" "$rp_pub"); [ -z "$rp_say" ] || printf 'note: %s\n' "$rp_say"
    return 0
  fi
  rp_next=$(next_patch "$rp_ver")
  rp_wait=$(release_wait_reason "$rp_ref")
  if [ -n "$rp_wait" ]; then printf 'note: the release of %s is %s\n' "$rp_next" "$rp_wait"; return 0; fi
  # A release that failed to publish for a refused key is not followed by another until the key works again; the next one carries everything since (#3231).
  rp_red=$(release_red_issue)
  if [ -n "$rp_red" ]; then
    # Only a refused key waits for the owner. Any other failure is repaired in a change that names the issue; once that is on main the next release is proposed as before (#4630).
    rp_kind=$(release_red_state_of "$rp_red"); rp_since=${rp_kind#*	}; rp_kind=${rp_kind%%	*}
    if [ "$rp_kind" = cause ] && [ "$(release_red_repaired "$rp_red" "$rp_since" "$rp_ref")" = yes ]; then rp_red=; fi
    if [ -n "$rp_red" ]; then release_red_say "$rp_red" "$rp_next" "$rp_kind"; return 0; fi
  fi
  rp_pr=$(open_release_pr "$1" "$2" "$rp_next")
  if [ -n "$rp_pr" ]; then
    # An unnumbered line naming the pull request, so a reader sees why no release is proposed (#1873).
    printf 'note: the release of %s is already in pull request %s; no second release is proposed\n' "$rp_next" "$rp_pr"
    return 0
  fi
  rp_issue=$(open_release_issue "$1" "$rp_next")
  if [ -n "$rp_issue" ]; then
    printf 'hold\t%s\t%s\tthe release of %s is already underway\n' "${rp_issue%%	*}" "${rp_issue#*	}" "$rp_next"
    return 0
  fi
  printf '%s\n' "$rp_line"
}

# add_release ROUND LINE
# Put release_proposal's line into a round: a goal as add_goal does, a hold
# line before the defer and stop lines without changing what the stop says.
add_release() {
  case "$2" in
    '') printf '%s\n' "$1" ;;
    hold*|note:*) printf '%s\n' "$1" | awk -v line="$2" '!done && /^(defer|stop:)/ { print line; done = 1 } { print } END { if (!done) print line }' ;;
    *) add_goal "$1" "$2" ;;
  esac
}

# release_goal VERSION COUNT
# The proposal line for a release: "release 0.23.8 (3 plugin commits
# unreleased)". Prints nothing when COUNT is empty or zero or VERSION is
# not X.Y.Z.
release_goal() {
  case "$2" in ''|0|*[!0-9]*) return 0 ;; esac
  rg_next=$(next_patch "$1")
  [ -n "$rg_next" ] || return 0
  if [ "$2" = 1 ]; then rg_w=commit; else rg_w=commits; fi
  printf 'release %s (%s plugin %s unreleased)\n' "$rg_next" "$2" "$rg_w"
}
