# Sourced by sync-templates.sh after sync-lib.sh, sync-deps.sh and
# sync-runs-on.sh, whose functions it calls. It reads tpl, runs_on, run_shell
# and willwrite, set there.
# refusal_of PATH: why a workflow cannot be written here, or nothing. The
# dry run and --apply both ask, so what one says the other does.
refusal_of() {
  case "$1" in .github/workflows/*.yml) ;; *) return 0 ;; esac
  r_text=$(filled_text "$(cat "$tpl/$1")" "$(workflow_runs_on "$1" "$runs_on")" "$(workflow_shell "$1" "$runs_on" "$run_shell")")
  # Only the lines the fill touches: a comment keeps the placeholder names.
  if printf '%s\n' "$r_text" | grep -E '^[ 	]*(runs-on|shell):' | grep -qw 'RUNS_ON\|RUN_SHELL\|RUNS_ON_JSON\|RUN_SHELL_QUOTED'; then
    echo "needs to know where this project's jobs run, and ci.yml has no plain runs-on or shell to copy (none, or an expression); not written. Give ci.yml's first job a plain runs-on and shell, or write this file by hand."
    return 0
  fi
  r_missing=""
  for r_s in $(sourced_scripts "$r_text"); do
    [ -f "$r_s" ] && continue
    case "$willwrite" in *" $r_s "*) continue ;; esac
    r_missing="$r_missing $r_s"
  done
  if [ -n "$r_missing" ]; then
    echo "runs$r_missing, which this project does not have and the plugin does not ship; not written, since it would fail on every run."
    return 0
  fi
  if [ "$(control_bytes "$r_text")" = yes ]; then
    echo "would hold a control character after filling; not written. Check the shell line in ci.yml."
  fi
  return 0
}

# design_regenerate WRITTEN
# A file the generated design files are built from (its icons, or the generator itself) changes them, and the
# project's own check fails on a stale one: build them in this run, or say which command to run.
design_regenerate() {
  case " $1 " in
    *" design/icons.json "*|*" scripts/design/generate.mjs "*)
      [ -f design/tokens.json ] && [ -f scripts/design/generate.mjs ] || return 0
      if command -v node >/dev/null 2>&1 && { if command -v timeout >/dev/null 2>&1; then timeout -k 5 120 node scripts/design/generate.mjs; else node scripts/design/generate.mjs; fi; } >/dev/null 2>&1; then
        git add -u
        echo "  generated: the design files were built again from what the sync wrote, so the pull request is not stale"
      else
        echo "  generate: the sync changed a file the design files are built from. Run 'node scripts/design/generate.mjs' and commit what it writes before pushing, or the design check fails."
      fi ;;
  esac
  return 0
}
