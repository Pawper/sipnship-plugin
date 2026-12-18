#!/bin/sh
# What counts as a reply to the drive's proposal, as awk functions for approval.sh to put in front of its program
# (the one place both the reply forms and the drive's own notes are told), and reply_canon for a shell caller.
# Sourced by approval.sh and reply-answer.sh. No single quote may appear below: the text is joined to a program
# that is itself in single quotes.
#
# canon(first line): the reply as the drive reads it, or nothing. A person writes naturally, so a short lead-in
# (yes, ok, okay, approve, approved, start, go, go ahead; a comma, a colon or "with" after it) and an ending
# (please, thanks, thank you, a full stop or exclamation mark) may stand around one of the forms: "all", "none",
# a list of numbers ("1 2", "1, 2", "1 and 2", "#1 #2"), or "all but" a list. It prints "all", "none", "1 2" or
# "all but 2". A lead-in alone ("yes", "go ahead") is nothing, and prose that merely holds a number is nothing.
# ours(body): 1 for a note SipNShip wrote itself, told by what it says and never by who posted it (the builder
# own sign-in posts the same notes when the service cannot be reached).
reply_awk=$(cat <<'AWK'
  function nums(s) { gsub(/[^0-9]+/, " ", s); sub(/^ /, "", s); sub(/ $/, "", s); return s }
  function canon(f,   s) {
    s = tolower(f); gsub(/\r/, "", s)
    while (match(s, /^[ \t]*(yes|ok|okay|approve|approved|start|go[ \t]+ahead|go)([ \t]*[,:]|[ \t]+with)?([ \t]+|$)/)) s = substr(s, RLENGTH + 1)
    sub(/([ \t,]*(please|thanks|thank you))*[ \t]*[.!]*[ \t]*$/, "", s)
    sub(/^[ \t]+/, "", s); sub(/[ \t]+$/, "", s)
    if (s == "all" || s == "none") return s
    if (s ~ /^all[ \t]*but[ \t]+#?[0-9]+([ \t,]+(and[ \t]+)?#?[0-9]+)*$/) { sub(/^all[ \t]*but[ \t]+/, "", s); return "all but " nums(s) }
    if (s ~ /^#?[0-9]+([ \t,]+(and[ \t]+)?#?[0-9]+)*$/) return nums(s)
    return ""
  }
  function ours(b,   first, n, a, i) {
    first = b; sub(/\n.*/, "", first)
    if (first ~ /^[ \t]*<!--/) return 1
    if (first ~ /^[ \t]*(Claim:|Claim released:|Done this tick|An earlier note was posted|The earlier note that begins|The agent that opened this change is leaving)/) return 1
    n = split(b, a, "\n")
    for (i = 1; i <= n; i++) {
      if (a[i] ~ /^[ \t]*<sub>Written by [^<]*posted by SipNShip\.<\/sub>/) return 1
      if (a[i] ~ /^[^>].*posted with your own sign-in/) return 1
    }
    return 0
  }
AWK
)

# reply_canon REPLY: the first line of REPLY as canon reads it ("all", "none", "1 2", "all but 2"), or nothing.
reply_canon() { printf '%s\n' "$1" | awk "$reply_awk"'
  NR == 1 { print canon($0) }'; }
