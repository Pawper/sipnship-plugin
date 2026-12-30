#!/bin/sh
# One look reads each GitHub answer once (#2863). A drive look runs a dozen
# scripts, and several of them read the same things: the drive issue and its
# newest comments (five readers), the open pull requests, each head commit's
# checks, the plugin's published tags. Counted by the suite's look-count
# block, about one call in four was a repeat of an answer the same look had
# already read a minute before.
#
# The wake check starts a look's cache with look_cache_begin: a folder of its
# own under the plugin's home folder (~/.sipnship/look-cache, never inside a
# repository) and the look's own gh (look-gh/gh) first on PATH. That gh
# passes every read to the real one with gh's own response cache turned on
# (`gh api --cache`) and pointed at the look's folder, so a repeat of the same
# request answers from disk and costs nothing against the hour, whatever
# --jq each script reads it with. A write empties what it could have changed
# first: the issue or pull request it wrote to and the lists, or everything
# when the write names neither. The look ends the cache when it ends, so an
# agent it starts reads afresh. LOOK_CACHE=off turns it off; with no gh, or
# inside a look already, it does nothing. Sourced by wake-check.sh and by
# look-gh/gh; the readers below are pure.

# look_read ARGS...: "yes" when `gh ARGS` is a REST read the cache may answer:
# gh api, not GraphQL, no method other than GET, and no field or input unless
# the method is GET (gh sends a call with fields as a POST). The budget's own
# reading (rate_limit) is free already and must stay current, so it is left out.
look_read() {
  [ "${1:-}" = api ] || { echo no; return 0; }
  shift
  lr_method=""; lr_fields=no; lr_path=""
  while [ $# -gt 0 ]; do
    case "$1" in
      -X|--method) lr_method=$2; shift ;;
      -X*) lr_method=${1#-X} ;;
      --method=*) lr_method=${1#--method=} ;;
      -f|-F|--field|--raw-field|--input) lr_fields=yes; shift ;;
      --jq|-q|-H|--header|-t|--template|-p|--preview|--hostname|--cache) shift ;;
      -*) ;;
      *) [ -n "$lr_path" ] || lr_path=$1 ;;
    esac
    shift
  done
  [ -z "$lr_method" ] || lr_method=$(printf '%s' "$lr_method" | tr '[:lower:]' '[:upper:]')
  case "$lr_path" in ''|graphql|/graphql|rate_limit|/rate_limit) echo no; return 0 ;; esac
  if [ -n "$lr_method" ]; then [ "$lr_method" = GET ] && echo yes || echo no; return 0; fi
  [ "$lr_fields" = no ] && echo yes || echo no
}

# look_path ARGS...: the endpoint a `gh api` call names (its first word that is
# not an option or an option's value), or nothing.
look_path() {
  [ "${1:-}" = api ] || return 0
  shift
  while [ $# -gt 0 ]; do
    case "$1" in
      -X|--method|-f|-F|--field|--raw-field|--input|--jq|-q|-H|--header|-t|--template|-p|--preview|--hostname|--cache) shift ;;
      -*) ;;
      *) printf '%s\n' "$1"; return 0 ;;
    esac
    shift
  done
}

# look_key ARGS...: a stable key for one request's answer slot, from every
# argument but --jq (gh's own filter, which only shapes the answer, never
# what is fetched, so two different --jq reads of the same request share
# one slot, as gh's own cache already treats them, #3186), --include and a
# custom -H/--header (cond_get's own extra flags, which answer the real gh
# gives from the same cache whatever they add, confirmed against it, #3203):
# a look's own counting never doubles what cond_get already shares.
# A caller's own --cache DURATION is left out too: the look's cache is the one that counts, so a read made with it and the same
# read made without it are one request (#5993).
look_key() {
  lk_out=""; lk_skip=no
  for lk_a in "$@"; do
    if [ "$lk_skip" = yes ]; then lk_skip=no; continue; fi
    case "$lk_a" in --jq|-q|-H|--header|--cache) lk_skip=yes; continue ;; --include) continue ;; esac
    lk_out="$lk_out$lk_a "
  done
  lk_sum=$(printf '%s' "$lk_out" | cksum); echo "${lk_sum%% *}"
}

