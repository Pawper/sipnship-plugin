#!/bin/sh
# What one drive look may cost (#3362, specs/025-drive-wake). A look that finds nothing moved since the last
# quiet one spends nothing but three conditional reads (GitHub answers an unchanged one with a 304, which
# counts against nothing), and a look keeps a ceiling for the hour so it never takes what agents and the
# queue need. The decision is pure; look-gate.sh reads the facts and keeps the last quiet look's mark.

# look_gate_decide PREV_FP NOW_FP PREV_AT NOW REMAINING DRIVE_SPENT
# PREV_FP/PREV_AT: the fingerprint and time (epoch) of the last look that ended with nothing to start;
# NOW_FP: the fingerprint read now (empty when it was not read or could not be); REMAINING: REST requests left this
# hour (empty when unknown); DRIVE_SPENT: what the drive spent of the hour so far. Prints "VERDICT<TAB>WHY":
#   skip   the look is not taken: the hour is nearly spent (LOOK_GATE_STOP, default 1000 left), or nothing moved
#          since the last quiet look, which was less than LOOK_GATE_MAX_AGE (default 2700) seconds ago
#   light  the look reads less (the quick check, no plan): fewer than LOOK_GATE_LIGHT (default 2000) left, or
#          the drive has spent LOOK_GATE_CEILING (default 1500) of the hour already
#   go     the look is taken as asked
look_gate_decide() {
  lg_rem=$5; lg_spent=${6:-0}
  case "$lg_rem" in ''|*[!0-9]*) lg_rem="" ;; esac
  case "$lg_spent" in ''|*[!0-9]*) lg_spent=0 ;; esac
  if [ -n "$lg_rem" ] && [ "$lg_rem" -lt "${LOOK_GATE_STOP:-1000}" ]; then
    printf 'skip\tGitHub has %s requests left this hour, so your drive leaves them to your agents and the queue until it returns\n' "$lg_rem"; return 0
  fi
  if [ -n "$2" ] && [ "$2" = "$1" ]; then
    case "$3:$4" in
      *[!0-9:]*|:*|*:) ;;
      *) if [ $(( $4 - $3 )) -ge 0 ] && [ $(( $4 - $3 )) -lt "${LOOK_GATE_MAX_AGE:-2700}" ]; then
           printf 'skip\tnothing changed since the last look %d minutes ago: no issue, change, check or main moved\n' $(( ($4 - $3) / 60 )); return 0
         fi ;;
    esac
  fi
  if [ -n "$lg_rem" ] && [ "$lg_rem" -lt "${LOOK_GATE_LIGHT:-2000}" ]; then
    printf 'light\tGitHub has %s requests left this hour, so this look reads less\n' "$lg_rem"; return 0
  fi
  if [ "$lg_spent" -ge "${LOOK_GATE_CEILING:-1500}" ]; then
    printf 'light\tthe drive has used %s requests this hour, its share, so this look reads less\n' "$lg_spent"; return 0
  fi
  printf 'go\tsomething changed, or no quiet look is on record\n'
}

# look_gate_drive_spent LOG NOW
# What the drive spent in the hour before NOW, from budget_history_add's log: its counted calls (C lines of
# kind drive) and the hour's change measured around each model look (N lines, which the look records itself).
look_gate_drive_spent() {
  [ -f "$1" ] || { echo 0; return 0; }
  awk -F'\t' -v now="$2" '
    $1 == "C" && $3 == "drive" && now - $2 >= 0 && now - $2 < 3600 { n++ }
    $1 == "N" && $3 == "drive-look" && now - $2 >= 0 && now - $2 < 3600 { n += $4 }
    END { print n + 0 }' "$1"
}

# look_gate_state_read FILE: "FP<TAB>EPOCH" of the last quiet look, or a tab alone.
look_gate_state_read() {
  if [ -f "$1" ]; then head -n 1 "$1" | tr -d '\r'; else printf '\t\n'; fi
}
