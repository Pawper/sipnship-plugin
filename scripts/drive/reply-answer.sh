#!/bin/sh
# When a person's reply to the proposal approved nothing and was not "none", say so on the drive issue, once for
# that reply: nothing was started, and how to reply. Without it the tick only says it in its own log, and a builder
# who wrote "sounds good" waits on a drive that is waiting on them.
# Usage (wake-check.sh, after the approval): sh reply-answer.sh APPROVAL_OUTPUT
# It reads what approval.sh left in .scratch/drive/reply-answer.txt (the drive issue, the reply's time, and whether
# a note for that reply is already there) and posts as the app, through the one road every note of the drive takes.
# REPLY_ANSWER_POST (tests) names a command that is given the issue and the text instead.
here=$(dirname "$0")
# A look waiting on a reply also puts the Auto Drive question, once, or reads its answer (auto-ask.sh, #7047).
if printf '%s\n' "$1" | grep -q '^nothing: the latest proposal on issue [0-9]* has no reply yet'; then sh "$here/auto-ask.sh" round >/dev/null 2>&1 || true; fi
f=.scratch/drive/reply-answer.txt
[ -f "$f" ] || exit 0
line=$(printf '%s\n' "$1" | head -n 1)
case "$line" in 'nothing: '*' replied "'*'" and approved no goal') ;; *) exit 0 ;; esac
issue=$(sed -n 1p "$f" | tr -d '\r'); at=$(sed -n 2p "$f" | tr -d '\r'); noted=$(sed -n 3p "$f" | tr -d '\r')
[ "$noted" = no ] && [ -n "$issue" ] && [ -n "$at" ] || exit 0
reply=${line#*replied \"}; reply=${reply%\" and approved no goal}
. "$here/reply-lib.sh"
[ "$(reply_canon "$reply")" != none ] || exit 0
text="<!-- sipnship-reply-answered {\"at\":\"$at\"} -->
Nothing was started from your reply, because it did not say which goals to start. Reply to the proposal with \`all\`, \`none\`, the numbers of the goals you want such as \`1, 3\`, or \`all but 2\` (the numbers are the ones in the proposal), or press Start this round in the app."
if [ -n "${REPLY_ANSWER_POST:-}" ]; then $REPLY_ANSWER_POST "$issue" "$text"
else . "$here/app-post-lib.sh"; app_here=$here; app_post_note_text "$issue" "$text"; fi
exit 0