# look_bucket PATH: the part of the cache a request's answer is kept in, by
# what a write could change: issue-N for an issue or a pull request and
# everything under it (a pull request is an issue to GitHub's comments),
# lists for the lists of issues, pull requests and comments, else one per
# kind of endpoint (commits, actions, git) and other for the rest.
look_bucket() {
  lb_p=${1#/}
  case "$lb_p" in repos/*/*/*) lb_p=${lb_p#*/}; lb_p=${lb_p#*/}; lb_p=${lb_p#*/} ;; esac
  case "$lb_p" in issues/[0-9]*|pulls/[0-9]*)
      lb_n=${lb_p#*/}; lb_rest=${lb_n#"${lb_n%%[!0-9]*}"}; lb_n=${lb_n%%[!0-9]*}
      case "$lb_rest" in ''|/*|\?*) echo "issue-$lb_n"; return 0 ;; esac ;;
  esac
  case "$lb_p" in
    issues|issues\?*|issues/comments*|pulls|pulls\?*) echo lists ;;
    commits/*|actions/*|git/*) echo "${lb_p%%/*}" ;;
    *) echo other ;;
  esac
}

# look_drops PATH: the buckets a write to PATH empties, one a line, or "all"
# when the write is not to one issue or pull request (a comment edited by its
# own id, a merge, a branch): the issue it wrote to and the lists, whose
# counts and states the write may have moved.
look_drops() {
  lw_b=$(look_bucket "$1")
  case "$lw_b" in
    issue-*) printf '%s\nlists\n' "$lw_b" ;;
    *) echo all ;;
  esac
}

# look_cache_drop BUCKET...: empties those buckets of the running look's cache
# ("all" empties every one); nothing outside a look.
look_cache_drop() {
  [ -n "${SIPNSHIP_LOOK_CACHE:-}" ] && [ -d "$SIPNSHIP_LOOK_CACHE" ] || return 0
  for lcd_b in "$@"; do
    case "$lcd_b" in
      all) rm -rf "$SIPNSHIP_LOOK_CACHE"/b-* 2>/dev/null ;;
      ''|*/*|*..*) ;;
      *) rm -rf "$SIPNSHIP_LOOK_CACHE/b-$lcd_b" 2>/dev/null ;;
    esac
  done
  return 0
}

# look_cache_begin HERE: starts the look's cache (HERE is scripts/drive), unless
# LOOK_CACHE is off, gh is missing, or a look's cache is already running.
# Exports SIPNSHIP_LOOK_CACHE, SIPNSHIP_REAL_GH, SIPNSHIP_LOOK_BUDGET_LIB and
# PATH. A folder left by a look that was stopped before it ended is removed
# after two hours.
look_cache_begin() {
  [ "${LOOK_CACHE:-on}" != off ] || return 0
  [ -z "${SIPNSHIP_LOOK_CACHE:-}" ] || return 0
  # The real gh already named is kept: the headless drive has this wrapper first on the path with no cache folder
  # (#3364), so `command -v gh` there finds the wrapper, and naming it as its own real gh made every cached read run
  # the wrapper again without end, a process and a counted call each turn, reaching GitHub never (#3685).
  lcb_real=${SIPNSHIP_REAL_GH:-$(command -v gh 2>/dev/null)}; [ -n "$lcb_real" ] || return 0
  case "$lcb_real" in */look-gh/gh) return 0 ;; esac
  lcb_base="${SIPNSHIP_HOME:-${HOME:-.}/.sipnship}/look-cache"
  mkdir -p "$lcb_base" 2>/dev/null || return 0
  find "$lcb_base" -mindepth 1 -maxdepth 1 -type d -mmin +120 -exec rm -rf {} + 2>/dev/null
  find "$(cond_cache_dir)" -type f -mtime +7 -delete 2>/dev/null # answers nothing has asked for in a week
  find "${SIPNSHIP_HOME:-${HOME:-.}/.sipnship}/look-kept" -type f -mtime +1 -delete 2>/dev/null
  lcb_at=$(date +%s); lcb_dir="$lcb_base/$$-$lcb_at"
  mkdir -p "$lcb_dir" 2>/dev/null && printf '%s\n' "$lcb_at" > "$lcb_dir/now" || return 0 # "now": the look's one clock (#6956)
  SIPNSHIP_LOOK_CACHE=$lcb_dir; SIPNSHIP_REAL_GH=$lcb_real; PATH="$1/look-gh:$PATH"
  SIPNSHIP_LOOK_BUDGET_LIB="$1/../../hooks/scripts/budget-rest-lib.sh"
  export SIPNSHIP_LOOK_CACHE SIPNSHIP_REAL_GH SIPNSHIP_LOOK_BUDGET_LIB PATH
}

