#!/bin/sh
# A fix agent never ends with work only in its own checkout (#2260). When the push to the change's branch is refused, it
# pushes the commit to a side branch named for the change and says in one comment what the push waits on, as a thing with
# a number. The drive merges the side branch into the change's branch when that lands (fix-side.sh, no model). Pure: text
# in, text out. Sourced by fix-side.sh and fix-owed.sh.

# fix_side_branch PR: the side branch's name. Never `issue-...`, so the claim does not read it as work, and never a branch
# the queue lands.
fix_side_branch() { printf 'fixside/pr-%s\n' "$1"; }

# fix_push_refusal_kind TEXT: check when the project's own check before a push refused it, github when GitHub did, else
# unknown. The local check names itself in its words; GitHub's refusals come back from the remote.
fix_push_refusal_kind() {
  if printf '%s\n' "$1" | grep -Eiq 'require-local-checks|checks-local|check before a push|refused the push|hook (error|declined|blocked)|PreToolUse|pre-push'; then echo check
  elif printf '%s\n' "$1" | grep -Eiq '^remote:|\[remote rejected\]|protected branch|non-fast-forward|\(fetch first\)|permission denied|403|rate limit'; then echo github
  else echo unknown; fi
}

# fix_refusal_words KIND: the push refusal in plain words, for the note.
fix_refusal_words() {
  case "$1" in
    check) echo "the project's own check before a push refused it" ;;
    github) echo "GitHub refused the push" ;;
    *) echo "the push was refused" ;;
  esac
}

# fix_side_note PR KIND WAITS: the one comment a fix agent leaves when its push is refused. WAITS is the number of the issue or
# pull request the push waits on. The first line is the marker fix-side.sh reads.
fix_side_note() {
  printf 'Fix waits: #%s | side: %s\n' "$3" "$(fix_side_branch "$1")"
  printf '<!-- sipnship-fix-waits %s -->\n' "$3"
  printf 'My fix for this change is finished and pushed to the side branch %s, because %s. It waits on #%s. When that lands, the drive merges the side branch into this change'"'"'s branch with no agent; if that fails, a fix agent is asked again, starting from the side branch.\n' "$(fix_side_branch "$1")" "$(fix_refusal_words "$2")" "$3"
}

# fix_side_waits COMMENTS: the number the newest "Fix waits:" line names, from COMMENTS (comment bodies, newest last, a
# status note's entries too: left_comment_lines), or nothing. A status note drops its oldest words and keeps their hidden
# marks, so the mark is read when no line is left (#5754).
fix_side_waits() {
  fsw=$(printf '%s\n' "$1" | tr -d '\r' | sed -n 's/^Fix waits: *#\([0-9][0-9]*\).*/\1/p' | tail -n 1)
  [ -n "$fsw" ] || fsw=$(printf '%s\n' "$1" | tr -d '\r' | sed -n 's/.*<!-- sipnship-fix-waits \([0-9][0-9]*\) -->.*/\1/p' | head -n 1)
  [ -z "$fsw" ] || printf '%s\n' "$fsw"
}

# fix_side_failed_note SIDE: the one comment left when the side branch could not be merged; fix_side_failed COMMENTS says
# whether it is there (yes or no), so the merge is tried once and the fix agent takes over from the side branch.
fix_side_failed_note() { printf 'Fix side failed: the fix on %s could not be merged into this change'"'"'s branch on its own, so a fix agent is asked, starting from that side branch.\n<!-- sipnship-fix-side-failed -->\n' "$1"; }
fix_side_failed() { if printf '%s\n' "$1" | grep -qE '^Fix side failed:|<!-- sipnship-fix-side-failed -->'; then echo yes; else echo no; fi; }

# fix_side_action PR_STATE WAITS_STATE: what to do for a side branch. PR_STATE is open, closed or merged (the change's);
# WAITS_STATE open, closed, merged or none (what its note names; none when it names nothing or cannot be read).
#   remove: the change landed or closed, so the side branch goes; merge: what it waits on landed; wait: still waiting.
fix_side_action() {
  case "$1" in merged|closed) echo remove; return 0 ;; esac
  case "$2" in closed|merged) echo merge ;; none) echo merge ;; *) echo wait ;; esac
}

# A change the queue set aside for a conflict with main gets an agent by itself (#3379). The queue says so once on the
# change for each head commit it could not take ("Cannot land: it changes the same lines as main ...", ending with the
# hidden mark "<!-- merge-queue:unstick clash SHA -->"), and labels it blocked; a clash a plain merge with main settles
# has no such note, since the queue's own update step merges main in. Pure: text in, text out.

