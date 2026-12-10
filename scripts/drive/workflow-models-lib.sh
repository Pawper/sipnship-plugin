#!/bin/sh
# The saved choice of who does each kind of work, as the drive follows it
# (specs/039-agentic-workflows). Two places carry it, and the first wins:
#   1. the project's copy, one line, "workflowModels": {"round": "haiku", "dispatch": "sonnet"}
#      (models only), and
#   2. the repository variable SIPNSHIP_WORKFLOW_MODELS that a connected machine keeps when
#      the builder saves the choice in Settings: the whole choice, first and second for
#      every kind of work. workflow-drive.js reads it and names what the drive can act on,
#      the Claude model of the round and of each unit's agent, and the effort of each.
# This fills the roundModel, dispatchModel, roundEffort and dispatchEffort lines of
# drive_settings' output only where the project left them empty. Order, first wins: a
# model written by hand, the file's workflowModels line, the variable. An effort goes with
# the model it was chosen for, so one is never set beside a model written by hand. A project
# with none of them is unchanged, and no file of the project's is ever written. Needs
# json_field (hooks/scripts/lib.sh) and, for the variable, node.

# workflow_models_variable
# The variable's value, one REST read, or the environment's own when the round was
# started with it set; empty when there is none or it cannot be read.
workflow_models_variable() {
  if [ -n "${SIPNSHIP_WORKFLOW_MODELS:-}" ]; then printf '%s' "$SIPNSHIP_WORKFLOW_MODELS"; return 0; fi
  gh api repos/{owner}/{repo}/actions/variables/SIPNSHIP_WORKFLOW_MODELS --jq .value 2>/dev/null || true
}

# workflow_models_fill SETTINGS JSON [VARIABLE]
# SETTINGS is drive_settings' output for JSON (the project's file text); it comes back with
# the four lines above always present, filled from the file's workflowModels line or the
# variable where the project left them empty.
workflow_models_fill() {
  wm_w=$(printf '%s' "$2" | awk 'BEGIN { RS = "\001" } { i = index($0, "\"workflowModels\""); if (!i) exit; s = substr($0, i); j = index(s, "{"); k = index(s, "}"); if (!j || !k || k < j) exit; print substr(s, j, k - j + 1) }')
  wm_d=$(printf '%s\n' "$1" | awk -F'\t' '$1 == "dispatchModel" { sub(/^[^\t]*\t/, ""); print; exit }')
  wm_o=$(json_field "$2" roundModel)
  wm_de=; wm_oe=
  wm_n=
  if [ -n "${3:-}" ] && command -v node >/dev/null 2>&1; then wm_n=$(node "${here:-$(dirname "$0")}/workflow-drive.js" "$3" 2>/dev/null || true); fi
  wm_get() { printf '%s\n' "$wm_n" | awk -F'\t' -v k="$1" '$1 == k { sub(/^[^\t]*\t/, ""); print; exit }'; }
  if [ -z "$wm_d" ]; then
    wm_d=$([ -z "$wm_w" ] || json_field "$wm_w" dispatch)
    if [ -n "$wm_d" ]; then :; else wm_d=$(wm_get dispatchModel); wm_de=$(wm_get dispatchEffort); fi
  fi
  if [ -z "$wm_o" ]; then
    wm_o=$([ -z "$wm_w" ] || json_field "$wm_w" round)
    if [ -n "$wm_o" ]; then :; else wm_o=$(wm_get roundModel); wm_oe=$(wm_get roundEffort); fi
  fi
  printf '%s\n' "$1" | awk -F'\t'  '$1 != "dispatchModel" && $1 != "roundModel" && $1 != "dispatchEffort" && $1 != "roundEffort"'
  printf 'dispatchModel\t%s\nroundModel\t%s\ndispatchEffort\t%s\nroundEffort\t%s\n' "$wm_d" "$wm_o" "$wm_de" "$wm_oe"
}
