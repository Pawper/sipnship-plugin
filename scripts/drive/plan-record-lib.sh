#!/bin/sh
# Record a look so it can be replayed (specs/046, step 4, #6838). With PLAN_RECORD=DIR, a folder under .scratch/, a
# look keeps what came to it from outside: every answer of gh (record-gh/gh, first on PATH), the board's facts and the
# saved choice of models. Replayed (replay-look.sh), the same answers are given back and GitHub is never reached, so
# old and new code run on the same inputs. Nothing is written when PLAN_RECORD is not set. Sourced by plan.sh.

# plan_record_start HERE: put the recording gh in front. A folder outside .scratch/ is refused, said plainly.
plan_record_start() {
  [ -n "${PLAN_RECORD:-}" ] || return 0
  prs_ok=no
  case "/$PLAN_RECORD/" in */../*) ;; */.scratch/?*) prs_ok=yes ;; esac
  if [ "$prs_ok" = no ] || ! mkdir -p "$PLAN_RECORD/gh"; then
    echo "plan: PLAN_RECORD must be a folder under .scratch/, so nothing is recorded" >&2; PLAN_RECORD=; return 0
  fi
  # The whole path, so a script run from another folder writes to the same one.
  PLAN_RECORD=$(cd "$PLAN_RECORD" && pwd)
  pr_bin=$(cd "$1/record-gh" && pwd)
  export PLAN_RECORD
  case ":$PATH:" in *":$pr_bin:"*) return 0 ;; esac
  if [ -z "${PLAN_REPLAY:-}" ]; then SIPNSHIP_RECORD_GH=$(command -v gh 2>/dev/null); export SIPNSHIP_RECORD_GH; fi
  PATH="$pr_bin:$PATH"; SIPNSHIP_GH="$pr_bin/gh"; export PATH SIPNSHIP_GH
}

# plan_record NAME TEXT: one input kept under its name, while recording (never while replaying).
plan_record() {
  [ -n "${PLAN_RECORD:-}" ] && [ -z "${PLAN_REPLAY:-}" ] || return 0
  printf '%s\n' "$2" > "$PLAN_RECORD/$1"
}
