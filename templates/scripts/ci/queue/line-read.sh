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

# line_said SHA: the "CI passed" statuses of a commit, "STATE<TAB>DESCRIPTION" a line, newest first: as the round
# read them (queue/reads.sh), else one call.
line_said() {
  ! reads_have status "$1" 2>/dev/null || { reads_said "$1"; return 0; }
  gh api "repos/{owner}/{repo}/commits/$1/statuses?per_page=100" --jq '.[] | select(.context == "CI passed") | [.state, (.description // "")] | @tsv' 2>/dev/null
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
    ld_states=$(line_said "$2") || ld_states=""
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

# line_proof_missing CLASSES RULES LINES SHA [BASE]: proof_missing, except that a head the line checked is read by the line's
# own words on exactly that head ("CI part: NAME", line_parts_proof): every test part its classes call for, and "app" and
# "screens" where they call for those. The line's sign-off checked only the parts its run carried, which for a change that is not
# a full run is "checks" alone, so its green proves nothing of the tests (#4607). Words that cannot be read are not a pass:
# every part called for is said as not read, and the change goes into a batch like any other that is not proven. With BASE, a head
# that only makes the generated lists over a green one (lists_carry) is missing nothing, as line_parts_say reads it.
line_proof_missing() {
  [ "$(line_decides "$3" "${4:-}")" = yes ] || { proof_missing "$1" "$2" "$3"; return 0; }
  lpm_rc=0; lpm_miss=$(line_parts_proof "$1" "$2" "${4:-}" jobs) || lpm_rc=$?
  [ "$lpm_rc" -eq 0 ] || lpm_miss=$(line_parts_unread "$1" "$2")
  [ -n "$lpm_miss" ] || return 0
  if [ -n "${5:-}" ] && command -v lists_carry >/dev/null 2>&1; then
    lpm_lc=$(lists_carry "${4:-}" "$5" "$1" "$2" jobs)
    case "$lpm_lc" in yes*) lists_carry_say "${lpm_lc#yes }" >&2; return 0 ;; esac
  fi
  printf '%s\n' "$lpm_miss"
}

# line_jobs_wanted CLASSES: "app" and/or "screens", a word a line, when CLASSES call for that job (the classes ci.yml's own "if"
# lines name, matched as whole words, as proof_missing reads them). Pure.
line_jobs_wanted() {
  for ljw_job in app screens; do
    ljw_want="app core deps tests other"; [ "$ljw_job" = app ] || ljw_want="app other"
    for ljw_c in $1; do case " $ljw_want " in *" $ljw_c "*) echo "$ljw_job"; break ;; esac; done
  done
}

# line_parts_unread CLASSES RULES: every part CLASSES call for, test parts and jobs, said as not read, in line_parts_proof's form,
# for a head whose words could not be read: unreadable is never a pass and never a failure of the change.
line_parts_unread() {
  { class_parts "$1" "$2" | cut -f1; line_jobs_wanted "$1"; } | sed '/^$/d' | while IFS= read -r lpu_name; do
    echo "$lpu_name: its words on this commit could not be read, so \"CI part: $lpu_name\" is not taken as passed"
  done
}

# line_parts_say CLASSES RULES LINES SHA [BASE]: required_parts_say, except that a head the line checked has no "tests (NAME)" runs:
# its test parts are the line's own words on that head (line_parts_proof). Words that cannot be read are one line saying so.
line_parts_say() {
  if [ "$(line_decides "$3" "${4:-}")" = yes ]; then
    lps_rc=0; lps_miss=$(line_parts_proof "$1" "$2" "${4:-}") || lps_rc=$?
    [ "$lps_rc" -eq 0 ] || lps_miss="tests: its words on this commit could not be read, so its test parts are not taken as passed"
  else
    lps_miss=$(required_parts_say "$1" "$2" "$3")
  fi
  # With the head and its base named: a head that only makes the generated lists over a green one had its parts left
  # out on purpose (#4540, as the pull request's own run reads it); the reason is said on stderr, and no part is missing.
  if [ -n "$lps_miss" ] && [ -n "${5:-}" ] && command -v lists_carry >/dev/null 2>&1; then
    lps_lc=$(lists_carry "$4" "$5" "$1" "$2" parts)
    case "$lps_lc" in yes*) lists_carry_say "${lps_lc#yes }" >&2; return 0 ;; esac
  fi
  [ -z "$lps_miss" ] || printf '%s\n' "$lps_miss"
}

