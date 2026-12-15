#!/bin/sh
# How the queue reads a change SipNShip's line checked (spec 009, "The line for
# runners"). Sourced by scripts/ci/merge-queue.sh after queue/runs.sh;
# functions only.
#
# While the switch is on, a change's own run skips its "classify" and "checks"
# jobs and its "CI passed" job fails on purpose, saying nothing was proven
# there; the line runs the checks and writes its verdict on the head as a
# commit status, also named "CI passed". The queue's gates read check runs
# only, so without this every such change reads red. line_read gives the
# line's word for such a head, and nothing for any other head, so with the
# switch off, or for a run that really ran, nothing changes.

command -v line_status_word >/dev/null 2>&1 || {
  [ -z "${here:-}" ] || [ ! -f "$here/queue/line-batch.sh" ] || . "$here/queue/line-batch.sh"
}

# line_left_lines LINES: "yes" when LINES (one "NAME<TAB>OUTCOME" or
# "NAME<TAB>STATUS<TAB>CONCLUSION" a line) show a "CI passed" that failed, or
# passed by handing over to the line (scripts/ci/signoff-line.sh), while
# "classify" or "checks" was skipped. Pure.
line_left_lines() {
  printf '%s\n' "${1:-}" | tr -d '\r' | awk -F'\t' -v want="${QUEUE_SUMMARY_CHECK:-CI passed}" '
    { o = tolower($3 != "" ? $3 : $2) }
    $1 == want && (o == "failure" || o == "success") { bad = 1 }
    ($1 == "classify" || $1 == "checks") && o == "skipped" { skip = 1 }
    END { print (bad && skip) ? "yes" : "no" }'
}

# line_roll LINES SHA: rest_rollup_named's word for a head's checks (name and
# outcome a line), read by the line's word when the line checked it.
line_roll() {
  lro_word=$(rest_rollup_named "$1" "${QUEUE_SUMMARY_CHECK:-CI passed}")
  if [ "$lro_word" = red ]; then lro_line=$(line_read "$1" "$2"); [ -z "$lro_line" ] || lro_word=$lro_line; fi
  echo "$lro_word"
}

# line_required LINES SHA: required_check's state for a head's check runs
# (name, status, conclusion a line), read by the line's word when the line
# checked it: passed when the line passed it, pending until it has said.
line_required() {
  lrq_state=$(required_check "$1" "${QUEUE_SUMMARY_CHECK:-CI passed}")
  if [ "$lrq_state" = failed ]; then
    case "$(line_read "$1" "$2")" in green) lrq_state=passed ;; pending) lrq_state=pending ;; esac
  fi
  echo "$lrq_state"
}

# line_parts_say CLASSES RULES LINES: required_parts_say, except that a head
# the line checked has its parts skipped here on purpose: the line's sign-off
# checked the parts it needs.
line_parts_say() {
  [ "$(line_left_lines "$3")" != yes ] || return 0
  lps_miss=$(required_parts_say "$1" "$2" "$3")
  # With the head and its base named: a head that only makes the generated lists over a green one had its parts left
  # out on purpose (#4540, as the pull request's own run reads it); the reason is said on stderr, and no part is missing.
  if [ -n "$lps_miss" ] && [ -n "${5:-}" ] && command -v lists_carry >/dev/null 2>&1; then
    lps_lc=$(lists_carry "$4" "$5")
    case "$lps_lc" in yes*) lists_carry_say "${lps_lc#yes }" >&2; return 0 ;; esac
  fi
  [ -z "$lps_miss" ] || printf '%s\n' "$lps_miss"
}

# line_read LINES SHA: for a head whose own run left its checks to the line,
# the line's word read from its "CI passed" commit statuses: green, red, or
# pending (nothing yet, still going, or a result that only says the line could
# not check it, which never blames the change). Nothing for any other head.
# One more read, made only for a head the line left out.
line_read() {
  [ "$(line_left_lines "$1")" = yes ] || return 0
  lr_states=$(gh api "repos/{owner}/{repo}/commits/$2/statuses?per_page=100" --jq '.[] | select(.context == "CI passed") | [.state, (.description // "")] | @tsv' 2>/dev/null) || lr_states=""
  case "$(line_status_word "$lr_states")" in
    green) echo green ;;
    red) echo red ;;
    *) echo pending ;;
  esac
}
