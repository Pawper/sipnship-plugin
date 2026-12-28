#!/bin/sh
# The ask a script leaves on the issue a held pull request closes: held_ask
# and its helpers. Split out of ask-lib.sh, which sources this file at its
# own end (so a caller that sources only ask-lib.sh still gets held_ask),
# because ask-lib.sh had reached its line limit (scripts/ci/hotspots.txt).
# Also when each note was said: a question added to a status note counts from
# the time of its own entry, never from when the note was first written
# (ask_newest_first, ask_marked_at).
# Needs $ASK_NEXT, set by ask-lib.sh. Sourced by the drive's plan, the queue's
# settle.sh, the ask audit and the state-label hook. Pure.

# The --jq for an issue's comments, oldest first, as GitHub lists them, with
# each one's times on a line before it: what ask_timed reads.
ASK_COMMENTS_JQ='.[] | "--- comment \(.created_at) \(.updated_at // .created_at) ---", .body'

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

# ask_newest_first [SINCE [SLACK]] < COMMENTS (ASK_COMMENTS_JQ's output)
# The notes said at SINCE or later (SLACK seconds earlier still counts), newest
# first, parted by $ASK_NEXT, for ask_check. SINCE is GitHub's UTC time or
# seconds; with none, every note.
ask_newest_first() { ask_timed "${1:-}" "${2:-0}" ""; }

# ask_marked_at MARK < COMMENTS: when the newest note holding MARK was said, in
# seconds, or nothing.
ask_marked_at() { ask_timed "" 0 "$1"; }

# The one reader of the times. A comment was said when it was written. A status
# note holds many entries: its newest was said when the note was last edited,
# and each earlier one as long before that as its own stamp is before the
# newest one's. The stamps are the builder's local time with no year, so only
# the difference between two of them is read, never a zone. Text with no times
# line is kept, whatever SINCE says.
ask_timed() {
  awk -v since="$1" -v slack="$2" -v mark="$3" -v next_line="$ASK_NEXT" '
    function days(y, m, d,   era, yoe, doy) {
      if (m <= 2) y--
      era = int(y / 400); yoe = y - era * 400
      doy = int((153 * (m > 2 ? m - 3 : m + 9) + 2) / 5) + d - 1
      return era * 146097 + yoe * 365 + int(yoe / 4) - int(yoe / 100) + doy - 719468
    }
    function epoch(s) {
      if (s ~ /^[0-9]+$/) return s + 0
      return days(substr(s, 1, 4) + 0, substr(s, 6, 2) + 0, substr(s, 9, 2) + 0) * 86400 + substr(s, 12, 2) * 3600 + substr(s, 15, 2) * 60 + substr(s, 18, 2)
    }
    # A stamp such as "Nov 5, 3:00 PM" in seconds within the year Y, or -1.
    function wall(w, y,   m, p, d, h) {
      if (w !~ /^[A-Z][a-z][a-z] [0-9]+, [0-9]+:[0-9][0-9]/) return -1
      m = index("JanFebMarAprMayJunJulAugSepOctNovDec", substr(w, 1, 3))
      if (!m) return -1
      split(substr(w, 5), p, /[^0-9]+/); d = p[1]; h = p[2] % 12
      if (w ~ /PM[ \t]*$/) h += 12
      return days(y, (m + 2) / 3, d) * 86400 + h * 3600 + substr(p[3], 1, 2) * 60
    }
    function add(text, t) { n++; body[n] = text; at[n] = t }
    function flush(   k, i, L, e, stamp, text, y, newest, w, gap, t) {
      if (!open) return
      open = 0
      k = split(all, L, "\n")
      if (L[1] != "<!-- sipnship-status -->") { add(all, made); return }
      e = 0
      for (i = 2; i <= k; i++) {
        if (L[i] ~ /^<!-- sipnship-entry .* -->$/) {
          stamp[++e] = substr(L[i], 21, length(L[i]) - 24); text[e] = ""; continue
        }
        # The fold around the earlier entries, and the time each one shows, are no note words.
        if (!e || L[i] ~ /^<!-- sipnship-earlier(-end)? -->$/ || L[i] ~ /^<\/?details>/ || L[i] == "**" stamp[e] "**") continue
        if (text[e] != "" || L[i] != "") text[e] = text[e] L[i] "\n"
      }
      if (!e) { add(all, made); return }
      y = substr(edited_iso, 1, 4) + 0
      newest = wall(stamp[1], y)
      for (i = e; i >= 1; i--) {
        t = made
        if (i == 1) t = edited
        else {
          w = wall(stamp[i], y)
          if (w >= 0 && newest >= 0) {
            gap = newest - w
            # A stamp far past the newest one is from the year before; an hour past is the clock going back.
            if (gap < -3600) gap += 365 * 86400
            t = edited - (gap > 0 ? gap : 0)
            if (t < made) t = made
          }
        }
        add(text[i], t)
      }
    }
    { sub(/\r$/, "") }
    /^--- comment [0-9-]+T[0-9:]+Z [0-9-]+T[0-9:]+Z ---$/ {
      flush(); open = 1; all = ""; first = 1
      made = epoch($3); edited_iso = $4; edited = epoch($4); next
    }
    { if (!open) { open = 1; first = 1; made = 9999999999; edited = made; all = "" }
      all = first ? $0 : all "\n" $0; first = 0 }
    END {
      flush()
      # Newest first; of two said at once, the one listed later.
      m = 0
      for (i = n; i >= 1; i--) {
        for (j = m; j >= 1 && at[ord[j]] < at[i]; j--) ord[j + 1] = ord[j]
        ord[j + 1] = i; m++
      }
      from = since == "" ? "" : epoch(since) - slack
      out = 0
      for (j = 1; j <= m; j++) {
        i = ord[j]
        if (mark != "") {
          if (!index(body[i], mark)) continue
          if (at[i] < 9999999999) printf "%d\n", at[i]
          exit
        }
        if (from != "" && at[i] < from) continue
        if (out++) print next_line
        print body[i]
      }
    }'
}
