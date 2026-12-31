#!/bin/sh
# The plan's door to its settings (specs/046, step 4, #6838): one Node start (node/settings.mjs) reads
# .claude/project-drive.json, and this takes its rows apart with the shell's own words. Sourced by plan.sh.

# plan_settings VARIABLE
# Sets settings (the "KEY<TAB>VALUE" lines setting() reads), priorities ("NAME<TAB>WHY" lines), owner_phrases (one a
# line) and queue_glob, and, where the file has them, runners_cap, max_agents and max_minutes. Needs here.
# 1 when Node could not read them.
plan_settings() {
  ps_rows=$(node "$here/node/settings.mjs" plan .claude/project-drive.json "$1") || return 1
  ps_t=$(printf '\t'); ps_nl='
'
  settings=""; priorities=""; owner_phrases=""; queue_glob=""
  while IFS= read -r ps_row; do
    ps_v=${ps_row#*"$ps_t"}
    case "$ps_row" in
      "runners$ps_t"*) runners_cap=$ps_v ;;
      "maxAgents$ps_t"*) max_agents=$ps_v ;;
      "maxMinutes$ps_t"*) max_minutes=$ps_v ;;
      "queueGlob$ps_t"*) queue_glob=$ps_v ;;
      "owner$ps_t"*) owner_phrases="$owner_phrases${owner_phrases:+$ps_nl}$ps_v" ;;
      "priority$ps_t"*) priorities="$priorities${priorities:+$ps_nl}$ps_v" ;;
      "set$ps_t"*) settings="$settings${settings:+$ps_nl}$ps_v" ;;
    esac
  done <<PLAN_SETTINGS
$ps_rows
PLAN_SETTINGS
}