# look_count_call: counts one real call to GitHub a look's own script just
# made (#3186), so Cost shows the drive beside check polling, the queue and
# the coordinator (hooks/scripts/budget-rest-lib.sh, budget_history_add,
# read by drive/spend-send.sh next tick). Nothing outside a look and nothing
# when the budget lib cannot be found; called by look-gh/gh only the first
# time a request's own key is seen in the running look, so a repeat
# answered from the look's own folder, which costs nothing against the
# hour, is never counted either.
look_count_call() {
  [ -n "${SIPNSHIP_LOOK_CACHE:-}${SIPNSHIP_LOOK_COUNT:-}" ] || return 0
  [ -n "${SIPNSHIP_LOOK_BUDGET_LIB:-}" ] && [ -f "$SIPNSHIP_LOOK_BUDGET_LIB" ] || return 0
  . "$SIPNSHIP_LOOK_BUDGET_LIB"
  budget_history_add C "$(date +%s)" drive ${SIPNSHIP_LOOK_NAME:-${SIPNSHIP_WAKE_KIND:-}}
}

# look_cache_end: removes the look's cache folder, so nothing after the look
# (an agent it starts, the next look) reads an answer it kept.
look_cache_end() {
  [ -n "${SIPNSHIP_LOOK_CACHE:-}" ] || return 0
  [ ! -s "$SIPNSHIP_LOOK_CACHE/waited" ] || sed 's/^/look: /' "$SIPNSHIP_LOOK_CACHE/waited" >&2 # reads that waited on another script's same read (look-gh/gh, #6015)
  case "$SIPNSHIP_LOOK_CACHE" in */look-cache/*) rm -rf "$SIPNSHIP_LOOK_CACHE" 2>/dev/null ;; esac
  return 0
}

# A read a look repeats from the look before it (the drive issue's newest
# comments, the open pull request list, #3203) gains nothing from
# look_cache_begin's folder: that one is wiped at look_cache_end on purpose,
# so the next look reads afresh. cond_get instead keeps one answer's ETag
# and body under the plugin's home folder itself (~/.sipnship/cond-cache,
# beside look-cache but outside any one look's folder), and asks GitHub with
# it next time (`If-None-Match`): unchanged (304) costs nothing against the
# hour and GitHub's own answer is still asked for, so this never serves a
# truly stale read the way a longer local cache would.
#
# The decision the header above leaves open ("how" to apply a caller's own
# --jq to a kept answer with no jq on the machine): it is not applied to a
# kept answer at all. What is kept is gh's OWN already-filtered output (gh
# carries its own jq, gojq, and runs it whether or not the request behind it
# was fresh), keyed on the FULL call including --jq, not on the request
# alone as look_key does for the within-look cache. Two different --jq
# reads of the same request therefore keep two separate cond-cache answers,
# one each; that costs one extra conditional GET the first time each is
# asked, never a jq run against text this script has no jq to run it with.

# cond_cache_dir: the folder a conditional read's ETag and kept answer live
# in, outside any one look's folder so they survive past it.
cond_cache_dir() {
  printf '%s/cond-cache\n' "${SIPNSHIP_HOME:-${HOME:-.}/.sipnship}"
}

# cond_key ARGS...: a stable key for one whole invocation in one project,
# --jq and all (unlike look_key, which strips it): what cond_get keeps is the answer
# after gh's own --jq already ran on it, so two different --jq reads of the
# same request keep their own slot, each the shape its own caller wants.
cond_key() {
  ck_sum=$(printf '%s' "$PWD $*" | cksum); echo "${ck_sum%% *}"
}

# cond_get ARGS...: runs `gh ARGS...` (a GET; the caller's own --jq and all)
# as a conditional read, through whatever `gh` already is on PATH: look-gh/gh
# while a look runs, so the read still shares that look's own within-look
# cache with every plain `gh api` call to the same request (gh's own
# `--cache` layer answers from its folder whatever extra flags a later call
# adds, confirmed against the real gh: `--include` and a custom `-H` change
# nothing it keys on), and never fewer calls within one look than before,
# only fewer across looks. Unchanged since the last look (GitHub answers
# 304) costs nothing against the hour, and prints the answer this same call
# kept last time rather than asking GitHub to send it again. Changed
# (GitHub answers with a fresh body) prints and keeps the new answer and
# its new ETag. A caller with nothing kept yet, or a read that fails
# outright (no network, no gh, no writable home folder), behaves exactly
# like a plain `gh` call: nothing is printed (unless COND_PASS_ERRORS asks
# for what gh said) and the exit status says so,
# the same as every caller here already tolerates with `2>/dev/null`.
# Counting is look-gh/gh's own, from the plain `gh` this calls through to;
# nothing of its own to count when cond_get is not inside a look. A `gh`
# that does not understand --include (a test's own stand-in, say) answers
# with no "HTTP/..." status line; cond_get then reads its whole answer as
# the body, exactly as a plain call already would, and keeps nothing to
# ask conditionally next time, so a caller never built to answer this way
# still gets a plain, correct read rather than an empty one.
cond_get() {
  command -v gh >/dev/null 2>&1 || return 1
  cg_dir=$(cond_cache_dir)
  [ -d "$cg_dir" ] || mkdir -p "$cg_dir" 2>/dev/null || { gh "$@"; return $?; }
  cg_key=$(cond_key "$@")
  cg_etag_f="$cg_dir/$cg_key.etag"; cg_body_f="$cg_dir/$cg_key.body"
  cg_etag=""; [ ! -f "$cg_etag_f" ] || IFS= read -r cg_etag < "$cg_etag_f" || :  # kept with no newline
  cg_tmp=$(mktemp "${TMPDIR:-/tmp}/sipnship.XXXXXX" 2>/dev/null) || { gh "$@"; return $?; }
  [ -f "$cg_body_f" ] || cg_etag=""
  if [ -n "$cg_etag" ]; then gh "$@" --include -H "If-None-Match: $cg_etag" > "$cg_tmp" 2>"$cg_tmp.err"; else gh "$@" --include > "$cg_tmp" 2>"$cg_tmp.err"; fi
  cg_rc=$?
  cg_first=""; IFS= read -r cg_first < "$cg_tmp" || :
  case "$cg_first" in
    HTTP/*)
      cg_status=${cg_first#* }
      case "$cg_status" in [0-9][0-9][0-9]*) cg_status=${cg_status%"${cg_status#???}"} ;; *) cg_status="" ;; esac  # no program for it (#6095)
      if [ "$cg_status" = 304 ] && [ -f "$cg_body_f" ]; then cat "$cg_body_f"; rm -f "$cg_tmp" "$cg_tmp.err"; return 0; fi
      # One pass: the tag on the first line (empty with none), the body after it.
      cg_out=$(awk 'f { print; next } /^[Ee]tag:/ && e == "" { sub(/^[Ee]tag:[ \t]*/, ""); gsub(/\r/, ""); e = $0; next }
        /^\r?$/ { f = 1; print e } END { if (!f) print e }' "$cg_tmp")
      cg_nl='
