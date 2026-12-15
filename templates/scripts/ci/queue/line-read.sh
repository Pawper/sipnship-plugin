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

# line_ran_lines LINES: "yes" when a "classify" or "checks" of LINES really ran
# (ended, and not skipped): a pull request's own run on this head ran its checks.
line_ran_lines() {
  printf '%s\n' "${1:-}" | tr -d '\r' | awk -F'\t' '
    { o = tolower($3 != "" ? $3 : $2) }
    ($1 == "classify" || $1 == "checks") && o ~ /^(success|failure|timed_out|cancelled|neutral)$/ { ran = 1 }
    END { print ran ? "yes" : "no" }'
}

# line_decides LINES SHA: "yes" when the line's word decides this head, the one
# reading every gate shares: its checks were left to the line (line_left_lines),
# and either no check of a run of its own ran, or the line has said something on
# it. A head that carries a pull request's own run that ran its checks beside a
# run started by dispatch (whose checks are skipped by design) and no "CI passed"
# status is read as it always was, never waiting for a word that will not come.
# One more read, made only for a head with both kinds of run.
line_decides() {
  [ "$(line_left_lines "$1")" = yes ] || { echo no; return 0; }
  if [ "$(line_ran_lines "$1")" = yes ]; then
    ld_states=$(gh api "repos/{owner}/{repo}/commits/$2/statuses?per_page=100" --jq '.[] | select(.context == "CI passed") | [.state, (.description // "")] | @tsv' 2>/dev/null) || ld_states=""
    [ -n "$ld_states" ] || { echo no; return 0; }
  fi
  echo yes
}

# line_roll LINES SHA: rest_rollup_named's word for a head's checks (name and
# outcome a line), read by the line's word when the line checked it.
line_roll() {
  lro_word=$(rest_rollup_named "$1" "${QUEUE_SUMMARY_CHECK:-CI passed}")
  lro_line=$(line_read "$1" "$2"); [ -z "$lro_line" ] || lro_word=$lro_line # the sign-off handed over (it passed) or failed: the line decides
  echo "$lro_word"
}

# line_required LINES SHA: required_check's state for a head's check runs
# (name, status, conclusion a line), read by the line's word when the line
# checked it: passed when the line passed it, pending until it has said.
line_required() {
  lrq_state=$(required_check "$1" "${QUEUE_SUMMARY_CHECK:-CI passed}")
  case "$(line_read "$1" "$2")" in green) lrq_state=passed ;; pending) lrq_state=pending ;; red) lrq_state=failed ;; esac
  echo "$lrq_state"
}

# line_proof_missing CLASSES RULES LINES SHA: proof_missing, except that a head the
# line checked has no test part of its own run to show: the line's sign-off
# checked the parts it needs, and its word already decided the gate.
line_proof_missing() {
  [ "$(line_decides "$3" "${4:-}")" != yes ] || return 0
  proof_missing "$1" "$2" "$3"
}

# line_parts_say CLASSES RULES LINES: required_parts_say, except that a head
# the line checked has its parts skipped here on purpose: the line's sign-off
# checked the parts it needs.
line_parts_say() {
  [ "$(line_decides "$3" "${4:-}")" != yes ] || return 0
  lps_miss=$(required_parts_say "$1" "$2" "$3")
  # With the head and its base named: a head that only makes the generated lists over a green one had its parts left
  # out on purpose (#4540, as the pull request's own run reads it); the reason is said on stderr, and no part is missing.
  if [ -n "$lps_miss" ] && [ -n "${5:-}" ] && command -v lists_carry >/dev/null 2>&1; then
    lps_lc=$(lists_carry "$4" "$5")
    case "$lps_lc" in yes*) lists_carry_say "${lps_lc#yes }" >&2; return 0 ;; esac
  fi
  [ -z "$lps_miss" ] || printf '%s\n' "$lps_miss"
}

# line_parts_proof CLASSES RULES SHA: for a head the line decided, what required_parts_say says for a head whose own run
# ran its parts, read from the words the line wrote: each test part CLASSES calls for under RULES must show "CI part: NAME"
# as success on exactly SHA. One line each for a part with no word or a word that is not a pass, in required_parts_say's
# form (NAME first, then why), naming the check as the page shows it. Ends 2 when the words cannot be read, never "failed":
# unreadable is not a verdict. The newest word of a name decides.
line_parts_proof() {
  lpp_words=$(gh api "repos/{owner}/{repo}/commits/$3/statuses?per_page=100" --jq '.[] | [.context, .state] | @tsv' 2>/dev/null) || return 2
  printf '%s\n' "$(class_parts "$1" "$2")" | while IFS="$(printf '\t')" read -r lpp_name lpp_cmd; do
    [ -n "$lpp_name" ] || continue
    lpp_why=$(printf '%s\n' "$2" | tr -d '\r' | awk -v n="$lpp_name" '
      { sub(/#.*/, "") } $1 != "!parts" { next }
      { rest = $0; sub(/^[ \t]*!parts[ \t]+[^ \t]+[ \t]*/, "", rest); m = split(rest, ps, ";")
        for (i = 1; i <= m; i++) { p = ps[i]; gsub(/^[ \t]+/, "", p); if (index(p, n "=") == 1) { c = $2; gsub(/,/, ", ", c); print c; exit } } }')
    lpp_state=$(printf '%s\n' "$lpp_words" | tr -d '\r' | awk -F'\t' -v n="CI part: $lpp_name" '$1 == n { print $2; f = 1; exit } END { if (!f) print "missing" }')
    case "$lpp_state" in
      success) ;;
      missing) echo "$lpp_name: its class ($lpp_why) calls for this test part, on its \"!parts\" line of classes.txt, but \"CI part: $lpp_name\" has not run on this commit" ;;
      *) echo "$lpp_name: its class ($lpp_why) calls for this test part, on its \"!parts\" line of classes.txt, but \"CI part: $lpp_name\" is $lpp_state on this commit, not passed" ;;
    esac
  done
  return 0
}

# line_read LINES SHA: for a head whose own run left its checks to the line,
# the line's word read from its "CI passed" commit statuses: green, red, or
# pending (nothing yet, still going, or a result that only says the line could
# not check it, which never blames the change). Nothing for any other head.
# One more read, made only for a head the line left out.
line_read() {
  [ "$(line_decides "$1" "$2")" = yes ] || return 0
  lr_states=$(gh api "repos/{owner}/{repo}/commits/$2/statuses?per_page=100" --jq '.[] | select(.context == "CI passed") | [.state, (.description // "")] | @tsv' 2>/dev/null) || lr_states=""
  case "$(line_status_word "$lr_states")" in
    green) echo green ;;
    red) echo red ;;
    *) echo pending ;;
  esac
}
