#!/bin/sh
# Looks cut short on a busy computer (specs/030-plugin-wake, #5923). A look whose approval ran out of time starts
# nothing, and the next one would spend the same minutes the same way. So the look after it carries on: it does not
# plan again, and gives the approval of the round already proposed the plan's time. Three looks cut short in a row are
# said, with since when. Kept in .scratch/drive/short-looks.tsv, "SINCE<TAB>COUNT<TAB>NEXT". Sourced by wake-check.sh.

SHORT_LOOKS_FILE=.scratch/drive/short-looks.tsv

# short_looks_next STATE APPROVAL_CUT PLAN_CUT CAUGHT_UP NOW: the state after a look (STATE the one before it). A look
# cut short adds one; one that caught up and finished keeps the count, since it did not plan; a whole look clears it.
# NEXT is "catch" after an approval cut in a look that planned, never twice running, so planning still happens. Pure.
short_looks_next() {
  printf '%s\n' "$1" | awk -F'\t' -v a="$2" -v p="$3" -v c="$4" -v now="$5" '
    NR == 1 { since = $1; n = $2 + 0 }
    END {
      if (a == "yes" || p == "yes") printf "%s\t%d\t%s\n", (n > 0 ? since : now), n + 1, (a == "yes" && c != "yes" ? "catch" : "plan")
      else if (c == "yes" && n > 0) printf "%s\t%d\tplan\n", since, n
    }'
}

# What a cut look read is also left outside the checkout (#7366): a CI runner's checkout removes .scratch/ before the
# next look, which then started over every time. Kept by repository under the plugin's home folder, for half an hour.
short_looks_carry_dir() {
  sc_url=$(git config --get remote.origin.url 2>/dev/null); [ -n "$sc_url" ] || return 1
  sc_key=$(printf '%s' "$sc_url" | cksum)
  printf '%s/look-carry/%s' "${SIPNSHIP_HOME:-${HOME:-.}/.sipnship}" "${sc_key%% *}"
}

# short_looks_carry_save: keeps the state and the finished plan while the next look is to catch up; else drops them.
short_looks_carry_save() {
  sc_d=$(short_looks_carry_dir) || return 0
  if [ "$(cut -f3 "$SHORT_LOOKS_FILE" 2>/dev/null | head -n 1)" = catch ] && [ -s .scratch/drive/plan-last.txt ]; then
    mkdir -p "$sc_d" && cp .scratch/drive/plan-last.txt "$sc_d/plan-last.txt" && cp "$SHORT_LOOKS_FILE" "$sc_d/short-looks.tsv"
  else rm -f "$sc_d/short-looks.tsv" "$sc_d/plan-last.txt"; fi 2>/dev/null || :
}

# short_looks_carry_take: puts them back where this checkout has none, or only an older one.
short_looks_carry_take() {
  sc_d=$(short_looks_carry_dir) || return 0
  [ -n "$(find "$sc_d/short-looks.tsv" -mmin "-${CARRY_LOOK_MINUTES:-30}" 2>/dev/null)" ] && [ -s "$sc_d/plan-last.txt" ] || return 0
  [ ! -f "$SHORT_LOOKS_FILE" ] || [ "$sc_d/short-looks.tsv" -nt "$SHORT_LOOKS_FILE" ] || return 0
  mkdir -p .scratch/drive && cp "$sc_d/plan-last.txt" .scratch/drive/plan-last.txt && cp "$sc_d/short-looks.tsv" "$SHORT_LOOKS_FILE"
}

# unstarted_why_keep WHY: why this look sent no agent, for the next round's note to say (#7364's looks said nothing): in
# the checkout and outside it, since a runner's checkout removes .scratch/ before the look that says it. Empty drops it.
unstarted_why_keep() {
  uk_d=$(short_looks_carry_dir) || uk_d=""
  for uk_f in .scratch/drive/unstarted-why.txt ${uk_d:+"$uk_d/unstarted-why.txt"}; do
    if [ -n "$1" ]; then mkdir -p "${uk_f%/*}" && printf '%s\n' "$1" | tr '|\r\n' '/  ' > "$uk_f"; else rm -f "$uk_f"; fi 2>/dev/null || :
  done
}

# unstarted_why_read: what the last look kept, no older than two hours; empty with none.
unstarted_why_read() {
  uk_d=$(short_looks_carry_dir) || uk_d=""
  for uk_f in .scratch/drive/unstarted-why.txt ${uk_d:+"$uk_d/unstarted-why.txt"}; do
    [ -z "$(find "$uk_f" -mmin -120 2>/dev/null)" ] || { sed 's/ *$//' "$uk_f" | head -n 1; return 0; }
  done
}

# short_looks_catch_up: "yes" when this look carries on from the last one: its approval was cut, and a finished plan
# is kept to stand in for planning again.
short_looks_catch_up() {
  short_looks_carry_take 2>/dev/null
  if [ "$(cut -f3 "$SHORT_LOOKS_FILE" 2>/dev/null | head -n 1)" = catch ] && [ -s .scratch/drive/plan-last.txt ]; then echo yes; else echo no; fi
}

# short_looks_words STATE: what is said once three looks running were cut short, with since when; nothing before that.
short_looks_words() {
  sl_n=$(printf '%s' "$1" | cut -f2)
  case "$sl_n" in ''|*[!0-9]*) return 0 ;; esac
  [ "$sl_n" -ge 3 ] || return 0
  sl_at=$(printf '%s' "$1" | cut -f1)
  sl_since=$(date -d "@$sl_at" '+%A %-I:%M %p' 2>/dev/null || date -r "$sl_at" '+%A %-I:%M %p' 2>/dev/null)
  printf 'this computer has been too busy to finish the last %s looks for work, since %s, so approved work starts late; restarting the computer is recommended\n' "$sl_n" "$sl_since"
}

# short_looks_record APPROVAL_CUT PLAN_CUT CAUGHT_UP: keeps what this look did and prints the "stall:" line when one
# is owed. The line is added to the round the Work tab shows when it names no stall yet, and published by HERE's script.
short_looks_record() {
  mkdir -p .scratch/drive 2>/dev/null
  sl_state=$(short_looks_next "$(cat "$SHORT_LOOKS_FILE" 2>/dev/null)" "$1" "$2" "$3" "$(date +%s)")
  printf '%s\n' "$sl_state" > "$SHORT_LOOKS_FILE" 2>/dev/null || true
  short_looks_carry_save
  sl_words=$(short_looks_words "$sl_state")
  [ -n "$sl_words" ] || return 0
  [ "$1" = yes ] || [ "$2" = yes ] || return 0
  echo "stall: $sl_words"
  [ -f .scratch/drive/round.txt ] && ! grep -q '^stall:' .scratch/drive/round.txt 2>/dev/null || return 0
  printf 'stall: %s\n' "$sl_words" >> .scratch/drive/round.txt
  sl_areas=.claude/areas.txt; [ -f "$sl_areas" ] || sl_areas=.scratch/drive/areas-guessed.txt
  WAKE_PRE_SECONDS=100000 look_step "saying that looks are cut short" 30 "${WAKE_PUBLISH:-$here/publish-round.sh}" --areas "$sl_areas" .scratch/drive/round.txt >/dev/null 2>&1
}
