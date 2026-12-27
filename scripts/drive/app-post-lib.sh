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

# app_note_head FILE: the first words of a note a person can see, so a line
# about it can name it (#4247). A hidden marker (an HTML comment) and blank
# lines are not words; prints nothing for a note with no visible words.
app_note_head() {
  sed -e 's/<!--.*-->//' -e 's/\r$//' "$1" 2>/dev/null | awk 'NF { sub(/^[ \t#>*-]+/, ""); gsub(/"/, ""); print substr($0, 1, 60); exit }'
}

# app_fallback_line: the one line a later note carries after a fallback. It
# names the note it means by its first words, and says only what is true
# whoever posts this one: the earlier note went out under the builder's own
# sign-in.
app_fallback_line() {
  af_head=""; af_n=1; af_at=""; af_reason=""
  if af_file=$(app_fallback_file) && [ -f "$af_file" ]; then
    af_head=$(sed -n 2p "$af_file" | tr -d '\r'); af_n=$(sed -n 3p "$af_file" | tr -d '\r'); af_at=$(sed -n 1p "$af_file" | tr -d '\r'); af_reason=$(sed -n 4p "$af_file" | tr -d '\r')
  fi
  # What happened, from the reason service_reason gave (#5843); one nobody recorded reads as not reached, as it always did.
  case "$af_reason" in
    timeout) af_why="the service took too long to answer" ;;
    busy) af_why="the service was busy" ;;
    signed-out|rate-limit|too-long|other) af_why="the service refused it" ;;
    *) af_why="the service could not be reached" ;;
  esac
  case "$af_n" in ''|*[!0-9]*) af_n=1 ;; esac
  # Several notes in a row: say how many, and since when (#3999).
  if [ "$af_n" -gt 1 ]; then
    af_when=$(date -d "@$af_at" '+%Y-%m-%d %H:%M' 2>/dev/null || date -r "$af_at" '+%Y-%m-%d %H:%M' 2>/dev/null)
    echo "$af_n earlier notes were posted with your own sign-in${af_when:+, the first at $af_when}, because the service did not take them."
  elif [ -n "$af_head" ]; then
    echo "The earlier note that begins \"$af_head\" was posted with your own sign-in, because $af_why."
  else
    echo "An earlier note was posted with your own sign-in, because $af_why."
  fi
}

# app_note_file FILE
# Prints the file to post for FILE: FILE itself, or a copy with the fallback
# line at its foot when the last note fell back. A note with no visible words
# (only a hidden marker) carries no line: it would be an orphan sentence in the
# thread and in the builder's email, so the line waits for the next visible
# note. The copy is the caller's to remove (app_note_done).
app_note_file() {
  an_pending=$(app_fallback_file) || { echo "$1"; return 0; }
  [ -f "$an_pending" ] || { echo "$1"; return 0; }
  [ -n "$(app_note_head "$1")" ] || { echo "$1"; return 0; }
  an_copy="${TMPDIR:-/tmp}/app-note.$$.md"
  { cat "$1"; printf '\n\n%s\n' "$(app_fallback_line)"; } > "$an_copy"
  echo "$an_copy"
}

# app_note_done FILE VIA_SERVICE [REASON]
# REASON is service_reason's word for why the service did not take it (#5843).
# After a note: the copy app_note_file made is removed; a note that went through
# the service (yes) clears the remembered fallback (its line was in it, or there
# was none); a note that fell back after the service refused it (no) remembers
# one; none, for a project the service never served, touches nothing.
app_note_done() {
  ad_head=$(app_note_head "$1")
  case "$1" in "${TMPDIR:-/tmp}"/app-note.*) rm -f "$1" ;; esac
  [ "$2" != none ] || return 0
  ad_file=$(app_fallback_file) || return 0
  if [ "$2" = yes ]; then
    # Only a note that carried the line (a visible one) clears it.
    if [ -n "$ad_head" ]; then rm -f "$ad_file" 2>/dev/null || true; fi
  else
    # The first words are of the note itself, never of the line it carried.
    [ -n "$ad_head" ] || return 0
    # A second fallback in a row keeps the first one's time and words and counts up (#3999).
    ad_n=1; ad_at=$(date +%s); ad_first=$ad_head; ad_reason=${3:-}
    if [ -f "$ad_file" ]; then
      ad_n=$(sed -n 3p "$ad_file" | tr -d '\r'); case "$ad_n" in ''|*[!0-9]*) ad_n=1 ;; esac; ad_n=$((ad_n + 1))
      ad_at=$(sed -n 1p "$ad_file" | tr -d '\r'); ad_first=$(sed -n 2p "$ad_file" | tr -d '\r')
    fi
    { printf '%s\n' "$ad_at"; printf '%s\n' "$ad_first"; printf '%s\n' "$ad_n"; printf '%s\n' "$ad_reason"; } > "$ad_file" 2>/dev/null || true
  fi
}