# line_word_hides WORDS: "yes" when some part's pass lies under a newer "pending" or "error". WORDS is "context<TAB>state", newest first.
line_word_hides() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' '$1 !~ /^CI part: / { next }
    $2 == "pending" || $2 == "error" { over[$1] = 1; next }
    $2 == "success" && over[$1] { print "yes"; exit }
    { over[$1] = 0 }'
}

# line_word WORDS NAME: the state that stands for "CI part: NAME" in WORDS ("context<TAB>state<TAB>address", newest first),
# "missing" for none. The newest, except over a pass whose address names the same base ("#on-SHA") as every newer
# "pending" or "error": that pass stands. A "failure" newer than it decides as ever.
line_word() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v n="CI part: $2" '
    $1 != n { next }
    { b = $3; if (!sub(/.*#on-/, "", b)) b = "" }
    top == "" { top = $2 }
    $2 == "pending" || $2 == "error" { if (b != "") over[b] = 1; next }
    { last = $2; lastb = b; exit }
    END {
      if (top == "") { print "missing"; exit }
      if (last == "success") { for (x in over) if (x != lastb) { print top; exit } print "success"; exit }
      print top
    }'
}

# line_parts_proof CLASSES RULES SHA [jobs]: for a head the line decided, what required_parts_say says for a head whose own run
# ran its parts, read from the words the line wrote: each test part CLASSES calls for under RULES must show "CI part: NAME"
# as success on exactly SHA. One line each for a part with no word or a word that is not a pass, in required_parts_say's
# form (NAME first, then why), naming the check as the page shows it. Ends 2 when the words cannot be read, never "failed":
# unreadable is not a verdict. The newest word of a name decides, save that a "pending" or "error" over a pass of the same
# base is a part's late second run, and the pass stands (#6709). With "jobs", "app" and "screens" are asked too where CLASSES call
# for them (line_jobs_wanted), in the form proof_missing says them.
line_parts_proof() {
  if reads_have status "$3" 2>/dev/null; then lpp_words=$(reads_contexts "$3"); else lpp_words=$(gh api "repos/{owner}/{repo}/commits/$3/statuses?per_page=100" --jq '.[] | [.context, .state] | @tsv' 2>/dev/null) || return 2; fi
  # A pass lies under a later "pending" or "error": only the addresses say whether both are of one base.
  if [ "$(line_word_hides "$lpp_words")" = yes ]; then
    lpp_words=$(gh api "repos/{owner}/{repo}/commits/$3/statuses?per_page=100" --jq '.[] | [.context, .state, (.target_url // "")] | @tsv' 2>/dev/null) || return 2
  fi
  printf '%s\n' "$(class_parts "$1" "$2")" | while IFS="$(printf '\t')" read -r lpp_name lpp_cmd; do
    [ -n "$lpp_name" ] || continue
    lpp_why=$(printf '%s\n' "$2" | tr -d '\r' | awk -v n="$lpp_name" '
      { sub(/#.*/, "") } $1 != "!parts" { next }
      { rest = $0; sub(/^[ \t]*!parts[ \t]+[^ \t]+[ \t]*/, "", rest); m = split(rest, ps, ";")
        for (i = 1; i <= m; i++) { p = ps[i]; gsub(/^[ \t]+/, "", p); if (index(p, n "=") == 1) { c = $2; gsub(/,/, ", ", c); print c; exit } } }')
    lpp_state=$(line_word "$lpp_words" "$lpp_name")
    case "$lpp_state" in
      success) ;;
      missing) echo "$lpp_name: its class ($lpp_why) calls for this test part, on its \"!parts\" line of classes.txt, but \"CI part: $lpp_name\" has not run on this commit" ;;
      *) echo "$lpp_name: its class ($lpp_why) calls for this test part, on its \"!parts\" line of classes.txt, but \"CI part: $lpp_name\" is $lpp_state on this commit, not passed" ;;
    esac
  done
  [ "${4:-}" = jobs ] || return 0
  for lpp_job in $(line_jobs_wanted "$1"); do
    lpp_state=$(line_word "$lpp_words" "$lpp_job")
    case "$lpp_state" in
      success) ;;
      missing) echo "$lpp_job: its classes call for the \"$lpp_job\" job, but \"CI part: $lpp_job\" has not run on this commit" ;;
      *) echo "$lpp_job: its classes call for the \"$lpp_job\" job, but \"CI part: $lpp_job\" is $lpp_state on this commit, not passed" ;;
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
  lr_states=$(line_said "$2") || lr_states=""
  case "$(line_status_word "$lr_states")" in
    green) echo green ;;
    red) echo red ;;
    *) line_unstarted_note "$2" "$lr_states"; echo pending ;;
  esac
}

