#!/bin/sh
# Pause and resume a change (spec 009, "Pause and resume").
# Sourced by scripts/ci/queue/requests.sh; functions only.
#
# A pause holds a change for orchestration: one label, "queue:paused", which
# held_reason reads (PAUSED_WHY), so the change joins no batch and lands on no
# request. It asks nobody anything: no comment, no mention, no issue moved to
# waiting on the owner. Resume takes the one label off, which is everything
# the pause set, so the change is landable again. Each answers with the state
# read back from the change, never a hopeful word.

# pause_outcome KIND LABELS: what a pause or a resume answers, read from the
# change's labels after the write (one a line). A pause whose label is not on
# yet answers nothing, so it is tried again at the next tick.
pause_outcome() {
  if printf '%s\n' "$2" | tr -d '\r' | grep -qix 'queue:paused'; then
    [ "$1" = pause ] && echo paused || echo still-paused
  else
    [ "$1" = pause ] || echo resumed
  fi
  return 0
}

# held_answer WHY: the answer a land request gets on a held change: "land-paused"
# (not landed, the change is paused on purpose) for a pause, "held" for every
# other hold. A pause's own answer, "paused", says a pause was made: it is not
# what a person who asked for a landing needs to read.
held_answer() {
  if [ "$1" = "${PAUSED_WHY:-}" ]; then echo land-paused; else echo held; fi
}

# held_answer_words WHY: held_answer's answer in plain words for the queue's log, so the log never names the
# outcome's inner word ("land-paused", "held"): that word belongs to the service, not to a reader.
held_answer_words() {
  if [ "$1" = "${PAUSED_WHY:-}" ]; then echo "not landed, because it is paused"; else echo "not landed, because it is held"; fi
}

# held_phrase WHY: how a log line names what set a change aside: plain words for a
# pause, the hold's own reason for every other hold.
held_phrase() {
  if [ "$1" = "${PAUSED_WHY:-}" ]; then echo "paused on purpose"; else printf '%s\n' "$1"; fi
}

# The label alone says nothing of who put a pause or a hold on, so the queue keeps it from the request it honoured:
# $flaky_dir/pause.by is "PR<TAB>who" a line, $flaky_dir/hold.by "PR<TAB>who<TAB>why". A change with no record (put on
# by hand, or by another machine's drain) is named without a person.

# record_by FILE PR [FIELDS]: the line for PR replaced by "PR<TAB>FIELDS"; with no FIELDS it is taken out. Never fatal.
record_by() {
  [ -n "${flaky_dir:-}" ] || return 0
  { awk -F'\t' -v n="$2" '$1 != n' "$flaky_dir/$1" 2>/dev/null || true; [ -z "${3:-}" ] || printf '%s\t%s\n' "$2" "$3"; } > "$flaky_dir/$1.new" 2>/dev/null &&
    mv "$flaky_dir/$1.new" "$flaky_dir/$1" 2>/dev/null || true
  return 0
}

# record_keep FILE NUMBERS: only the records of the changes in NUMBERS stay, so a label taken off by hand takes its
# record with it and a later one is never told as the old request's.
record_keep() {
  [ -s "${flaky_dir:-.}/$1" ] || return 0
  awk -F'\t' -v k=" $(printf '%s' "$2" | tr '\n' ' ') " 'index(k, " " $1 " ")' "$flaky_dir/$1" > "$flaky_dir/$1.new" 2>/dev/null &&
    mv "$flaky_dir/$1.new" "$flaky_dir/$1" 2>/dev/null || true
  return 0
}

# paused_names NUMBERS: the paused changes as the log names them, " #N" each, with who paused it when that is known.
paused_names() {
  for pn_n in $1; do
    pn_by=$(awk -F'\t' -v n="$pn_n" '$1 == n { print $2; exit }' "${flaky_dir:-.}/pause.by" 2>/dev/null || true)
    if [ -n "$pn_by" ]; then printf ' #%s (paused by %s)' "$pn_n" "$pn_by"; else printf ' #%s' "$pn_n"; fi
  done
}

# hold_words PR: a held change's hold in its card's words: a wait is "waiting its turn", a hold a request placed
# names who asked, and one nobody can be traced to is held for a read.
hold_words() {
  hw_by=$(awk -F'\t' -v n="$1" '$1 == n { print $2; exit }' "${flaky_dir:-.}/hold.by" 2>/dev/null || true)
  hw_why=$(awk -F'\t' -v n="$1" '$1 == n { print $3; exit }' "${flaky_dir:-.}/hold.by" 2>/dev/null || true)
  case "$hw_why" in
    "Held to wait its turn"* | "Waiting its turn"*) echo "waiting its turn" ;;
    "Held for you to read"*) echo "held for you to read" ;;
    *) if [ -n "$hw_by" ]; then echo "held at $hw_by's request"; else echo "held for you to read"; fi ;;
  esac
}

