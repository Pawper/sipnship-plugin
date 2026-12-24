#!/bin/sh
# The ask a script leaves on the issue a held pull request closes: held_ask
# and its helpers. Split out of ask-lib.sh, which sources this file at its
# own end (so a caller that sources only ask-lib.sh still gets held_ask),
# because ask-lib.sh had reached its line limit (scripts/ci/hotspots.txt).
# Needs $ASK_NEXT, set by ask-lib.sh. Sourced by the drive's stale-lib.sh and
# the queue's settle.sh. Pure.

# The hidden line that marks a script's ask about one held pull request, so the
# same ask is never left twice. HTML comments are never read as the ask.
held_ask_mark() { printf '<!-- sipnship-held-ask #%s -->' "$1"; }

# held_reason_category < COMMENTS
# COMMENTS are one or more comment bodies, parted by $ASK_NEXT (ask_verdict's
# convention; newest first reads the newest stated reason). A change's one status note (the
# comment beginning "<!-- sipnship-status -->") holds many notes, newest on top:
# each of its entries is read as a note of its own. "Only a change
# the owner must read is held for a read" (specs/022-asks): a new or amended
# design, a change to prices, policy or what is asked of users, or one whose
# issue says the owner wants to read it. The first two are told apart at the
# call site (a design is read by reads_held, from the change's own files and
# words); this reads the third and fourth kinds from the newest comment whose
# own first line states why it is held ("Held for", "Held because" or "Why it
# is held", specs/022-asks' "Why it is held, when nothing asks"): "policy"
# when that comment names prices, pricing, a policy or what is asked of
# users or builders, else "read". Nothing when no comment states a reason.
held_reason_category() {
  awk -v next_line="$ASK_NEXT" '
    function trim(s) { gsub(/^[ \t]+|[ \t]+$/, "", s); return s }
    function flush(   n, k, l, first, low) {
      if (body == "") return
      n = split(body, L, "\n"); first = ""
      # An earlier entry of a status note starts with its own time in bold, which is not what it says.
      for (k = 1; k <= n; k++) { l = trim(L[k]); if (l != "" && !(note && l ~ /^\*\*[^*]*[0-9]:[0-9][0-9][^*]*\*\*$/)) { first = l; break } }
      if (found == "" && tolower(first) ~ /^(held for|held because|why it is held)/) {
        low = tolower(body)
        found = (low ~ /(price|prices|pricing|subscription|policy|policies|terms of service|privacy policy|what is asked of (users|builders))/) ? "policy" : "read"
      }
    }
    { sub(/\r$/, "") }
    $0 == next_line { flush(); body = ""; note = 0; next }
    body == "" && $0 == "<!-- sipnship-status -->" { note = 1; next }
    note && /^<!-- sipnship-entry .* -->$/ { flush(); body = ""; next }
    { body = (body == "" ? $0 : body "\n" $0) }
    END { flush(); print found }
  '
}

# held_ask NUMBER TITLE URL [CATEGORY]
# The ask a script leaves on the issue a held pull request closes: what is held,
# named by its title as a link, then the decision that follows reading it.
# CATEGORY, a short word its one caller already knows (empty when it does
# not), is which of the three a change is ever rightly held for
# (specs/022-asks' "Only a change the owner must read is held for a read"):
# "design" (a new or amended design, from reads_held), "policy" (a change to
# prices, policy or what is asked of users) or "read" (the issue or pull
# request says the owner wants to read it, with no more specific reason;
# both from held_reason_category). The first sentence names it in plain
# words, so the owner knows why, not only that, they are asked; empty, or
# any other word, keeps the plain sentence, for a hold with no known reason.
held_ask() {
  held_ask_mark "$1"; printf '\n'
  case "${4:-}" in
    design) printf 'A new or amended design is held for your read before it goes into your project: [%s](%s).' "$2" "$3" ;;
    policy) printf 'A change to prices, policy or what is asked of users is held for your read before it goes into your project: [%s](%s).' "$2" "$3" ;;
    read) printf 'This issue says you want to read it before it goes into your project: [%s](%s).' "$2" "$3" ;;
    *) printf 'A change your agent finished is held for your read before it goes into your project: [%s](%s).' "$2" "$3" ;;
  esac
  printf ' It is a pull request (#%s): the proposed change, with what it does and why. The work that comes after it waits until you say.\n\n' "$1"
  printf 'Should this change go into your project?\n\n'
  printf '1. Approve it: it goes in with the next landing. Recommended, so the work that comes after it can start.\n'
  printf '2. Ask for changes: say what to change, and your agent makes it before anything goes in.\n'
}