# app_post_log_text ISSUE TEXT
# One note on the project's drive log, posted as the app (log_post): used by the
# scripts that write a note of their own. Prints nothing; returns 1 when no road
# took it.
app_post_log_text() {
  apl_file="${TMPDIR:-/tmp}/app-post-log.$$.md"
  printf '%s\n' "$2" > "$apl_file"
  . "${app_here:-${here:-$(dirname "$0")}}/log-post-lib.sh"
  log_post drive "$1" "$apl_file" >/dev/null; apl_rc=$?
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
  SIPNSHIP_AGENT=${3:-${SIPNSHIP_AGENT:-the drive}} note_post "$1" "$apn_file" >/dev/null; apn_rc=$?
  rm -f "$apn_file"
  return $apn_rc
}

# app_post_claim_text ISSUE BODY
# The claim comment itself (#3324): posted as the app when possible, the
# same fallback as every other note. Prints "ID<TAB>VIA" on one line (VIA
# "service" or "gh", so the caller edits it back the same way later with
# app_patch_claim_text); a plain variable would never survive the caller's
# own command substitution, a subshell of its own. Prints nothing and
# returns 1 when GitHub refused it outright.
app_post_claim_text() {
  acl_file="${TMPDIR:-/tmp}/app-post-claim.$$.md"
  printf '%s\n' "$2" > "$acl_file"
  acl_post=$(app_note_file "$acl_file")
  acl_dir="${app_here:-${here:-}}"; [ -f "$acl_dir/claim-post-lib.sh" ] || acl_dir=$(dirname "${BASH_SOURCE:-$0}")
  . "$acl_dir/claim-post-lib.sh"
  acl_out=$(claim_post "$1" "$acl_post"); acl_rc=$?
  acl_via=$(printf '%s' "$acl_out" | cut -f2)
  app_note_done "$acl_post" "$([ "$acl_via" = service ] && echo yes || echo no)"
  rm -f "$acl_file"
  [ -z "$acl_out" ] || printf '%s\n' "$acl_out"
  return $acl_rc
}

# app_patch_claim_text ID BODY VIA
# Edits a claim comment in place (a lost race, or the agent is done), the
# same way it was made (VIA, app_post_claim_text's own app_claim_via).
# Returns 1 when the edit failed; the claim already stands either way.
app_patch_claim_text() {
  apct_file="${TMPDIR:-/tmp}/app-patch-claim.$$.md"
  printf '%s\n' "$2" > "$apct_file"
  apct_dir="${app_here:-${here:-}}"; [ -f "$apct_dir/claim-post-lib.sh" ] || apct_dir=$(dirname "${BASH_SOURCE:-$0}")
  . "$apct_dir/claim-post-lib.sh"
  claim_patch "$1" "$apct_file" "$3"; apct_rc=$?
  rm -f "$apct_file"
  return $apct_rc
}

# app_post_rollover_open TITLE BODY LABELS
# The rolled-over issue itself (#3324): opened as the app when possible,
# the same fallback as every other note (the words it carries are history,
# not a fresh note, so they carry no fallback line of their own). Prints
# the new issue's number; prints nothing and returns 1 when GitHub refused
# it outright.
app_post_rollover_open() {
  aro_file="${TMPDIR:-/tmp}/app-post-rollover.$$.md"
  printf '%s\n' "$2" > "$aro_file"
  aro_dir="${app_here:-${here:-}}"; [ -f "$aro_dir/rollover-post-lib.sh" ] || aro_dir=$(dirname "${BASH_SOURCE:-$0}")
  . "$aro_dir/rollover-post-lib.sh"
  aro_num=$(rollover_open "$1" "$aro_file" "$3"); aro_rc=$?
  rm -f "$aro_file"
  [ -z "$aro_num" ] || echo "$aro_num"
  return $aro_rc
}

# app_post_rollover_comment ISSUE BODY
# One comment carried across to the rolled-over issue, as the app when
# possible, verbatim. Returns 1 when GitHub refused it outright.
app_post_rollover_comment() {
  arc_file="${TMPDIR:-/tmp}/app-post-rollover-comment.$$.md"
  printf '%s\n' "$2" > "$arc_file"
  arc_dir="${app_here:-${here:-}}"; [ -f "$arc_dir/rollover-post-lib.sh" ] || arc_dir=$(dirname "${BASH_SOURCE:-$0}")
  . "$arc_dir/rollover-post-lib.sh"
  rollover_carry "$1" "$arc_file"; arc_rc=$?
  rm -f "$arc_file"
  return $arc_rc
}