# conflict_note_of COMMENTS SHA: COMMENTS one comment a line, "EPOCH<TAB>BODY" with the body's line breaks made spaces.
# The queue's newest clash note for head commit SHA, as "EPOCH<TAB>WORDS" (the note before its mark), or nothing. A note
# for an older head is not read: the push since may have settled it, and the next drain says if not.
conflict_note_of() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v sha="$2" '
    $1 ~ /^[0-9]+$/ && index($2, "<!-- merge-queue:unstick clash ") > 0 {
      body = $2; for (i = 3; i <= NF; i++) body = body "\t" $i
      p = index(body, "<!-- merge-queue:unstick clash "); split(substr(body, p + 31), w, " ")
      if (sha == "" || w[1] != sha) next
      words = substr(body, 1, p - 1); gsub(/^[ \t]+|[ \t]+$/, "", words)
      if ($1 + 0 >= at + 0) { at = $1; said = words }
    }
    END { if (said != "") printf "%s\t%s\n", at, said }'
}

# conflict_asked COMMENTS SINCE: "yes" when a "Fix agent asked" comment came at or after SINCE (the clash note's time).
conflict_asked() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v since="$2" '
    $1 ~ /^[0-9]+$/ && index($2, "Fix agent asked") == 1 && $1 + 0 >= since + 0 { y = 1 }
    END { print (y ? "yes" : "no") }'
}

# conflict_owed NUMBER WORDS ASKED LIVE: what the drive does for one change set aside for a conflict. Prints
# "fix-conflict NUMBER: WORDS" (send one agent, the queue's own words as its brief) or nothing: an agent already
# asked since the note (ASKED yes), or somebody still on it (LIVE yes).
conflict_owed() {
  [ -n "$1" ] && [ -n "$2" ] || return 0
  [ "$3" != yes ] || return 0
  [ "$4" != yes ] || return 0
  echo "fix-conflict $1: $2"
}

# conflict_replaced N CLOSES LANDED: a conflicting change whose work already landed gets no agent (#5503). CLOSES the
# issues the change closes, comma separated; LANDED one "ISSUE<TAB>CHANGE" a line for each of them that is closed and was
# closed by a change that landed. When every issue has one, prints "fix-replaced N: WORDS", the plain words and how the
# change is ended; otherwise, or for a change that closes nothing, nothing.
conflict_replaced() {
  cr_by=""
  for cr_i in $(printf '%s' "$2" | tr ',' ' '); do
    cr_c=$(printf '%s\n' "$3" | tr -d '\r' | awk -F'\t' -v i="$cr_i" '$1 == i && $2 != "" { print $2; exit }')
    [ -n "$cr_c" ] || return 0
    case " $cr_by " in *" #$cr_c "*) ;; *) cr_by="${cr_by:+$cr_by }#$cr_c" ;; esac
  done
  [ -n "$cr_by" ] || return 0
  cr_by=$(printf '%s' "$cr_by" | sed 's/ /, /g')
  echo "fix-replaced $1: this change has been replaced: everything it set out to do already landed in $cr_by, so no agent is sent. Close it with a comment naming what landed (sh scripts/worktrees.sh close $1 \"replaced by $cr_by, which landed\")."
}

# conflict_asked_comment WORDS: the one comment left when the agent is sent, starting "Fix agent asked" so the service
# counts it and the next look reads it as sent until the queue notes a newer head.
conflict_asked_comment() {
  printf 'Fix agent asked: the queue set this change aside for a conflict with main, and nobody is on it, so an agent was sent to merge main in and fix it. %s\n' "$1"
}

# agent_signs COMMENTS: COMMENTS "EPOCH<TAB>BODY" a line, from a change or its issue. Prints "LEFT<TAB>HEARD": LEFT the
# time of the newest sign an agent ended ("Claim released: ..." or the note an agent leaves when it cannot stay for its
# checks), HEARD the time of the newest sign one was working (those, and "Claim: ..."); either empty when none.
agent_signs() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' '
    $1 !~ /^[0-9]+$/ { next }
    index($2, "Claim: ") == 1 { if ($1 + 0 > heard) heard = $1 + 0 }
    index($2, "Claim released: ") == 1 || index($2, "The agent that opened this change is leaving") == 1 { if ($1 + 0 > left) left = $1 + 0; if ($1 + 0 > heard) heard = $1 + 0 }
    END { printf "%s\t%s\n", (left > 0 ? left : ""), (heard > 0 ? heard : "") }'
}

# agent_on_it LEFT HEARD NOW [MINUTES]: "yes" only while an agent is working the issue or change. An agent that left
# (LEFT at or after HEARD), or one not heard from for MINUTES (default 15), is nobody. HEARD is the newest of the
# agent's last sign and the change's last push, epoch seconds; a value that is not a number is nothing heard.
agent_on_it() {
  case "${2:-}" in ''|*[!0-9]*) echo no; return 0 ;; esac
  case "${1:-}" in ''|*[!0-9]*) ;; *) [ "$1" -lt "$2" ] || { echo no; return 0; } ;; esac
  if [ $(( $3 - $2 )) -lt $(( ${4:-15} * 60 )) ]; then echo yes; else echo no; fi
}

