#!/bin/sh
# The saved choice of who does each kind of work, as the drive follows it
# (specs/039-agentic-workflows). Two places carry it, and the first wins:
#   1. the project's copy, one line, "workflowModels": {"round": "haiku", "dispatch": "sonnet"}
#      (models only), and
#   2. the repository variable SIPNSHIP_WORKFLOW_MODELS that a connected machine keeps when
#      the builder saves the choice in Settings: the whole choice, first and second for
#      every kind of work. workflow-drive.js reads it and names what the drive can act on,
#      the Claude model of the round and of each unit's agent, and the effort of each.
# node/settings.mjs puts it into the round's choices; this reads the variable.

# workflow_models_variable
# The variable's value, one REST read, or the environment's own when the round was
# started with it set; empty when there is none or it cannot be read.
workflow_models_variable() {
  if [ -n "${SIPNSHIP_WORKFLOW_MODELS:-}" ]; then printf '%s' "$SIPNSHIP_WORKFLOW_MODELS"; return 0; fi
  gh api repos/{owner}/{repo}/actions/variables/SIPNSHIP_WORKFLOW_MODELS --jq .value 2>/dev/null || true
}
