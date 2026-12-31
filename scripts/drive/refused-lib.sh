#!/bin/sh
# A change the queue will not land is sent an agent, as a red one is (#3064). A green change can be refused by every
# drain: a release not above main's, files left uncommitted in its worktree, a migration file the project's pattern
# cannot see, a migration nobody has run. The queue says so once on the pull request itself, for each head commit it
# refused (queue/passed.sh, refused_tell: a note that starts "The queue will not land this:" and ends with the mark
# "<!-- queue-refused KIND SHA -->"), so the drive reads it from GitHub with no service, and the service reads the
# same comment arrive. fix-owed.sh reads it for a green change and prints "fix-refused N: WORDS", the agent's brief,
# or, once two agents have been sent and the queue still refuses, "refused-ask N: WORDS", the builder's ask.
# A step only a person can take (a database change to run, a release already out) and a change whose issue already
# waits on the builder send nobody: the row keeps saying it is the builder's turn. Text in, text out.

# The words every ask for a refused change's agent starts with: "Fix agent asked", so the service counts the try as it
# does a red change's, and "the queue will not land this", so the drive counts the refusal's own tries apart.
REFUSED_ASKED="Fix agent asked: the queue will not land this change"

# How many agents a refusal is given before it becomes the builder's ask, and the words that ask starts with.
REFUSED_TRIES=2
REFUSED_ASK_HEAD="Your drive sent two agents to"

# settled_green LINES: "yes" when the head commit's checks (head_check_lines' "STATUS<TAB>CONCLUSION" lines) all ended
# and none failed, else "no". No checks at all is not green.
settled_green() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' '
    $1 == "" { next }
    { n++ }
    $1 != "completed" { open = 1 }
    $2 == "failure" || $2 == "cancelled" || $2 == "timed_out" || $2 == "action_required" { bad = 1 }
    END { print ((n > 0 && !open && !bad) ? "yes" : "no") }'
}

# refused_of COMMENTS SHA: COMMENTS one comment a line, "EPOCH<TAB>BODY" with the body's line breaks made spaces. The
# queue's newest refusal of head commit SHA, as "KIND<TAB>EPOCH<TAB>WORDS" (WORDS the note before its mark), or
# nothing. A refusal of an older head is not read: the push since may be the fix, and the next drain says if not.
refused_of() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v sha="$2" '
    $1 ~ /^[0-9]+$/ && index($2, "<!-- queue-refused ") > 0 {
      body = $2; for (i = 3; i <= NF; i++) body = body "\t" $i
      mark = substr(body, index(body, "<!-- queue-refused ") + 19); split(mark, w, " ")
      if (sha == "" || w[2] != sha) next
      words = substr(body, 1, index(body, "<!-- queue-refused ") - 1); gsub(/^[ \t]+|[ \t]+$/, "", words)
      if ($1 + 0 >= at + 0) { at = $1; kind = w[1]; said = words }
    }
    END { if (kind != "") printf "%s\t%s\t%s\n", kind, at, said }'
}

# refused_asks COMMENTS SINCE: how many agents were already sent to the change for a refusal (every one, any head), and
# whether one was sent, or the builder asked on the change itself (a change that closes no issue), at or after SINCE
# (the refusal now read), as "COUNT<TAB>yes|no".
refused_asks() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v since="$2" -v head="$REFUSED_ASKED" -v ask="$REFUSED_ASK_HEAD" '
    $1 ~ /^[0-9]+$/ && index($2, ask) == 1 { if (since != "" && $1 + 0 >= since + 0) after = 1 }
    $1 ~ /^[0-9]+$/ && index($2, head) == 1 { n++; if (since != "" && $1 + 0 >= since + 0) after = 1 }
    END { printf "%d\t%s\n", n, (after ? "yes" : "no") }'
}

# refused_builders KIND: "yes" when only a person can take the step (a database change to run, a release already out).
refused_builders() {
  case "$1" in migration|release-out) echo yes ;; *) echo no ;; esac
}

# refused_owed NUMBER KIND ASKS AFTER WAITS WORDS: what the drive does for one refused change. ASKS and AFTER are
# refused_asks' two fields; WAITS is "yes" when an issue the change closes already waits on the builder. Prints
# "fix-refused NUMBER: WORDS" (send one agent), "refused-ask NUMBER: WORDS" (two were sent and the queue still
# refuses: ask the builder), or nothing (the builder's step, an agent already sent for this refusal, or an ask out).
refused_owed() {
  [ -n "$1" ] && [ -n "$2" ] || return 0
  [ "$(refused_builders "$2")" = no ] || return 0
  [ "$5" != yes ] || return 0
  [ "$4" != yes ] || return 0
  if [ "${3:-0}" -ge "$REFUSED_TRIES" ]; then echo "refused-ask $1: $6"; else echo "fix-refused $1: $6"; fi
}

# refused_asked_comment WORDS: the one comment left on the change when its agent is sent, so the next look reads it as
# sent until the queue refuses a newer push. WORDS is the queue's own note, the agent's brief.
refused_asked_comment() {
  printf '%s, so an agent was sent to take the step that fixes it. %s The queue tries it again after the agent pushes.\n' "$REFUSED_ASKED" "$1"
}

# refused_ask_body TITLE WORDS: the ask left on the change's issue once two agents could not get it landed, in the shape
# every ask takes: what happened, the question on one line, numbered choices, one recommended for the builder's benefit.
refused_ask_body() {
  printf '%s “%s”, and the queue still will not land it. %s\n\nWho should take the step that lets this change land?\n\n1. I will: you take the step yourself, and the queue lands the change on its next look. Recommended. Two agents could not do it, so your own hand gets it landed soonest.\n2. One more agent: your drive sends a third agent with the same step to take.\n' "$REFUSED_ASK_HEAD" "$1" "${2%% What the queue saw:*}"
}
