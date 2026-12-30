#!/bin/sh
# PreToolUse hook for Bash: refuses `gh issue create` without a State label.
# The rule it enforces: every issue carries its state from the moment it is
# filed, so the board and the audits can trust the label.
# It holds a second rule: an issue waits on the owner only with an ask they can
# answer. Setting an issue to waiting on the owner is refused when no ask was
# left on it in the last ten minutes, or while that ask gives choices and none,
# or more than one, is recommended, is a question with no choices at all, is a
# step the owner does outside the app dressed as a choice between doing it and
# setting it aside, offers reading as a choice, or has words a builder who is
# not technical cannot answer as written (ask_check). A comment that starts
# "Instructions:" is steps, not a decision, and passes without choices.
here=$(dirname "$0")
. "$here/lib.sh"
. "$here/bounded-lib.sh"
. "$here/refusal-log.sh"
. "$here/rule-switch.sh"
asks=no
if [ -f "$here/../../templates/scripts/ci/ask-lib.sh" ]; then
  . "$here/../../templates/scripts/ci/ask-lib.sh"; . "$here/../../templates/scripts/ci/held-ask-lib.sh"
  . "$here/ask-hook-lib.sh"
  asks=yes
fi

input=$(cat)
cmd=$(json_field "$input" command)
[ -n "$cmd" ] || exit 0

waiting=""
[ "$asks" = no ] || waiting=$(waiting_on_owner_issue "$cmd")
if [ -n "$waiting" ] && rule_on ask-recommends-one; then
  fix=$(ask_fix "$(ask_of_issue "$waiting")")
  if [ -n "$fix" ]; then
    printf '%s\n' "Blocked setting #$waiting to waiting on the owner, because $fix. Then set the state again. The project-drive skill's \"How to write an ask\" shows the shape, with a bad ask and its rewrite." >&2
    exit 2
  fi
elif [ -n "$waiting" ]; then
  [ -z "$(ask_fix "$(ask_of_issue "$waiting")")" ] || rule_off_note ask-recommends-one
fi

# A report from a user of the app is not set to In progress by hand (spec 035, report-state-lib.sh).
REPORT_LIB_FROM="$here/report-state-lib.sh"
. "$REPORT_LIB_FROM"
report_no=$(report_start_refusal "$cmd")
if [ -n "$report_no" ]; then printf '%s\n' "$report_no" >&2; exit 2; fi

# A hold put on a pull request carries its ask readable too (#4287): an ask left on it is checked as a waiting issue's is.
holding=""
[ "$asks" = no ] || holding=$(holding_pull "$cmd")
if [ -n "$holding" ] && rule_on ask-recommends-one; then
  held_word=$(held_ask_word "$holding")
  held_fix=$([ -z "$held_word" ] || ask_fix "$held_word")
  if [ -n "$held_fix" ]; then
    printf '%s\n' "Blocked holding #$holding, because the ask left on it would not reach the builder as written: $held_fix. Then put the hold on again. The project-drive skill's \"How to write an ask\" shows the shape, with a bad ask and its rewrite." >&2
    exit 2
  fi
fi

# A project that keeps state as a field on its GitHub Project says so in
# .claude/issue-state.txt ("project"); there the rule is --project instead.
root=${CLAUDE_PROJECT_DIR:-$(json_field "$input" cwd)}
mode=$(head -n 1 "$root/.claude/issue-state.txt" 2>/dev/null | tr -d '\r ')
if [ "$mode" = project ]; then
  hit=$(project_flag_reason "$cmd")
  [ -z "$hit" ] || rule_gate issue-has-state
  [ -n "$hit" ] || exit 0
  printf '%s
' "Blocked \`$hit\` because every issue goes on the project board at filing, where its state is set; add \`--project \"<board title>\"\` and set its Status, then run it again." >&2
  exit 2
fi

hit=$(state_label_reason "$cmd")
[ -z "$hit" ] || rule_gate issue-has-state
[ -n "$hit" ] || exit 0

printf '%s\n' "Blocked \`$hit\` because every issue needs a State label at filing; add \`--label state:ready\` (or state:in-progress, state:waiting-on-owner, state:waiting-on-service, state:parked, state:dated, state:after-launch) and run it again." >&2
exit 2
