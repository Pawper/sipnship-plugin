#!/bin/sh
# Sourced by tests/run.sh. The hooks' doors (hook-timed.sh, hook-node.sh) end at
# once in a folder that is not a project set up with the plugin; a block that runs
# a hook through a door in a sandbox marks the sandbox as set up with this one
# helper, with the file the setup itself leaves (hooks/scripts/hook-gate.sh).
#   mark_set_up DIR
mark_set_up() {
  mkdir -p "$1/.claude" && : > "$1/.claude/session-brief.json"
}
