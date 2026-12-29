#!/bin/sh
# What keeps a held change out of a batch.
# Sourced by scripts/ci/merge-queue.sh after held.sh; functions only.

# batch_waiting_load: the issues waiting on the owner, read into bh_wait_list at most once a minute, so a round that
# asks about every change of every open batch reads them once, not once a change.
batch_waiting_load() {
  # Kept in the queue's own folder, since the caller runs in a command substitution and a variable would be lost.
  bw_t=$(date +%s); bw_f="$flaky_dir/waiting-issues.cache"
  bw_at=$(sed -n 1p "$bw_f" 2>/dev/null | tr -cd '0-9')
  if [ -n "$bw_at" ] && [ $((bw_t - bw_at)) -lt 60 ] && [ $((bw_t - bw_at)) -ge 0 ]; then bh_wait_list=$(sed 1d "$bw_f"); return 0; fi
  bh_wait_list=$(waiting_issue_numbers) || bh_wait_list=""
  { printf '%s\n' "$bw_t"; printf '%s\n' "$bh_wait_list"; } > "$bw_f" 2>/dev/null || true
}

# batch_member_hold_why PR
# Why an open pull request must not be in a batch, from its own hold wherever it is written (the queue:hold label, a
# "Queue: hold" line, a pause), from the issue it closes waiting on the owner, or from its own files: a design with an
# open decision, or one that builds nothing, which the owner has not read (#4080). Nothing when it is free, and nothing
# when a read fails, since a failed read never holds anything. Never takes a hold off: leaving a held change out is
# right, and letting it go is the owner's alone. REST only.
batch_member_hold_why() {
  bh_rs=$(printf '\036')
  bh_raw=${2:-} # the caller's own read of this moment, in the same shape, when it has one (batch_members_open, #6229)
  [ -n "$bh_raw" ] || bh_raw=$(gh api "repos/{owner}/{repo}/pulls/$1" --jq '.state + "\u001e" + ([.labels[].name] | join("\n")) + "\u001e" + (.body // "")' 2>/dev/null | tr -d '\r') || bh_raw=""
  [ -n "$bh_raw" ] || return 0
  bh_state=${bh_raw%%"$bh_rs"*}; bh_rest=${bh_raw#*"$bh_rs"}
  bh_labels=${bh_rest%%"$bh_rs"*}; bh_body=${bh_rest#*"$bh_rs"}
  [ "$bh_state" = open ] || return 0
  bh_why=$(held_reason "$bh_labels" "$bh_body")
  [ -z "$bh_why" ] || { printf '%s\n' "$bh_why"; return 0; }
  [ -f "${here:-scripts/ci}/waiting-hold-lib.sh" ] && . "${here:-scripts/ci}/waiting-hold-lib.sh"
  # The owner's own press wins: a change on the Land now or Land next list is never left out for a read or a wait (the
  # labels and the line, above, are still a hold: a land request is refused for those, requests.sh).
  bh_ask=" $({ cat "$flaky_dir/rush.list" 2>/dev/null || true; cut -f3 "$flaky_dir/rush.asked" 2>/dev/null || true; } | tr -d '\r' | tr '\n' ' ') "
  case "$bh_ask" in *" $1 "*) return 0 ;; esac
  if command -v prs_closing_waiting >/dev/null 2>&1; then
    batch_waiting_load
    bh_wait=$(prs_closing_waiting "$(printf '%s\t%s' "$1" "$(printf '%s' "$bh_body" | tr '\n' ' ')")" "$bh_wait_list" | cut -f2) || bh_wait=""
    if [ -n "$bh_wait" ]; then echo "the issue it closes waits for your answer"; return 0; fi
  fi
  bh_read=$(batch_reading_why "$1"); [ -z "$bh_read" ] || { printf '%s\n' "$bh_read"; return 0; } # a change being read, or sent back (#5078)
  [ "${QUEUE_HOLD_DESIGNS:-on}" != off ] || return 0 # a project that does not hold its designs leaves none out
  bh_files=$(pr_design_files "$1") || bh_files=""
  [ -n "$bh_files" ] || return 0
  bh_why=$(design_change_why "${bh_files%%"$bh_rs"*}" "${bh_files#*"$bh_rs"}")
  [ -n "$bh_why" ] || return 0
  # A design the owner has read, and that no commit has changed since, is free (#3543).
  [ "$(pr_approval_state "$1" | cut -f1)" != kept ] || return 0
  echo "$bh_why, and it waits for your read"
  return 0
}

# batch_reading_why PR: why a change that another agent is reading, or that the reading sent back, joins no batch
# (specs/009-queue-requests, "A change is read by another agent before it lands", #5078). The drive leaves one mark on the
# change a reading is made of (`<!-- sipnship-reading head=SHA state=reading|sound|sent-back findings=N -->`); the latest
# mark for the change's current head counts, a mark of an earlier head says nothing. A change nothing has read, and one
# whose reading is sound, is free; only a mark from someone who may write to the repository counts (reading_marks); with the rule off the queue lands on green as it did, and narrowed to shared code a change elsewhere is free.
# QUEUE_READING_HOLD=off turns it off. Nothing when a read fails, since a failed read never holds anything. REST only.
batch_reading_why() {
  [ "${QUEUE_READING_HOLD:-on}" != off ] || return 0
  # The rule "Another agent reads a change before it lands" turned off on Rules: the queue lands on green.
  ! ( . "${QUEUE_RULES_LIB:-scripts/ci/rules-lib.sh}" && rule_off_day change-read ) >/dev/null 2>&1 || return 0
  brw_head=$(pr_field "$1" 2 2>/dev/null) || brw_head=""
  [ -n "$brw_head" ] && [ "$brw_head" != null ] || return 0 # the head the round already read; no read of its own
  brw_state=$( . "${QUEUE_RULES_LIB:-${here:-scripts/ci}/rules-lib.sh}" && reading_marks "$1" | awk -v head="$brw_head" '
    /<!-- sipnship-reading / && index($0, "head=" head " ") { s = $0; sub(/.*state=/, "", s); sub(/ .*/, "", s); last = s }
    END { print last }') || brw_state=""
  [ -n "$brw_state" ] && [ "$brw_state" != sound ] || return 0
  # Narrowed on Rules to shared code, sign-in, money or data: a change touching none is not held by an earlier mark.
  ( . "${QUEUE_RULES_LIB:-${here:-scripts/ci}/rules-lib.sh}" && reading_reaches "$1" ) || return 0
  case "$brw_state" in
    reading) echo "another agent is still reading it" ;;
    sent-back) echo "another agent read it and sent it back with something to fix" ;;
  esac
  return 0
}