'; cg_new_etag=${cg_out%%"$cg_nl"*}
      case "$cg_out" in *"$cg_nl"*) cg_body=${cg_out#*"$cg_nl"} ;; *) cg_body="" ;; esac ;;
    *) cg_status=""; [ "$cg_rc" -ne 0 ] || cg_status=200
      cg_new_etag=""; cg_body=$(cat "$cg_tmp") ;;
  esac
  case "$cg_status" in
    2??)
      if [ -n "$cg_new_etag" ]; then { [ -z "$cg_body" ] || printf '%s\n' "$cg_body"; } > "$cg_body_f"; printf '%s' "$cg_new_etag" > "$cg_etag_f"; fi
      [ -z "$cg_body" ] || printf '%s\n' "$cg_body"
      rm -f "$cg_tmp" "$cg_tmp.err"; return 0 ;;
  esac
  # A look's own wrapper hands a refusal on as gh said it, so the script still knows a spent hour from a missing issue.
  [ -z "${COND_PASS_ERRORS:-}" ] || { [ -z "$cg_body" ] || printf '%s\n' "$cg_body"; cat "$cg_tmp.err" >&2 2>/dev/null; }
  rm -f "$cg_tmp" "$cg_tmp.err"
  return "$cg_rc"
}

# What the last look already answered, for an item the look before did not see move (#3364). The gate
# (look-gate.sh check) lists, once, the issues and pull requests changed since the previous look in
# .scratch/drive/look-changed.txt ("EPOCH<TAB>NUMBERS", or "all" for NUMBERS when it could not say). A read of
# one item's own text (a pull request's body) is kept under the plugin's home folder after it is read; the next
# look answers it from there when the list is fresh and the item is not on it, so a look that finds one change
# reads that one item, not every one.

