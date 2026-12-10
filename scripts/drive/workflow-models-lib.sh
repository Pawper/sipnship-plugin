#!/bin/sh
# The saved choice of who does each kind of work, as the drive's two models
# (specs/039-agentic-workflows). The project's copy carries one line,
#   "workflowModels": {"round": "haiku", "dispatch": "sonnet"}
# and, when the project's file carries none, the repository variable
# SIPNSHIP_WORKFLOW_MODELS that a connected machine keeps when the builder saves
# the choice in Settings (one line, {"round": "haiku", "dispatch": "sonnet"}).
# This fills the roundModel and dispatchModel lines of drive_settings' output
# only where the project left them empty. Order, first wins: a model written by
# hand, the file's workflowModels line, the variable. A project with none of
# them is unchanged, and no file of the project's is ever written. Pure: text
# in, text out; needs json_field (hooks/scripts/lib.sh).

# workflow_models_fill SETTINGS JSON [VARIABLE]
# SETTINGS is drive_settings' output for JSON (the project's file text); it
# comes back with roundModel and dispatchModel filled from workflowModels
# where they were empty. Both lines are always present in the output.
# workflow_models_variable
# The variable's value, one REST read, or the environment's own when the round was
# started with it set; empty when there is none or it cannot be read.
workflow_models_variable() {
  if [ -n "${SIPNSHIP_WORKFLOW_MODELS:-}" ]; then printf '%s' "$SIPNSHIP_WORKFLOW_MODELS"; return 0; fi
  gh api repos/{owner}/{repo}/actions/variables/SIPNSHIP_WORKFLOW_MODELS --jq .value 2>/dev/null || true
}

workflow_models_fill() {
  wm_w=$(printf '%s' "$2" | awk 'BEGIN { RS = "\001" } { i = index($0, "\"workflowModels\""); if (!i) exit; s = substr($0, i); j = index(s, "{"); k = index(s, "}"); if (!j || !k || k < j) exit; print substr(s, j, k - j + 1) }')
  [ -n "$wm_w" ] || wm_w=${3:-}
  wm_d=$(printf '%s\n' "$1" | awk -F'\t' '$1 == "dispatchModel" { sub(/^[^\t]*\t/, ""); print; exit }')
  wm_o=$(json_field "$2" roundModel)
  [ -n "$wm_d" ] || wm_d=$([ -z "$wm_w" ] || json_field "$wm_w" dispatch)
  [ -n "$wm_o" ] || wm_o=$([ -z "$wm_w" ] || json_field "$wm_w" round)
  printf '%s\n' "$1" | awk -F'\t'  '$1 != "dispatchModel" && $1 != "roundModel"'
  printf 'dispatchModel\t%s\nroundModel\t%s\n' "$wm_d" "$wm_o"
}