# held_each NUMBERS PAIRS: the held changes as the log names them, " #N (why)" each; one held through its issue says so
# (waiting-hold-lib.sh's held_names), every other one says its hold (hold_words).
held_each() {
  for he_n in $1; do
    he_one=" #$he_n"
    ! command -v held_names >/dev/null 2>&1 || he_one=$(held_names "$he_n" "$2")
    if [ "$he_one" = " #$he_n" ]; then he_one=" #$he_n ($(hold_words "$he_n"))"; fi
    printf '%s' "$he_one"
  done
}

# requests_pause ID KIND PR [WHO]: honour a pause or a resume on an open change.
# Writes nothing but the label; the answer is the labels read back.
requests_pause() {
  case "$2" in
    pause) gh_write api -X POST "repos/{owner}/{repo}/issues/$3/labels" -f "labels[]=queue:paused" >/dev/null 2>&1 || true ;;
    resume) gh_write api -X DELETE "repos/{owner}/{repo}/issues/$3/labels/queue:paused" >/dev/null 2>&1 || true ;;
    *) return 0 ;;
  esac
  rp_labels=$(gh api "repos/{owner}/{repo}/issues/$3/labels" --jq '[.[].name] | join(",")' 2>/dev/null) || return 0
  rp_out=$(pause_outcome "$2" "$(printf '%s' "$rp_labels" | tr -d '\r' | tr ',' '\n')")
  [ -z "$rp_out" ] || requests_answer "$1" "$2" "$3" "$rp_out"
  case "$rp_out" in
    paused) record_by pause.by "$3" "${4:-}" ;;
    resumed) record_by pause.by "$3" ;;
  esac
  # Its checks, stopped for a rush while it was paused (and not started again after the rush, rush_resume_one),
  # start now that it is resumed.
  if [ "$rp_out" = resumed ]; then pause_restart "$3" || true; fi
  # A paused change's checks use no machines: with the line off, a run going on its current head is stopped, and
  # pause_restart starts it again when the change is resumed (#5518, #3794); with the line on, it runs to its end.
  if [ "$rp_out" = paused ]; then pause_stop "$3" || true; fi
  [ -z "$rp_out" ] || pause_words "$3" || true
  return 0
}

# The words of a check still waiting for SipNShip's line on a change's head, and its words while the change is paused:
# the line sends a paused change nowhere, so "waiting for a machine" would not be true of it (#6253).
PW_PART="Waiting for a machine in line"
PW_PART_PAUSED="Waiting because this change is paused; resume it and what is unsent is sent"
PW_SUM="Waiting for SipNShip's line to check this change"
PW_SUM_PAUSED="Waiting for SipNShip's line, which sends nothing while this change is paused"

# pause_words PR: an open change's waiting checks (pending, naming no run) are said as paused while it carries the
# label, and as waiting again once it does not. Read from the change itself, so it is safe to run any number of
# times. $flaky_dir/pause.words keeps the changes said as paused, so a label taken off by hand is put right too.
# Written with this step's own token, then the queue's; never fatal.
pause_words() {
  pw_info=$(gh api "repos/{owner}/{repo}/pulls/$1" --jq '"\(.state)\t\(.head.sha)\t\([.labels[].name] | join(","))"' 2>/dev/null | tr -d '\r') || return 0
  case "$(printf '%s' "$pw_info" | cut -f1)" in
    open) ;;
    closed) record_by pause.words "$1"; return 0 ;;
    *) return 0 ;;
  esac
  pw_sha=$(printf '%s' "$pw_info" | cut -f2)
  pw_paused=no; ! printf '%s' "$pw_info" | cut -f3 | tr ',' '\n' | grep -qix 'queue:paused' || pw_paused=yes
  pw_states=$(gh api "repos/{owner}/{repo}/commits/$pw_sha/status?per_page=100" --jq '.statuses[] | [.context, .state, (.target_url // ""), (.description // "")] | @tsv' 2>/dev/null | tr -d '\r') || return 0
  pw_new=$(printf '%s\n' "$pw_states" | awk -F'\t' -v OFS='\t' -v paused="$pw_paused" -v p="$PW_PART" -v pp="$PW_PART_PAUSED" -v s="$PW_SUM" -v sp="$PW_SUM_PAUSED" '
    $2 != "pending" || $3 != "" { next }
    { if ($1 ~ /^CI part: /) { a = p; b = pp } else if ($1 == "CI passed") { a = s; b = sp } else next
      if (paused == "yes" && $4 == a) print $1, b; else if (paused == "no" && $4 == b) print $1, a }')
  pw_refused=""
  while IFS="$(printf '\t')" read -r pw_context pw_word; do
    [ -n "$pw_context" ] || continue
    gh api "repos/{owner}/{repo}/statuses/$pw_sha" -f state=pending -f context="$pw_context" -f description="$pw_word" >/dev/null 2>&1 ||
      gh_write api "repos/{owner}/{repo}/statuses/$pw_sha" -f state=pending -f context="$pw_context" -f description="$pw_word" >/dev/null 2>&1 || pw_refused=yes
  done <<PW_EOF
$pw_new
PW_EOF
  if [ -n "$pw_refused" ]; then say "pause: #$1's waiting checks could not be renamed; GitHub refused the write."; return 0; fi
  if [ "$pw_paused" = yes ]; then record_by pause.words "$1" yes; else record_by pause.words "$1"; fi
  return 0
}