# line_unstarted_say STATES: "yes" when the newest "CI passed" word of a head is the sign-off's "waiting for the line".
line_unstarted_say() {
  case "$(printf '%s\n' "${1:-}" | tr -d '\r' | awk 'NF { print; exit }')" in
    pending*"Waiting for SipNShip's line"*) echo yes ;;
    *) echo no ;;
  esac
}

# line_unstarted_note SHA STATES: leaves a mark in the round's folder on a head that waits for the line with none of its
# parts started (no "CI part: " word on it), and removes the mark otherwise; the drain counts the marks to say so (#4670).
# One more read, only for a head that waits for the line.
line_unstarted_note() {
  [ -n "${flaky_dir:-}" ] || return 0
  rm -f "$flaky_dir/unstarted-$1" 2>/dev/null
  [ "$(line_unstarted_say "$2")" = yes ] || return 0
  lun_parts=$(gh api "repos/{owner}/{repo}/commits/$1/statuses?per_page=100" --jq '[.[] | select(.context | startswith("CI part: "))] | length' 2>/dev/null | tr -d '\r') || return 0
  [ "$lun_parts" = 0 ] || return 0
  mkdir -p "$flaky_dir" 2>/dev/null || return 0
  : > "$flaky_dir/unstarted-$1"
}

# turn_line_busy BATCH: "RUNNING WAITING", how many of the line's parts for BATCH are on a machine and how many are queued
# (the runs it started for that change, "dispatched (part) for #N", one REST call); "0 0" when none is left, which is the line
# gone silent; "unread" when GitHub could not be read. The same counts are left in turn.busy-BATCH for the log (#5591): a batch
# whose parts are still queued or running is being checked, however long that has taken, and is never closed for the time.
turn_line_busy() {
  rm -f "$flaky_dir/turn.busy-$1" 2>/dev/null || true
  tlb_rows=$(gh api "repos/{owner}/{repo}/actions/runs?branch=${base:-main}&event=workflow_dispatch&per_page=100" --jq '.workflow_runs[] | select(.status != "completed") | [.status, .display_title] | @tsv' 2>/dev/null) || { echo unread; return 0; }
  tlb_out=$(printf '%s\n' "$tlb_rows" | tr -d '\r' | awk -F'\t' -v n="$1" '$2 ~ ("^dispatched \\(.*\\) for #" n "$") { if ($1 == "in_progress") r++; else w++ } END { print r + 0, w + 0 }')
  [ "$tlb_out" = "0 0" ] || { mkdir -p "$flaky_dir" 2>/dev/null || true; echo "$tlb_out" > "$flaky_dir/turn.busy-$1" 2>/dev/null || true; }
  echo "$tlb_out"
}