# batch_close_held BP: an open batch BP that carries a change held for a read, a hold or a pause (batch_member_hold_why)
# is closed at once with the reason, its checks stopped (close_pr), and put together again without that change by the
# round that follows. Returns 0 when it closed the batch (adding it to $settled), 1 when it left it. A change let past
# a hold by hand (QUEUE_HELD_OK) stays. A batch's own pull request is never read here, so it is never held or written
# on for a read. QUEUE_BATCH_HELD_CHECK=off turns it off.
batch_close_held() {
  bch_of=""
  [ "${QUEUE_BATCH_HELD_CHECK:-on}" != off ] || return 1
  bch_pr=$(gh api "repos/{owner}/{repo}/pulls/$1" --jq '"\(.head.sha)\n\(.body // "")"' 2>/dev/null | tr -d '\r') || return 1
  [ -z "$bch_pr" ] || bch_of=$1 # old_batch_settle, next when the batch is left, takes this read (#6229)
  for bch_m in $(batch_members "$(printf '%s\n' "$bch_pr" | sed 1d)"); do
    case " ${QUEUE_HELD_OK:-} " in *" $bch_m "*) continue ;; esac
    bch_why=$(batch_member_hold_why "$bch_m")
    [ -n "$bch_why" ] || continue
    close_pr "$1" "A pull request in this batch ($bch_m) is held ($bch_why), and a held change joins no batch. Closed with its checks stopped; the other changes are put together again without it, and it goes in only when you let it go." || true
    say "round ${round:-0}: closed batch #$1, since #$bch_m in it is held ($bch_why); the others are put together again without it."
    settled="$settled $1"
    return 0
  done
  return 1
}

# batch_left_reopened BP SHA: true when a person opened batch BP again and a check of its head SHA has not ended: it is
# left alone until that check ends, never closed on the result of the run before. A run list that cannot be read counts
# as still going; a batch nobody reopened, or whose history cannot be read, is settled as any other.
batch_left_reopened() {
  [ -n "${2:-}" ] || return 1
  blo_n=$(gh api "repos/{owner}/{repo}/issues/$1/events?per_page=100" --jq '[.[] | select(.event == "reopened")] | length' 2>/dev/null | tr -d '\r') || return 1
  [ "${blo_n:-0}" -gt 0 ] 2>/dev/null || return 1
  blo_runs=$(gh api "repos/{owner}/{repo}/actions/workflows/${QUEUE_CI_WORKFLOW:-ci.yml}/runs?head_sha=$2&per_page=20" --jq '.workflow_runs[].status' 2>/dev/null) || return 0
  printf '%s\n' "$blo_runs" | tr -d '\r' | grep -qxE 'queued|in_progress|waiting|pending|requested'
}

# batch_red_named BP BM SHA: what made red batch BP red, for its closing note: the parts that failed, and the member its
# failed test follows when one can be told; nothing when neither can be read.
batch_red_named() {
  brn_part=$(red_failed_checks "$(check_lines "$3" 2>/dev/null)" "${QUEUE_SUMMARY_CHECK:-CI passed}")
  brn_member=""
  if command -v batch_culprit >/dev/null 2>&1; then
    brn_ref=$(gh api "repos/{owner}/{repo}/pulls/$1" --jq .head.ref 2>/dev/null | tr -d '\r') || brn_ref=""
    [ -z "$brn_ref" ] || brn_member=$(batch_culprit "$2" "$(batch_failed_all "$brn_ref")") || brn_member=""
  fi
  [ -z "$brn_part" ] || printf ' The part that failed: %s.' "${brn_part#job }"
  [ -z "$brn_member" ] || printf ' The failing test follows the files of #%s.' "$brn_member"
  return 0
}
