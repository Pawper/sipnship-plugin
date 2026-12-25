#!/bin/sh
# A look reads only what changed (#4779, #4831). A plain REST read by a drive script goes through cond_get
# (look-cache-lib.sh), so GitHub is asked "only if it changed": an answer that did not (304) costs nothing against
# the hour, however many looks apart, and is printed from the copy kept the last time. Sourced by look-gh/gh after
# look-cache-lib.sh. LOOK_ACROSS=off reads everything afresh.

# look_across ARGS...: "yes" when a REST read (look_read said so) may be asked for only if it changed. Not one that
# names its own headers or cache, asks for every page (one tag answers for one page), shapes the answer itself, or
# asks "since" a time, which is never the same request twice.
look_across() {
  [ "${LOOK_ACROSS:-on}" != off ] || { echo no; return 0; }
  for la_a in "$@"; do
    case "$la_a" in
      --include|-i|-H|--header|--header=*|--cache|--cache=*|--paginate|--silent|--verbose|-t|--template|--template=*|*[?\&]since=*|since=*) echo no; return 0 ;;
    esac
  done
  echo yes
}

# look_tagged ARGS...: "yes" when the call asks only for what changed (If-None-Match).
look_tagged() {
  for lt_a in "$@"; do case "$lt_a" in If-None-Match:*) echo yes; return 0 ;; esac; done
  echo no
}

# look_tagged_call BUCKET_DIR SEEN ARGS...: an "only if it changed" call inside a look. A request the look already
# fetched (SEEN) answers from the look's own cache. Otherwise GitHub is asked, its cache kept aside: a 304 must
# never enter the look's cache, where a later plain read of the same request would be handed it with no body. A
# fresh answer is counted and moved into the look's cache, for the look's other readers; a 304 is neither.
# Reads real (the real gh).
look_tagged_call() {
  ltc_bucket=$1; ltc_seen=$2; shift 2
  if [ -f "$ltc_seen" ]; then XDG_CACHE_HOME="$ltc_bucket" "$real" "$@" --cache "${LOOK_CACHE_SECONDS:-900}s"; return $?; fi
  ltc_tmp="$SIPNSHIP_LOOK_CACHE/tagged-$$"; mkdir -p "$ltc_tmp" 2>/dev/null || { look_count_call; "$real" "$@"; return $?; }
  XDG_CACHE_HOME="$ltc_tmp" "$real" "$@" --cache "${LOOK_CACHE_SECONDS:-900}s" > "$ltc_tmp/out"; ltc_rc=$?
  ltc_first=""; IFS= read -r ltc_first < "$ltc_tmp/out" || :
  case "$ltc_first" in
    HTTP/*' 304'*) ;;
    *) look_count_call
       if [ "$ltc_rc" -eq 0 ]; then mkdir -p "$ltc_bucket" 2>/dev/null; cat "$ltc_tmp/out"; rm -f "$ltc_tmp/out"; cp -R "$ltc_tmp/." "$ltc_bucket/" 2>/dev/null; : > "$ltc_seen" 2>/dev/null; rm -rf "$ltc_tmp"; return 0; fi ;;
  esac
  cat "$ltc_tmp/out"; rm -rf "$ltc_tmp"; return "$ltc_rc"
}
