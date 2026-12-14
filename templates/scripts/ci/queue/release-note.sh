#!/bin/sh
# The note a release leaves on the change. Sourced by requests.sh; functions only.

# release_note BY: the comment a release leaves. A release by the builder themself is their read of the change as
# it stands, so it leaves the same approval mark the app's Approve leaves (the hold is not put back for a design
# that changed before it, #4390). Only a person's own command counts: the system's own release (SipNShip) and any
# bot's or agent's account leave the plain line, never the mark.
release_note() {
  rn_line="Let go at the request of $1: the hold is off."
  case "$1" in
    ''|SipNShip|sipnship|*'[bot]'|*-bot|*_bot) printf '%s' "$rn_line" ;;
    *) printf '%s\n<!-- sipnship-hold-approved -->' "$rn_line" ;;
  esac
}
