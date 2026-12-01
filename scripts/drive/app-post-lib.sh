#!/bin/sh
# What every note the drive writes on a project shares, whichever road it takes
# (spec 025-drive-wake, "The app posts the drive's notes", #3320): the note is
# handed to the service, which posts it as the app; the builder's own sign-in
# posts it only where the service cannot take it, and the next note then says
# so in one line, so a fallback is never silent. Sourced by log-post-lib.sh,
# note-post-lib.sh and the scripts that post a note of their own. Needs git;
# the service path needs curl and node, and with either missing a note goes out
# as before, silently, as a project with only the free plugin always does.

# app_fallback_file
# Where one fallback is remembered between two notes: inside the checkout's own
# git folder (shared by every worktree of it), so it is never a file in the
# working folder. Nothing outside a git checkout.
app_fallback_file() {
  af_dir=$(git rev-parse --git-common-dir 2>/dev/null | tr -d '\r')
  [ -n "$af_dir" ] && [ -d "$af_dir" ] || return 1
  echo "$af_dir/sipnship-app-fallback"
}

# app_fallback_line: the one line the next note carries after a fallback.
app_fallback_line() {
  echo "The note before this one was posted with your own sign-in, because the service could not be reached; this one went through the app."
}

# app_note_file FILE
# Prints the file to post for FILE: FILE itself, or a copy with the fallback
# line at its foot when the last note fell back. The copy is the caller's to
# remove (app_note_done).
app_note_file() {
  an_pending=$(app_fallback_file) || { echo "$1"; return 0; }
  [ -f "$an_pending" ] || { echo "$1"; return 0; }
  an_copy="${TMPDIR:-/tmp}/app-note.$$.md"
  { cat "$1"; printf '\n\n%s\n' "$(app_fallback_line)"; } > "$an_copy"
  echo "$an_copy"
}

# app_note_done FILE VIA_SERVICE
# After a note: the copy app_note_file made is removed; a note that went through
# the service (yes) clears the remembered fallback (its line was in it, or there
# was none); a note that fell back after the service refused it (no) remembers
# one; none, for a project the service never served, touches nothing.
app_note_done() {
  case "$1" in "${TMPDIR:-/tmp}"/app-note.*) rm -f "$1" ;; esac
  [ "$2" != none ] || return 0
  ad_file=$(app_fallback_file) || return 0
  if [ "$2" = yes ]; then rm -f "$ad_file" 2>/dev/null || true; else date +%s > "$ad_file" 2>/dev/null || true; fi
}

# app_post_log_text ISSUE TEXT
# One note on the project's drive log, posted as the app (log_post): used by the
# scripts that write a note of their own. Prints nothing; returns 1 when no road
# took it.
app_post_log_text() {
  apl_file="${TMPDIR:-/tmp}/app-post-log.$$.md"
  printf '%s\n' "$2" > "$apl_file"
  . "${app_here:-${here:-$(dirname "$0")}}/log-post-lib.sh"
  log_post drive "$1" "$apl_file" >/dev/null 2>&1; apl_rc=$?
  rm -f "$apl_file"
  return $apl_rc
}

# app_post_note_text ISSUE TEXT [AGENT]
# One note on any issue or pull request, posted as the app (note_post), marked
# with AGENT (the drive when none is named). Prints nothing; returns 1 when no
# road took it.
app_post_note_text() {
  apn_file="${TMPDIR:-/tmp}/app-post-note.$$.md"
  printf '%s\n' "$2" > "$apn_file"
  apn_dir="${app_here:-${here:-}}"; [ -f "$apn_dir/note-post-lib.sh" ] || apn_dir=$(dirname "${BASH_SOURCE:-$0}")
  . "$apn_dir/note-post-lib.sh"
  SIPNSHIP_AGENT=${3:-${SIPNSHIP_AGENT:-the drive}} note_post "$1" "$apn_file" >/dev/null 2>&1; apn_rc=$?
  rm -f "$apn_file"
  return $apn_rc
}