# send_agent_answer ON_IT PLAIN: the drive's answer to a "send an agent" press, decided before anything is said, so the
# card never reads "Sending an agent" for one that is not coming. ON_IT is agent_on_it's word; PLAIN the reason in plain
# words when one is on it. Prints the answer's last part: "sent" or "not-sent: PLAIN".
send_agent_answer() {
  if [ "$1" = yes ]; then echo "not-sent: ${2:-an agent is already working on it}"; else echo sent; fi
}

# findings_of COMMENTS PUSHED: a paused change a reader sent back with findings is the agent's turn (#4087), whatever its
# checks say. COMMENTS one comment a line, "EPOCH<TAB>BODY" with the body's line breaks made spaces. Prints
# "EPOCH<TAB>WORDS" for the newest note that begins "Findings:" (the plain list of what to mend) and is newer than the
# change's last push PUSHED (epoch; a push since means it was mended and wants reading again), or nothing.
findings_of() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v pushed="${2:-0}" '
    $1 ~ /^[0-9]+$/ && tolower($2) ~ /^[ ]*findings:/ {
      body = $2; for (i = 3; i <= NF; i++) body = body "\t" $i
      sub(/^[ ]*[Ff][Ii][Nn][Dd][Ii][Nn][Gg][Ss]:[ ]*/, "", body)
      if ($1 + 0 > pushed + 0 && $1 + 0 >= at + 0) { at = $1; said = body }
    }
    END { if (said != "") printf "%s\t%s\n", at, said }'
}

# findings_owed N FINDING ASKED SOMEBODY: the line "fix-findings N: WORDS" when a paused change has findings (findings_of's
# line FINDING), no "Fix agent asked" note is newer than them (ASKED, an epoch or nothing), and nobody reads as on it
# (SOMEBODY is yes or no). The agent is given the change, its branch and the notes since its last commit.
findings_owed() {
  [ -n "$1" ] && [ -n "$2" ] || return 0
  [ "$4" != yes ] || return 0
  [ -z "$3" ] || [ "$3" -lt "$(printf '%s' "$2" | cut -f1)" ] || return 0
  echo "fix-findings $1: $(printf '%s' "$2" | cut -f2-)"
}

# not_sent_reason KIND DETAIL: the plain reason a Send an agent answer gives when none could be sent (#4087), never bare.
# KIND: busy (no agent is free), limit (the round's limit), claimed (a claim another agent holds), branch (the change's
# branch is missing). DETAIL is the number or name the words carry, or nothing.
not_sent_reason() {
  case "$1" in
    busy) echo "no agent is free right now, so none could be sent; ask again in a few minutes" ;;
    limit) echo "the round is at its limit of ${2:-its} agents at once, so none could be sent until one finishes" ;;
    claimed) echo "another agent holds a claim on it${2:+ ($2)}, so a second one was not sent" ;;
    branch) echo "its branch is missing, so there is nothing for an agent to work on" ;;
    *) echo "${2:-it could not be started}" ;;
  esac
}

# findings_unit LINE TITLE FILES: the plan's unit for a paused change sent back with findings (#5121), from findings_owed's
# line ("fix-findings N: WORDS"): work that can move, as "unit<TAB>N<TAB>TITLE<TAB><TAB>FILES". Nothing for any other line.
findings_unit() {
  case "$1" in "fix-findings "[0-9]*": "*) ;; *) return 0 ;; esac
  fu_n=${1#fix-findings }; fu_n=${fu_n%%:*}
  printf 'unit\t%s\t%s\t\t%s\n' "$fu_n" "$2" "$3"
}

# findings_ahead UNITS FINDINGS: UNITS (unit lines) with the ones carrying an issue of FINDINGS (numbers, space separated)
# first, ahead of new work in the same area, the rest in their order (#5121). A change sent back is never counted stalled:
# it is listed here as a unit that moves.
findings_ahead() {
  printf '%s\n' "$1" | awk -F'\t' -v f=" $2 " '
    $1 == "unit" && index(f, " " $2 " ") { a[++na] = $0; next }
    NF { b[++nb] = $0 }
    END { for (i = 1; i <= na; i++) print a[i]; for (i = 1; i <= nb; i++) print b[i] }'
}

# pauser_note LOGIN PR COMMENTS: when the agent has pushed the mended change, one comment tells whoever paused it so it can
# be read again and released (#5121). COMMENTS are the change's comments, one body a line. Prints the note, or nothing when no
# one is known or the pauser was already told for this change.
pauser_note() {
  [ -n "$1" ] || return 0
  printf '%s\n' "$3" | grep -qF "mended-read-again: $2 -->" && return 0
  printf '@%s the findings you sent this change back with are mended and pushed. It can be read again and released.\n<!-- mended-read-again: %s -->\n' "$1" "$2"
}
