#!/bin/sh
# For the test blocks that run the plan's one program over a small board (plan-ready-lib.sh). Sourced by them.
for prc_l in labels-lib owner-lib snapshot-rows-lib plan-order-lib bundle-lib guess-lib reads-held-lib areas-lib area-plan-lib left-lib asked-lib round-lib held-running-lib plan-bound-lib plan-ready-lib; do
  . "$root/scripts/drive/$prc_l.sh"
done

# prc_row NUMBER TITLE BODY [TOUCHES]: one ready issue line, as board-now.sh prints it.
prc_row() { printf 'issue\t%s\t%s\tstate:ready\t2026-12-04T09:00:00Z\t%s\t\t%s\n' "$1" "$2" "$3" "${4:-}"; }

# plan_case FACTS [PRS [COMMENTS [REASONS]]]: what the plan places from FACTS, its guesses and then its reasons, with
# every issue's comments read as COMMENTS. PRS are the plan's pull request lines; REASONS the hold lines already made.
plan_case() (
  PRC_SAID=${3:-}; gh() { printf '%s\n' "$PRC_SAID"; }
  reasons=${4:-}; plan_first=""; plan_owner_asks=" "; sent_back=""; asked=""; held_only=""; idle=""; mocks_text=""; areas_text=${PRC_AREAS:-}; past=""; pr_list=${2:-}; plan_soft=""; left_reads=0
  plan_ready "$1"
  printf '%s%s\n' "$guesses" "$reasons" | sed '/^$/d'
)
