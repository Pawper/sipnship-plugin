#!/bin/sh
# Pure helpers for rolling a standing issue (the drive's, the merge queue's or
# the audit's) over to a fresh one before GitHub's 2,500-comment cap, so
# nothing is ever caught posting to an issue that can take no more (#3107,
# #3103). GitHub's own words for the refusal are "Commenting is disabled on
# issues with more than 2500 comments"; this project moves well before that.
# Sourced by rollover.sh, which does the writing (gh); nothing here runs git
# or gh.

# ROLLOVER_THRESHOLD comments: when an issue has at least this many, it is
# near enough the cap to roll over now rather than wait for it. 2,200 is "a
# few hundred" short of GitHub's 2,500 (#3107's own words), and earlier than
# #3103's "say 2,400": the fuller issue's number stands, since both are built
# as one mechanism and an earlier rollover never costs a builder anything a
# later one would not.
ROLLOVER_THRESHOLD=${ROLLOVER_THRESHOLD:-2200}

# rollover_if_due GIVEN ISSUE COUNT LABEL HERE
# Not pure, unlike the rest of this file: runs rollover.sh (gh) in HERE's
# directory when GIVEN is "no" (the caller found ISSUE by its own label,
# never one a caller or a test named with its own flag), ISSUE is set and
# rollover_due COUNT is yes. Prints "ISSUE<TAB>COUNT" back, unchanged unless
# it moved (then the new issue, with COUNT empty so the caller reads it
# fresh); whatever rollover.sh itself said goes to stderr, so a caller that
# only keeps stdout still sees it on the console or in the tick's log.
rollover_if_due() {
  rid_issue=$2; rid_count=$3
  if [ "$1" = no ] && [ -n "$rid_issue" ] && [ "$(rollover_due "$rid_count")" = yes ]; then
    rid_msg=$(sh "$5/rollover.sh" --label "$4")
    echo "$rid_msg" >&2
    case "$rid_msg" in "rolled over: #"*) rid_issue=$(printf '%s' "$rid_msg" | sed -n 's/.*-> #//p'); rid_count="" ;; esac
  fi
  printf '%s\t%s\n' "$rid_issue" "$rid_count"
}

# rollover_due COUNT
# "yes" when COUNT (an issue's own comment count, as one REST read gives it)
# is at or past ROLLOVER_THRESHOLD; "no" for anything else, COUNT empty or
# not a number included (an issue not yet read is never treated as due).
rollover_due() {
  case "$1" in '' | *[!0-9]*) echo no; return 0 ;; esac
  [ "$1" -ge "$ROLLOVER_THRESHOLD" ] && echo yes || echo no
}

# rollover_old_body BODY NEW
# BODY is the old issue's own body text; NEW the new issue's number. Prints
# BODY with one line at its very top pointing to NEW, so a person who opens
# the old issue from a link or a search sees at once where the project
# continues; nothing below it is touched or removed.
rollover_old_body() {
  printf '**Moved to #%s.** This issue reached GitHub'"'"'s limit of 2,500 comments and can take no more; nothing here is lost, and the project continues on the issue above.\n\n---\n\n%s\n' "$2" "$1"
}

# rollover_new_body OLD
# The new issue's own starting body: a plain pointer back, so a person who
# lands on it from a notification knows at once why it exists.
rollover_new_body() {
  printf 'Continues #%s, which reached GitHub'"'"'s limit of 2,500 comments. Nothing is lost: its open round and any request still waiting on a reply were carried over as comments below.\n' "$1"
}

# carry_comments ROWS
# ROWS are "ID<TAB>BODY" lines, oldest first, each body already flattened to
# one line (the shape the drive's own readers already fetch: publish-round.sh's
# "rows", approval.sh's "comments"). Prints the bodies worth reposting on the
# new issue when the old one rolls over, oldest first, each ready to post as
# its own comment:
#   - the latest comment that carries a round (a sipnship-proposal marker,
#     running or proposed, whichever the old issue saw last): the new issue
#     picks up exactly the state the old one held (#3107);
#   - every "Queue request: ..." with no later "Queue answer: ..." for the
#     same request after it, in the order first asked: a reply or a press
#     still waiting for the drive is never stranded on a closed issue, only
#     answered late (#3103). A request kind with no textual answer of its
#     own (park, close-done, land-now, land-next, look-now, start-round) is
#     settled by the issue's or the round's own state instead, never by a
#     reply here, so it is carried whenever seen in the window read: a minor
#     repost of one already settled costs nothing, since the service
#     re-checks the real state before acting on it again.
carry_comments() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' '
    function body_of(line,   b) { b = line; sub(/^[^\t]*\t/, "", b); return b }
    function reqkey(b,   k) { k = b; sub(/^Queue (request|answer): /, "", k); sub(/ by .*/, "", k); sub(/:.*/, "", k); return k }
    {
      b = body_of($0)
      if (index(b, "sipnship-proposal {")) proposal = b
      else if (b ~ /^Queue request: /) { k = reqkey(b); if (!(k in order)) order[k] = ++n; req[k] = b }
      else if (b ~ /^Queue answer: /) delete req[reqkey(b)]
    }
    END {
      if (proposal != "") print proposal
      for (k in order) o[order[k]] = k
      for (i = 1; i <= n; i++) if ((o[i] in req)) print req[o[i]]
    }'
}
