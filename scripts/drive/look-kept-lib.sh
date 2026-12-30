#!/bin/sh
# A look over an unchanged project reads none of the board or the comment lists again (#5668,
# specs/025-drive-wake). Those answers cannot be asked for "only if it changed": a GraphQL read has no tag, a
# list of every page has one tag a page, and a list "since" a time is a new request each look. So they are kept
# with the project's fingerprint (the newest moved issue or pull request, main's head, the newest workflow run:
# the same three conditional reads the quiet-look gate takes, free while unchanged) and handed back while the
# fingerprint is the same, for at most LOOK_KEPT_SECONDS (2700). Nothing is kept or handed back in a look once it
# has written something. Sourced by look-gh/gh and look-gate.sh after look-cache-lib.sh. LOOK_ACROSS=off reads
# everything afresh.

# look_fingerprint: one line for where the project stands; empty when any of the three reads fails.
look_fingerprint() {
  lf_a=$(cond_get api 'repos/{owner}/{repo}/issues?state=all&sort=updated&direction=desc&per_page=1' --jq '.[0] | "\(.number) \(.updated_at)"' 2>/dev/null | tr -d '\r')
  lf_b=$(cond_get api 'repos/{owner}/{repo}/commits/main' --jq '.sha' 2>/dev/null | tr -d '\r')
  lf_c=$(cond_get api 'repos/{owner}/{repo}/actions/runs?per_page=1' --jq '.workflow_runs[0] | "\(.id) \(.status) \(.conclusion)"' 2>/dev/null | tr -d '\r')
  if [ -n "$lf_a" ] && [ -n "$lf_b" ] && [ -n "$lf_c" ]; then printf '%s|%s|%s\n' "$lf_a" "$lf_b" "$lf_c"; fi
}

# look_kept ARGS...: "yes" for a read kept this way: a GraphQL query, the comments of every issue since a time,
# or the whole open issue list.
look_kept() {
  [ "${LOOK_ACROSS:-on}" != off ] || { echo no; return 0; }
  case "$*" in *mutation*|*--include*|*If-None-Match*) echo no; return 0 ;; esac
  case "$(look_path "$@")" in
    graphql|/graphql|*/issues/comments\?*since=*|*/issues\?state=open\&per_page=100) echo yes ;;
    *) echo no ;;
  esac
}

# look_kept_key NOW ARGS...: the slot of one request in one project. A "since" time counts as its age in whole
# hours passed, never rounded up, so a window asked a look later, even one that starts at the top of its hour, is
# the same request. The sighting notes' read (comments newest first, plan-holds-lib.sh) asks from where its last read
# left off, so its time does not count at all: while the project has not moved, an earlier answer holds everything a
# later time would. In a look the age is counted from the time the look began, which recent_since cut the window from, not
# from NOW: read after an hour had turned, NOW made the age an hour more and the kept answer was not found (#6956).
look_kept_key() {
  lk_now=""; { read -r lk_now < "${SIPNSHIP_LOOK_CACHE:-/nonexistent}/now"; } 2>/dev/null || lk_now=$1
  shift
  lk_all="$PWD $*"
  case "$lk_all" in *'issues/comments?since='*'sort=updated&direction=desc'*) lk_all=$(printf '%s' "$lk_all" | sed 's/since=[0-9][0-9T:-]*Z/since=kept/') ;; esac
  lk_since=$(printf '%s' "$lk_all" | sed -n 's/.*since=\([0-9][0-9T:-]*Z\).*/\1/p' | head -n 1)
  if [ -n "$lk_since" ]; then
    # Whole hours, rounded down: a window cut to the hour (taken-lib.sh's recent_since) is then the same request all hour and
    # into the next, never changing name at a half hour (#6015).
    lk_at=$(date -u -d "$lk_since" +%s 2>/dev/null) && lk_all=$(printf '%s' "$lk_all" | sed "s/since=$lk_since/since=$(( (lk_now - lk_at) / 3600 ))h/")
  fi
  lk_sum=$(printf '%s' "$lk_all" | cksum); echo "${lk_sum%% *}"
}

# look_kept_fresh FILE FP NOW: "yes" when FILE's first line ("FP<TAB>EPOCH") names this fingerprint and is recent.
look_kept_fresh() {
  [ -n "$2" ] && [ -f "$1" ] || { echo no; return 0; }
  lkf_line=$(head -n 1 "$1")
  lkf_at=${lkf_line##*	}
  case "$lkf_at" in ''|*[!0-9]*) echo no; return 0 ;; esac
  [ "${lkf_line%	*}" = "$2" ] && [ $(( $3 - lkf_at )) -lt "${LOOK_KEPT_SECONDS:-2700}" ] && echo yes || echo no
}