# look_reuse_ok FILE NOW N: "yes" when the list in FILE is under LOOK_REUSE_AGE (default 1200) seconds old and
# does not name item N and is not "all"; else "no".
look_reuse_ok() {
  lro_line=$(head -n 1 "$1" 2>/dev/null | tr -d '\r')
  lro_at=$(printf '%s' "$lro_line" | cut -f1); lro_items=$(printf '%s' "$lro_line" | cut -f2)
  case "$lro_at" in ''|*[!0-9]*) echo no; return 0 ;; esac
  [ "$lro_items" != all ] || { echo no; return 0; }
  [ $(( $2 - lro_at )) -ge 0 ] && [ $(( $2 - lro_at )) -lt "${LOOK_REUSE_AGE:-1200}" ] || { echo no; return 0; }
  case " $lro_items " in *" $3 "*) echo no ;; *) echo yes ;; esac
}

# look_reuse_get N CMD...: runs CMD (a gh read of item N) and keeps its answer; when look_reuse_ok says item N did
# not move, prints the kept answer instead and runs nothing.
look_reuse_get() {
  lrg_n=$1; shift
  lrg_dir="${SIPNSHIP_HOME:-${HOME:-.}/.sipnship}/look-answers"
  lrg_f="$lrg_dir/$(printf '%s %s' "$PWD" "$*" | cksum | cut -d' ' -f1)"
  if [ -f "$lrg_f" ] && [ "$(look_reuse_ok "${LOOK_CHANGED_FILE:-.scratch/drive/look-changed.txt}" "$(date +%s)" "$lrg_n")" = yes ]; then cat "$lrg_f"; return 0; fi
  lrg_out=$("$@" 2>/dev/null); lrg_rc=$?
  if [ "$lrg_rc" -eq 0 ] && [ -n "$lrg_out" ] && mkdir -p "$lrg_dir" 2>/dev/null; then printf '%s\n' "$lrg_out" > "$lrg_f" 2>/dev/null; fi
  printf '%s\n' "$lrg_out"
}
