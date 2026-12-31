#!/bin/sh
# Replay a recorded look: sh replay-look.sh DIR [plan.sh flags], from the project root it was recorded in. DIR is what
# PLAN_RECORD named. The plan runs dry on the recorded board facts and gh answers; GitHub is never reached and nothing
# is published. What it prints is the thing to compare between old and new code.
[ -f "${1:-}/facts" ] || { echo "replay: no recorded look at ${1:-(no folder named)}" >&2; exit 2; }
rl_dir=$(cd "$1" && pwd); shift
SIPNSHIP_WORKFLOW_MODELS=$(cat "$rl_dir/workflow-models" 2>/dev/null); export SIPNSHIP_WORKFLOW_MODELS
PLAN_RECORD=$rl_dir PLAN_REPLAY=yes PLAN_PUBLISH=no exec sh "$(dirname "$0")/plan.sh" --dry-run --facts "$rl_dir/facts" "$@"
