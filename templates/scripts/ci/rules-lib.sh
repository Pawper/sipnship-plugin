#!/bin/sh
# Sourced by each check script, first. Each rule has a switch:
# .claude/rules-off.txt lists the ids of the rules that are off, one
# "ID YYYY-MM-DD" per line, and the hooks, the checks and the table in
# AGENTS.md all read that one file from the same checkout, so they change
# together. Run from the project's root, as CI and checks-local.sh do;
# RULES_OFF_FILE names another file (the tests use it).
#
#   rule_off_day ID   succeeds when the rule is off, printing the day it
#                     went off as "YYYY-MM-DD" (nothing when no day is
#                     given). A missing or unreadable file means every rule
#                     is on.
#   rule_skip ID      for a check: when its rule is off, prints the one
#                     plain line and succeeds, and the check ends with 0;
#                     when it is on, prints nothing and fails. On Actions it
#                     also leaves a notice titled "Rule off" whose message is
#                     the id, so the service keeps the step as off, not as a
#                     pass, though the step ends green.
#   rules_locked      the ids of the locked rules, one per line, from the
#                     project's two lists.
rule_off_day() {
  rf_f=${RULES_OFF_FILE:-.claude/rules-off.txt}
  [ -f "$rf_f" ] && [ -r "$rf_f" ] || return 1
  tr -d '\r' < "$rf_f" 2>/dev/null | sed 's/#.*//' | awk -v id="$1" '$1 == id { print $2; f = 1; exit } END { exit f ? 0 : 1 }'
}

rule_skip() {
  rs_day=$(rule_off_day "$1") || return 1
  rs_when=""
  if [ -n "$rs_day" ]; then
    rs_when=$(printf '%s\n' "$rs_day" | awk -F- 'NF == 3 && $2 + 0 >= 1 && $2 + 0 <= 12 {
      split("January February March April May June July August September October November December", m, " ")
      printf " since %s %d, %s", m[$2 + 0], $3 + 0, $1 }')
  fi
  printf 'This rule is off in this project%s; nothing was checked.\n' "$rs_when"
  if [ "${GITHUB_ACTIONS:-}" = true ]; then printf '::notice title=Rule off::%s\n' "$1"; fi
}

rules_locked() {
  for rl_f in ${RULES_LISTS:-.claude/rules.txt .claude/rules-own.txt}; do
    [ -f "$rl_f" ] || continue
    tr -d '\r' < "$rl_f" | awk '
      function flush() { if (id != "" && locked == "yes") print id; id = ""; locked = "" }
      /^[ \t]*$/ { flush(); next }
      /^id:/ { sub(/^id:[ \t]*/, ""); id = $0; next }
      /^locked:/ { sub(/^locked:[ \t]*/, ""); locked = $0 }
      END { flush() }'
  done
}

# What "Another agent reads a change before it lands" reads (specs/009-queue-requests, core rule-read-scope). The choice
# travels with the switches, as one of two words in the switches file that name no rule; with neither, the start.
#   reading_scope          prints every, agents or shared
#   reading_touches_risk   stdin: changed paths, one a line; succeeds when one is shared code, sign-in, money or data
#   reading_asked WHO PATHS  succeeds when a change is one the rule reads: WHO is agent or person, PATHS its files
#   reading_reaches PR     for the queue and the check, which hold on a mark: fails only when the choice is shared and the
#                          change's files are read and none is; a read that fails leaves the mark standing
reading_scope() {
  if rule_off_day reads-every-change >/dev/null; then echo every
  elif rule_off_day reads-shared-only >/dev/null; then echo shared
  else echo agents
  fi
}

reading_touches_risk() {
  rt_paths=$(tr -d '\r' | tr '\\' '/' | sed '/^$/d')
  printf '%s\n' "$rt_paths" | grep -Eiq \
    -e '^(packages/core|plugin/scripts|plugin/hooks|plugin/templates|scripts/ci|\.github|design/tokens)' \
    -e '(^|/)(shared|common|lib)/' \
    -e 'auth|sign-?in|sign-?up|log-?in|session|passkey|password|token|secret|permission' \
    -e 'billing|payment|checkout|invoice|pricing|price|stripe|subscription|money|spend' \
    -e '(^|/)(migrations?|db|database|store|storage)(/|[.-])|schema|\.sql$' && return 0
  [ -f scripts/ci/shared-paths.txt ] || return 1
  rt_globs=$(tr -d '\r' < scripts/ci/shared-paths.txt | sed 's/#.*//' | sed '/^[ \t]*$/d')
  [ -n "$rt_globs" ] || return 1
  rt_hit=$(set -f; printf '%s\n' "$rt_paths" | while IFS= read -r rt_p; do
    for rt_g in $rt_globs; do case "$rt_p" in $rt_g) echo yes; break ;; esac; done
  done)
  [ -n "$rt_hit" ]
}

reading_asked() {
  case "$(reading_scope)" in
    every) return 0 ;;
    shared) [ "$1" != person ] && printf '%s\n' "$2" | reading_touches_risk ;;
    *) [ "$1" != person ] ;;
  esac
}

reading_reaches() {
  [ "$(reading_scope)" = shared ] || return 0
  rr_files=$(gh api --paginate "repos/{owner}/{repo}/pulls/$1/files?per_page=100" --jq '.[] | .filename, (.previous_filename // empty)' 2>/dev/null) || return 0
  [ -n "$rr_files" ] || return 0
  printf '%s\n' "$rr_files" | reading_touches_risk
}

