#!/bin/sh
# The pure parts of ahead.sh, which anticipates a landing (specs/009-queue-requests, "The line for runners", rule 7):
# no calls, so the plugin suite holds each case. Sourced, never run.

# ahead_pairs ROWS NOW [SECONDS]: ROWS are "EPOCH<TAB>FIRST LINE" of bot comments; prints "L SHA N" for each change
# named by a "Queue ahead: #L SHA before #N ..." line no older than SECONDS (an hour), once each, grouped by landing.
ahead_pairs() {
  printf '%s\n' "$1" | awk -F'\t' -v now="$2" -v keep="${3:-3600}" '
    now - $1 > keep || $2 !~ /^Queue ahead: #[0-9]+ [0-9a-f]+ before( #[0-9]+)+ *$/ { next }
    { n = split($2, w, " "); pr = substr(w[3], 2); for (i = 6; i <= n; i++) { k = pr " " w[4] " " substr(w[i], 2); if (!(k in seen)) { seen[k] = 1; print k } } }'
}

# ahead_landing_ok "STATE<TAB>MERGED<TAB>HEAD<TAB>MERGEABLE" SHA FAILED: "yes" while the landing is still what was
# named: open, not merged, with no failed check and no conflict with main, on that head. FAILED is how many failed;
# MERGEABLE is GitHub's "true", "false" (conflicts) or "null" (not worked out yet, so the next look reads again).
# Unread is "no".
ahead_landing_ok() {
  alo_state=$(printf '%s' "$1" | cut -f1); alo_merged=$(printf '%s' "$1" | cut -f2)
  alo_mergeable=$(printf '%s' "$1" | cut -f4)
  [ "$(printf '%s' "$1" | cut -f3)" = "$2" ] || { echo no; return 0; }
  if [ "$alo_state" = open ] && [ "$alo_merged" = false ] && [ "$3" = 0 ] && [ "$alo_mergeable" = true ]; then echo yes; else echo no; fi
}

# ahead_landing_held "STATE<TAB>MERGED<TAB>HEAD<TAB>MERGEABLE<TAB>LABELS<TAB>HOLD_LINE<TAB>CLOSES": "yes" when the
# landing is held by a label or by its own "Queue: hold" line.
ahead_landing_held() {
  [ "$(printf '%s' "$1" | cut -f6)" != true ] || { echo yes; return 0; }
  case ",$(printf '%s' "$1" | cut -f5 | tr 'A-Z' 'a-z')," in *,queue:hold,*|*,hold,*|*,queue:paused,*|*,state:blocked,*) echo yes ;; *) echo no ;; esac
}

# ahead_waits LABELS (comma separated): "yes" when an issue with them waits on the builder.
ahead_waits() {
  case ",$(printf '%s' "$1" | tr -d '\r ' | tr 'A-Z' 'a-z')," in *,state:waiting-on-owner,*) echo yes ;; *) echo no ;; esac
}

# ahead_change_head "STATE<TAB>DRAFT<TAB>SAME_REPO<TAB>HEAD<TAB>LABELS": the head of a change an agent may merge
# into, or nothing: closed, a draft, from a fork, or set aside by a label.
ahead_change_head() {
  [ "$(printf '%s' "$1" | cut -f1-3)" = "$(printf 'open\tfalse\ttrue')" ] || return 0
  case ",$(printf '%s' "$1" | cut -f5 | tr 'A-Z' 'a-z')," in *,queue:hold,*|*,hold,*|*,queue:paused,*|*,state:blocked,*) return 0 ;; esac
  printf '%s' "$1" | cut -f4
}

# ahead_claim_issues "STATE<TAB>DRAFT<TAB>SAME_REPO<TAB>HEAD<TAB>LABELS<TAB>CLOSES" N: what an agent sent to change N
# claims, one a line: the issues it closes, or N itself when it closes none.
ahead_claim_issues() {
  aci=$(printf '%s' "$1" | cut -f6 | tr ',' ' ')
  printf '%s\n' ${aci:-$2}
}

# ahead_refused "LANDING FIELDS" "CHANGE FIELDS" "CHECKS": "yes" when the push would be refused: what the landing
# brings travels with the merge, and the check before the push reads only the receiving change's body, so a reason
# only the landing gives is not seen (#6373, #6387). Fields 8 to 11 of each say whether its body has a
# "Mock: unchanged," line (the screens check, CHECKS word "mock"), a "Design:" line and a "Parity:" line (the
# design check, "design"; a Design: line answers for both), and a "Deletes:" line (the delete check, "delete").
ahead_refused() {
  awk -F'\t' -v l="$1" -v c="$2" -v k=" $3 " 'BEGIN {
    split(l, a, "\t"); split(c, b, "\t")
    no = (k ~ / mock / && a[8] == "true" && b[8] != "true") \
      || (k ~ / design / && a[9] == "true" && b[9] != "true") \
      || (k ~ / design / && a[10] == "true" && b[10] != "true" && b[9] != "true") \
      || (k ~ / delete / && a[11] == "true" && b[11] != "true")
    print (no ? "yes" : "no") }'
}

# ahead_short SHA: the first eight characters, how a commit is named in the line and the note.
ahead_short() { printf '%.8s\n' "$1"; }

# ahead_asked NOTES SHA: "yes" once an agent was sent for this landing's commit.
ahead_asked() {
  if printf '%s\n' "$1" | grep '^Fix agent asked' | grep -q "$(ahead_short "$2")"; then echo yes; else echo no; fi
}

# ahead_asked_comment L SHA: the note the drive leaves on the change once it has sent the agent.
ahead_asked_comment() { echo "Fix agent asked: bringing this up to date ahead of #$1 ($(ahead_short "$2")), so its checks run once."; }

# ahead_line N L SHA: the line the look prints, the agent's brief.
ahead_line() {
  echo "bring-ahead $1: #$2 is about to land; merge its head $3 into this change and push, so its checks run once. A change also owed a fix gets this one agent for both: merge first, then fix, then push. Note for the change: $(ahead_asked_comment "$2" "$3")"
}