# pause_words_look: once for each set of paused changes a round reads (paused.now), put the words right on those and
# on the ones said as paused before: a change opened paused, or labelled or unlabelled by hand, asks no request.
pause_words_look() {
  pwl_now=$(tr '\n' ' ' 2>/dev/null < "$flaky_dir/paused.now" || true)
  [ "${pwl_last-unread}" != "$pwl_now" ] || return 0
  pwl_last=$pwl_now
  for pwl_n in $({ printf '%s\n' $pwl_now; cut -f1 "$flaky_dir/pause.words" 2>/dev/null || true; } | awk 'NF && !s[$0]++'); do
    pause_words "$pwl_n" || true
  done
  return 0
}

# pause_stop PR: stop the runs of a change just paused that are still queued or going on its current head. Says so in
# the log; never fatal, a read or write that fails leaves the run as it was. A run already finished is left alone.
# Only with the line for runners off: with it on, a paused change is sent to no machine again and what was already
# sent runs to its end (spec 009, "The line for runners", "Pause and resume"); with the switch unread, nothing is
# stopped either, since a run that finishes costs less than one cancelled against the spec.
pause_stop() {
  case "$(pause_line_word)" in
    off) ;;
    on) say "pause: #$1 is paused; the line sends it to no machine, and checks already sent run to their end."; return 0 ;;
    *) say "pause: #$1 is paused; the line's switch could not be read, so checks already sent run to their end."; return 0 ;;
  esac
  ps_info=$(gh api "repos/{owner}/{repo}/pulls/$1" --jq '"\(.state)\t\(.head.ref)\t\(.head.sha)"' 2>/dev/null | tr -d '\r') || return 0
  [ "${ps_info%%	*}" = open ] || return 0
  ps_rest=${ps_info#*	}; ps_ref=${ps_rest%%	*}; ps_sha=${ps_rest#*	}
  ps_ids=$(gh api "repos/{owner}/{repo}/actions/workflows/${QUEUE_CI_WORKFLOW:-ci.yml}/runs?branch=$ps_ref&per_page=20" --jq ".workflow_runs[] | select(.head_sha == \"$ps_sha\" and .status != \"completed\") | .id" 2>/dev/null | tr -d '\r') || return 0
  for ps_id in $ps_ids; do
    if gh_write api -X POST "repos/{owner}/{repo}/actions/runs/$ps_id/cancel" >/dev/null 2>&1; then
      say "pause: #$1's running checks are stopped; they start again when it is resumed."
    fi
  done
  return 0
}

# pause_line_word: the line for runners read now, "on" or "off" (queue/line-batch.sh's line_switch_live), or
# "unknown" when it cannot be read. Never fatal.
pause_line_word() {
  command -v line_switch_live >/dev/null 2>&1 || { [ -n "${here:-}" ] && [ -f "$here/queue/line-batch.sh" ] && . "$here/queue/line-batch.sh"; } || true
  command -v line_switch_live >/dev/null 2>&1 || { echo unknown; return 0; }
  line_switch_live 2>/dev/null || echo unknown
  return 0
}

