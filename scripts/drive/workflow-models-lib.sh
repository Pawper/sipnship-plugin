#!/bin/sh
# The saved choice of who does each kind of work, as the drive's two models
# (specs/039-agentic-workflows). The project's copy carries one line,
#   "workflowModels": {"round": "haiku", "dispatch": "sonnet"}
# and this fills the roundModel and dispatchModel lines of drive_settings'
# output only where the project left them empty: a model written by hand
# always wins, and a project with no line is unchanged. Pure: text in, text
# out; needs json_field (hooks/scripts/lib.sh).

# workflow_models_fill SETTINGS JSON
# SETTINGS is drive_settings' output for JSON (the project's file text); it
# comes back with roundModel and dispatchModel filled from workflowModels
# where they were empty. Both lines are always present in the output.
workflow_models_fill() {
  wm_w=$(printf '%s' "$2" | awk 'BEGIN { RS = "\001" } { i = index($0, "\"workflowModels\""); if (!i) exit; s = substr($0, i); j = index(s, "{"); k = index(s, "}"); if (!j || !k || k < j) exit; print substr(s, j, k - j + 1) }')
  wm_d=$(printf '%s\n' "$1" | awk -F'\t' '$1 == "dispatchModel" { sub(/^[^\t]*\t/, ""); print; exit }')
  wm_o=$(json_field "$2" roundModel)
  [ -n "$wm_d" ] || wm_d=$([ -z "$wm_w" ] || json_field "$wm_w" dispatch)
  [ -n "$wm_o" ] || wm_o=$([ -z "$wm_w" ] || json_field "$wm_w" round)
  printf '%s\n' "$1" | awk -F'\t'  '$1 != "dispatchModel" && $1 != "roundModel"'
  printf 'dispatchModel\t%s\nroundModel\t%s\n' "$wm_d" "$wm_o"
}