# turn_busy_say BATCH: says what turn_batch_live just read of the line's parts for BATCH, when it kept the batch open for them.
turn_busy_say() {
  if [ -s "$flaky_dir/turn.signoff-$1" ]; then
    read -r tbw_p tbw_t < "$flaky_dir/turn.signoff-$1" || true
    if [ "${tbw_p:-0}" = "${tbw_t:-x}" ]; then say "round ${round:-0}: batch #$1: every part passed; waiting for the sign-off."; else say "round ${round:-0}: batch #$1: ${tbw_p:-0} of ${tbw_t:-0} parts passed, none failed; waiting for the line to finish."; fi
    return 0
  fi
  [ -s "$flaky_dir/turn.busy-$1" ] || return 0
  read -r tbw_r tbw_w < "$flaky_dir/turn.busy-$1" || true
  say "round ${round:-0}: batch #$1 is still being checked: ${tbw_r:-0} running, ${tbw_w:-0} waiting; the queue does not close it for the time it has taken."
}

# turn_line_signoff BATCH [SHA]: whether the line has truly left BATCH, read only for a batch past the limit with none of its parts
# queued or running (#5613): "left" when no part was ever started for its head, or a part ended without passing (its newest "CI part: "
# status is a failure or error) and nothing replaced it; "signoff P T" when no part failed and none is missing, P of its T parts
# passed (every part passed when P = T, and only the sign-off is not yet written); "unread" when GitHub could not be read. One
# REST call (the head's statuses; its head from turn.head-BATCH, which turn_line_waits left, or SHA, else one more). A sign-off
# that never comes ends by the line's own health rules (core lineHealth: a change waited an hour in the line, GitHub unanswered ten
# minutes, one head ended twice with no verdict), which give the order back; no clock is added here.
turn_line_signoff() {
  rm -f "$flaky_dir/turn.signoff-$1" 2>/dev/null || true
  tls_sha=${2:-}; [ -n "$tls_sha" ] || tls_sha=$(cat "$flaky_dir/turn.head-$1" 2>/dev/null | tr -d '\r')
  [ -n "$tls_sha" ] || tls_sha=$(gh api "repos/{owner}/{repo}/pulls/$1" --jq .head.sha 2>/dev/null | tr -d '\r') || { echo unread; return 0; }
  [ -n "$tls_sha" ] || { echo unread; return 0; }
  tls_rows=$(gh api "repos/{owner}/{repo}/commits/$tls_sha/statuses?per_page=100" --jq '[.[] | select(.context | startswith("CI part: "))] | reduce .[] as $s ({}; .[$s.context] //= $s.state) | .[]' 2>/dev/null) || { echo unread; return 0; }
  tls_out=$(printf '%s\n' "$tls_rows" | tr -d '\r' | awk 'NF { t++; if ($1 == "success") p++; else if ($1 == "failure" || $1 == "error") f++ } END { if (t == 0 || f > 0) print "left"; else print "signoff", p + 0, t }')
  case "$tls_out" in signoff*) mkdir -p "$flaky_dir" 2>/dev/null || true; echo "${tls_out#signoff }" > "$flaky_dir/turn.signoff-$1" 2>/dev/null || true ;; esac
  echo "$tls_out"
}

# line_keeps_batch BATCH AGE LIMIT RUNS: "yes" when BATCH, past LIMIT seconds (AGE), is still being checked by the line and so is
# still in its run (#5591): its own runs (RUNS, one status a line) are not on a machine, it left its checks to the line, and the line
# has parts of it queued or running (turn_line_busy). "no" when the line has gone silent, cannot be read, or the batch's own run is going.
line_keeps_batch() {
  [ "${2:-0}" -ge "${3:-1800}" ] || { echo no; return 0; }
  ! printf '%s\n' "${4:-}" | grep -qxE 'queued|in_progress|waiting|pending|requested' || { echo no; return 0; }
  [ "$(turn_line_waits "$1")" = yes ] || { echo no; return 0; }
  case "$(turn_line_busy "$1")" in
    unread) echo no ;;
    "0 0") case "$(turn_line_signoff "$1")" in left) echo no ;; *) echo yes ;; esac ;; # every part passed and only the sign-off is missing: kept (#5613)
    *) echo yes ;;
  esac
}
