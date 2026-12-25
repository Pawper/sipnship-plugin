#!/bin/sh
# An agent that built nothing says why as it releases its claim. Two of those reasons are read here (#3791): a fault
# of the start (the agent could not run commands), which is started again at once and is no round of the issue's; and
# a remainder it can name ("too large, remainder is the soil probe page"), which is written as a "Left:" note so the
# next plan carries it as its own piece (left-lib.sh). Pure, text in and text out; sourced by claim.sh.

# empty_round_fault WHY: "yes" when the agent never got to work on the issue at all, else "no".
empty_round_fault() {
  if printf '%s' "$1" | grep -qiE "(could not|cannot|can't|unable to) run (any )?(shell )?commands|no agent could start|cannot write to the worktrees folder|permission denied|(refused|denied)[a-z0-9 ,/-]{0,60}command|commands? [a-z ]{0,20}(was|were) (refused|denied)|(folder|directory) (is |was )?(not |un)writable|not writable by|(could not|cannot|can't|unable to) (make|create|write|write to|write in) (a |its |the |my )?(working |worktree )+(folder|directory)"; then echo yes; else echo no; fi
}

# empty_round_left WHY: what WHY names as the piece still to build ("remainder is X", "next piece: X", "Left: X"), or nothing.
empty_round_left() {
  printf '%s' "$1" | tr '\r\n' '  ' | sed -n 's/.*\([Rr]emainder\( is\|:\)\|[Nn]ext piece\( is\|:\)\|Left:\)[ ]*\(.*[^. ]\)[. ]*$/\4/p' | cut -d'|' -f1 | sed 's/[ ]*$//' | cut -c1-200
}

# empty_round_note WHY: the note left on the issue.
empty_round_note() {
  ern_say=$(printf '%s' "$1" | tr '\r\n' '  ' | cut -c1-300)
  ern_left=$(empty_round_left "$1")
  printf 'Nothing was built here: %s\n' "$ern_say"
  [ -z "$ern_left" ] || [ "$(empty_round_fault "$1")" = yes ] || printf 'Left: %s\n' "$ern_left"
}

# empty_round_log_line TITLE WHY: the one line the drive issue gets for a round that opened no change (#5364).
empty_round_log_line() {
  erl_why=$(printf '%s' "$2" | tr '\r\n' '  ' | cut -c1-200)
  printf 'A round built nothing on "%s", which stays ready. The agent said: %s\n' "$1" "$erl_why"
}

# empty_round_log ISSUE WHY: posts that line on the drive issue, once for the same reason within ten minutes, so a unit
# of several issues released one after another is one line. Says nothing when there is no drive issue or no title.
empty_round_log() {
  erl_file=.scratch/drive/empty-logged.txt
  erl_key=$(printf '%s' "$2" | tr '\r\n\t' '   ' | cut -c1-200)
  erl_now=$(date +%s)
  if [ -f "$erl_file" ] && awk -F'\t' -v k="$erl_key" -v now="$erl_now" '$2 == k && now - $1 < 600 { f = 1 } END { exit !f }' "$erl_file"; then return 0; fi
  erl_drive=$(gh api "repos/{owner}/{repo}/issues?labels=drive&state=open&per_page=1" --jq '.[0].number // empty' 2>/dev/null | tr -d '\r')
  case "$erl_drive" in ''|*[!0-9]*) return 0 ;; esac
  erl_title=$(gh api "repos/{owner}/{repo}/issues/$1" --jq '.title' 2>/dev/null | tr -d '\r' | head -n 1)
  [ -n "$erl_title" ] || return 0
  app_post_log_text "$erl_drive" "$(empty_round_log_line "$erl_title" "$2")" || return 0
  mkdir -p .scratch/drive 2>/dev/null
  printf '%s\t%s\n' "$erl_now" "$erl_key" >> "$erl_file" 2>/dev/null || true
}
