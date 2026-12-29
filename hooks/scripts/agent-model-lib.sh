#!/bin/sh
# Which model a dispatched agent needs: the task's tier and the rule that refuses a
# heavier model than the tier calls for. Sourced by require-agent-model.sh and the
# plugin's tests, after lib.sh (json_field and the rest). Kept apart from lib.sh,
# which is over its size limit.

# task_tier SUBAGENT_TYPE DESCRIPTION PROMPT: lookup (finds, lists or reads; short prompt), hard (designs, implements, debugs, reviews, plans) or routine.
task_tier() {
  tt_type=$(printf '%s' "$1" | tr 'A-Z' 'a-z')
  tt_text=$(printf '%s %s' "$2" "$3" | tr 'A-Z' 'a-z')
  tt_words=$(printf '%s' "$3" | wc -w | tr -d ' ')
  case "$tt_type" in
    explore|claude-code-guide) echo lookup; return 0 ;;
    plan) echo hard; return 0 ;;
  esac
  if printf '%s' "$tt_text" | grep -Eq '(design|architect|refactor|implement|build|debug|fix|review|audit|security|prove|migrat|plan)'; then
    echo hard
    return 0
  fi
  # A prompt naming a brief to follow, a worktree or a pull request is a unit of work, never a lookup, whatever its length.
  if printf '%s' "$tt_text" | grep -Eq '(worktree|pull request|open a pr|(on|your|its|new) branch|your (full )?brief|the brief|brief file|\.scratch/)'; then echo routine; return 0; fi
  # So is one that names an issue and a branch, or a round's unit and its area, as the drive's briefs do: the words of its title (a tip, a lookup) never decide.
  if printf '%s' "$tt_text" | grep -Eq '(issue[ -]?#?[0-9]+|#[0-9]{2,})' && printf '%s' "$tt_text" | grep -Eq '(branch|area|round|unit|brief)'; then echo routine; return 0; fi
  # A reader of a change before it lands, or the refuter of its findings, judges shared code: never a lookup, so it runs on the balanced model.
  if printf '%s' "$tt_text" | grep -Eq '(reader|refuter|reads? (the|a) (change|diff|pull request))'; then echo routine; return 0; fi
  if [ "$tt_words" -le 120 ] && printf '%s' "$tt_text" | grep -Eq '(find|search|locate|list|grep|where is|look up|lookup|which file|read|check whether|does .* exist|count)'; then
    echo lookup
    return 0
  fi
  echo routine
}

# model_rank MODEL
# Print 1 for haiku, 2 for sonnet, 3 for opus, 4 for fable, 0 for unknown.
model_rank() {
  case $(printf '%s' "$1" | tr 'A-Z' 'a-z') in
    *haiku*) echo 1 ;;
    *sonnet*) echo 2 ;;
    *opus*) echo 3 ;;
    *fable*|*mythos*) echo 4 ;;
    *) echo 0 ;;
  esac
}

# job_tier_model JOB: the model the project's settings name for a job tier ("coordinator" or "worker"), from the
# one-line "jobTiers" object in .claude/project-drive.json under the project folder. A builder on another agent
# fills these with their own models; empty when none is named, and then the hook keeps its own three names.
job_tier_model() {
  jt_file=${CLAUDE_PROJECT_DIR:-.}/.claude/project-drive.json
  [ -f "$jt_file" ] || return 0
  sed -n 's/.*"jobTiers"[ ]*:[ ]*{[^}]*"'"$1"'"[ ]*:[ ]*"\([^"]*\)".*/\1/p' "$jt_file" | head -n 1
}

# job_tier_reason TIER MODEL: with job tiers named, print "MODEL_TO_USE TIER" when MODEL is not the one the tier's
# job calls for: a lookup or routine task runs on the worker's model, a hard one on the coordinator's (the worker's,
# the lighter, always passes). Print nothing when it fits or when no worker model is named.
job_tier_reason() {
  jr_worker=$(job_tier_model worker)
  [ -n "$jr_worker" ] || return 0
  jr_coord=$(job_tier_model coordinator)
  [ -n "$jr_coord" ] || jr_coord=$jr_worker
  case "$1" in
    hard) jr_want=$jr_coord ;;
    *) jr_want=$jr_worker ;;
  esac
  if [ "$2" = "$jr_want" ] || [ "$2" = "$jr_worker" ]; then return 0; fi
  printf '%s %s\n' "$jr_want" "$1"
}

# agent_model_reason SUBAGENT_TYPE DESCRIPTION PROMPT MODEL
# Print "MODEL_TO_USE TIER" when a dispatch would waste usage: no model was
# set, or the model is heavier than the task's tier needs. Print nothing when
# the dispatch is fine. A lighter model than the tier suggests is allowed.
agent_model_reason() {
  am_tier=$(task_tier "$1" "$2" "$3")
  if [ -n "$(job_tier_model worker)" ]; then job_tier_reason "$am_tier" "$4"; return 0; fi
  case "$am_tier" in
    lookup) am_want=haiku; am_rank=1 ;;
    routine) am_want=sonnet; am_rank=2 ;;
    *) am_want=opus; am_rank=3 ;;
  esac
  if [ -z "$4" ]; then
    printf '%s %s\n' "$am_want" "$am_tier"
    return 0
  fi
  if [ "$(model_rank "$4")" -gt "$am_rank" ]; then
    printf '%s %s\n' "$am_want" "$am_tier"
  fi
}

# dispatch_input INPUT: the dispatch's own fields. A hook's input is the whole event: the session's own model and
# settings beside the tool's name and, under "tool_input", what the tool was asked to do. json_field takes the first
# key of a name wherever it is, so on the whole event "model" is the session's, not the dispatch's. This prints the
# object under "tool_input" (braces and quotes inside strings never end it early); an input with no such object
# (the flat shape older callers send) is printed as it is.
dispatch_input() {
  di_obj=$(printf '%s' "$1" | awk '
    BEGIN { RS = "\001" }
    {
      i = index($0, "\"tool_input\"")
      if (i == 0) exit
      s = substr($0, i + 12)
      if (!sub(/^[ \t\r\n]*:[ \t\r\n]*/, "", s)) exit
      if (substr(s, 1, 1) != "{") exit
      depth = 0; instr = 0; n = length(s)
      for (j = 1; j <= n; j++) {
        c = substr(s, j, 1)
        if (instr) {
          if (c == "\\") j++
          else if (c == "\"") instr = 0
        } else if (c == "\"") instr = 1
        else if (c == "{") depth++
        else if (c == "}") { depth--; if (depth == 0) { printf "%s", substr(s, 1, j); exit } }
      }
    }')
  if [ -n "$di_obj" ]; then printf '%s' "$di_obj"; else printf '%s' "$1"; fi
}