# pause_restart PR: a change just resumed whose newest run on its current head was cancelled (stopped for a rush while
# it was paused) has that run's failed jobs started again, once; a run going, finished or none is left alone. Says
# so in the log; never fatal, a read or write that fails is left for the drain's own re-run of a cancelled run.
pause_restart() {
  pr_info=$(gh api "repos/{owner}/{repo}/pulls/$1" --jq '"\(.state)\t\(.head.ref)\t\(.head.sha)"' 2>/dev/null | tr -d '\r') || return 0
  [ "${pr_info%%	*}" = open ] || return 0
  pr_rest=${pr_info#*	}; pr_ref=${pr_rest%%	*}; pr_sha=${pr_rest#*	}; pr_sha=${pr_sha%%	*}
  pr_runs=$(gh api "repos/{owner}/{repo}/actions/workflows/${QUEUE_CI_WORKFLOW:-ci.yml}/runs?branch=$pr_ref&per_page=20" --jq '.workflow_runs[] | [.id, .head_sha, .status, (.conclusion // "")] | @tsv' 2>/dev/null | tr -d '\r') || return 0
  pr_pick=$(printf '%s\n' "$pr_runs" | awk -F'\t' -v h="$pr_sha" '$2 == h { print $1 "\t" $3 "\t" $4; exit }')
  [ "$(printf '%s' "$pr_pick" | cut -f2)" = completed ] && [ "$(printf '%s' "$pr_pick" | cut -f3)" = cancelled ] || return 0
  # A rush has the machines alone: nothing starts now. The change is noted among the checks the rush stopped, so
  # the rush's own restart (rush_resume_one) starts it, the way it starts every other, once the rush has landed.
  pr_for=$(printf '%s\n' "${rt_rush:-}" | awk 'NF { print $1; exit }')
  if [ -n "$pr_for" ]; then
    printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$(printf '%s' "$pr_pick" | cut -f1)" "$(date +%s)" "$pr_sha" "$pr_for" >> "$flaky_dir/rush.paused" 2>/dev/null || true
    say "resume: #$1 is resumed while #$pr_for has the machines, so its stopped checks start again when that has landed."
    return 0
  fi
  # A batch in its run has the machines first: the resumed change's stopped checks wait for it, noted as the batch's own
  # waits are (queue/turn.sh), and start once when it has landed or been closed (#3912).
  pr_bat=$(command -v turn_batch_now >/dev/null 2>&1 && turn_batch_now || true)
  if [ -n "$pr_bat" ]; then
    if ! awk -F'\t' -v p="$1" '$1 == p { f = 1 } END { exit !f }' "$flaky_dir/rush.paused" 2>/dev/null; then
      printf '%s\t%s\t%s\t%s\t%s\tbatch\n' "$1" "$(printf '%s' "$pr_pick" | cut -f1)" "$(date +%s)" "$pr_sha" "$pr_bat" >> "$flaky_dir/rush.paused" 2>/dev/null || true
      ! command -v rush_pause_record >/dev/null 2>&1 || rush_pause_record "$1" "$(printf '%s' "$pr_pick" | cut -f1)" "$pr_sha" "$pr_bat-batch" || true
    fi
    say "resume: #$1 is resumed while batch #$pr_bat is in its run, so its stopped checks start again when that has landed or been closed."
    return 0
  fi
  if gh_write api -X POST "repos/{owner}/{repo}/actions/runs/$(printf '%s' "$pr_pick" | cut -f1)/rerun-failed-jobs" >/dev/null 2>&1; then
    say "resume: #$1's checks, stopped while it was paused, are started again."
  fi
  return 0
}

# requests_drop_held LINES: before a rush is read, the Land now and Land next requests on a held or paused change
# are answered ("held", or "land-paused" for a pause) and dropped from LINES, so such a request never reaches the rush and stops
# nobody's checks (#3897). The requests that stay are written, one a line, to $flaky_dir/requests.kept; every other
# kind, a request already answered and a change that cannot be read stay as they are. One read of the change for
# each land request still open; a read that fails keeps the request, as "could not read" is never "held".
requests_drop_held() {
  rd_kept="$flaky_dir/requests.kept"; : > "$rd_kept" 2>/dev/null || true
  printf '%s\n' "$1" | while IFS= read -r rd_line; do
    [ -n "$rd_line" ] || continue
    rd_id=$(printf '%s' "$rd_line" | cut -f1); rd_kind=$(printf '%s' "$rd_line" | cut -f2); rd_pr=$(printf '%s' "$rd_line" | cut -f3); rd_by=$(printf '%s' "$rd_line" | cut -f4)
    case "$rd_kind" in
      land-next|land-now)
        if ! grep -qx "$rd_id" "$flaky_dir/requests.done" 2>/dev/null; then
          rd_raw=$(gh api "repos/{owner}/{repo}/pulls/$rd_pr" --jq 'select(.state == "open") | ([.labels[].name] | join("\n")) + "\u0001" + ((.body // "") | gsub("\r"; ""))' 2>/dev/null | tr -d '\r') || rd_raw=""
          if [ -n "$rd_raw" ]; then
            rd_why=$(held_reason "${rd_raw%%$(printf '\001')*}" "${rd_raw#*$(printf '\001')}") || rd_why=""
            if [ -n "$rd_why" ]; then
              say "request: not landing #$rd_pr, it is $(held_phrase "$rd_why"); ${rd_by:-someone}'s ${rd_kind#land-} request is answered \"$(held_answer_words "$rd_why")\" and takes no machine from anyone."
              requests_answer "$rd_id" "$rd_kind" "$rd_pr" "$(held_answer "$rd_why")"
              continue
            fi
          fi
        fi ;;
    esac
    printf '%s\n' "$rd_line" >> "$rd_kept" 2>/dev/null || true
  done
  return 0
}