# reading_marks PR: the reading marks on change PR (`<!-- sipnship-reading ... -->`), one a line, oldest first, and only
# those from someone who may write to the repository: its owner, a person GitHub gives write or more, or an app that may
# write. Anyone may be able to comment, so a mark from anyone else is as if it were not there, or a stranger could hold a
# change or release one. Fails when the comments cannot be read; a mark whose author's right cannot be read is not
# counted. REST only.
reading_marks() {
  # An app's comment says what the app may do; a person's says only how they are tied to the repository, not what they may do.
  rm_rows=$(gh api --paginate "repos/{owner}/{repo}/issues/$1/comments?per_page=100" --jq '.[] | [.user.login, .user.type, (.author_association // "NONE"), (.performed_via_github_app.permissions.contents // "none")] as $by | (.body // "") | split("\n")[] | select(contains("<!-- sipnship-reading ")) | $by + [.] | @tsv' 2>/dev/null) || return 1
  rm_tab=$(printf '\t'); rm_known=" "
  printf '%s\n' "$rm_rows" | tr -d '\r' | while IFS="$rm_tab" read -r rm_login rm_type rm_tie rm_app rm_mark; do
    [ -n "$rm_mark" ] || continue
    if [ "$rm_type" = Bot ]; then
      [ "$rm_app" = write ] || [ "$rm_login" = "sipnship[bot]" ] || continue
    elif [ "$rm_tie" != OWNER ]; then
      case "$rm_known" in
        *" $rm_login=yes "*) ;;
        *" $rm_login=no "*) continue ;;
        *)
          rm_may=$(gh api "repos/{owner}/{repo}/collaborators/$rm_login/permission" --jq .permission </dev/null 2>/dev/null | tr -d '\r')
          case "$rm_may" in
            admin | maintain | write) rm_known="$rm_known$rm_login=yes " ;;
            *) rm_known="$rm_known$rm_login=no "; continue ;;
          esac ;;
      esac
    fi
    printf '%s\n' "$rm_mark"
  done
}

# The sync and the person's own switch (scripts/ci/rules-sync.sh, and
# sh scripts/rules.sh off|on). Pure: they print, and touch nothing.
#   rules_ids_of          stdin to its ids, one per line, sorted: from the
#                         switches file (the first word of each line) or
#                         from RULES_OFF, one id to a line
#   rules_next_off CURRENT ID off|on
#                         the new RULES_OFF value: CURRENT with ID added or
#                         taken out, space-separated, sorted
#   rules_off_text IDS OLD DAY
#                         the switches file for the ids IDS (words); a rule
#                         already off in OLD keeps its day
#   rules_words ID        the rule in the builder's words, from the lists
#   rules_sync_title NOW WANT
#                         the plain title of the pull request that moves
#                         the off ids NOW to WANT (both lists of ids)
rules_ids_of() {
  tr -d '\r' | sed 's/#.*//' | awk 'NF { print $1 }' | sort -u
}

rules_next_off() {
  { printf '%s\n' "$1" | tr ' ' '\n' | awk -v id="$2" 'NF && $1 != id'; [ "$3" = off ] && printf '%s\n' "$2"; } | awk 'NF' | sort -u | tr '\n' ' ' | sed 's/ $//'
}

rules_off_text() {
  printf '%s\n' "# The rules that are off in this project, one 'ID YYYY-MM-DD' per line." \
    "# Written by the rule-switch sync from the repository variable RULES_OFF;" \
    "# change a switch on the Rules tab, never this file by hand."
  for ro_id in $1; do
    ro_day=$(printf '%s\n' "$2" | tr -d '\r' | sed 's/#.*//' | awk -v id="$ro_id" '$1 == id { print $2; exit }')
    printf '%s %s\n' "$ro_id" "${ro_day:-$3}"
  done
}

rules_words() {
  for rw_f in ${RULES_LISTS:-.claude/rules.txt .claude/rules-own.txt}; do
    [ -f "$rw_f" ] || continue
    tr -d '\r' < "$rw_f" | awk -v id="$1" '
      /^[ \t]*$/ { on = 0; next }
      /^id:/ { v = $0; sub(/^id:[ \t]*/, "", v); on = (v == id); next }
      on && /^words:/ { sub(/^words:[ \t]*/, ""); print; exit }'
  done | head -n 1
}

rules_sync_title() {
  rt_new=""; rt_gone=""
  for rt_i in $2; do case " $1 " in *" $rt_i "*) ;; *) rt_new="$rt_new $rt_i" ;; esac; done
  for rt_i in $1; do case " $2 " in *" $rt_i "*) ;; *) rt_gone="$rt_gone $rt_i" ;; esac; done
  # shellcheck disable=SC2086
  set -- $rt_new $rt_gone
  # The reading rule's choice is carried as words that name no rule: alone, the change is said as what it is.
  rt_only=yes
  for rt_i in "$@"; do case "$rt_i" in reads-every-change | reads-shared-only) ;; *) rt_only=no ;; esac; done
  if [ "$#" = 1 ] && [ "$1" = approve-each-landing ]; then
    if [ -n "$rt_new" ]; then printf 'Your rules: finished changes wait for you to press Land\n'; else printf 'Your rules: finished changes land by themselves again\n'; fi
  elif [ "$#" -gt 0 ] && [ "$rt_only" = yes ]; then
    printf 'Your rules: what another agent reads before it lands changed\n'
  elif [ "$#" = 1 ]; then
    if [ -n "$rt_new" ]; then rt_st=off; else rt_st=on; fi
    rt_w=$(rules_words "$1"); rt_w=${rt_w:-$1}
    printf 'Your rules: %s is %s\n' "$rt_w" "$rt_st"
  else
    printf 'Your rules: %s switches changed\n' "$#"
  fi
}
