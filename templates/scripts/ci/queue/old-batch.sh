#!/bin/sh
# Settling an older open batch pull request, shared by the drain's own
# settling of a batch left open by an earlier run (merge-queue.sh) and by
# queue/batch.sh's closing of what would otherwise be "superseded" (#3576):
# one whose required check has already passed is landed, never closed, so
# a finished green run is never thrown away; a merge GitHub refuses says
# its own reason (left in $gh_err) rather than being swallowed as if the
# batch were still running. Sourced by merge-queue.sh; functions only.

# close_pr NUMBER REASON: an earlier batch pull request still open is superseded by this one; close it with a
# comment rather than leave it next to the new one. Its run goes with it, in the same step: a closed batch's run
# used to be left going, and two of three kept machines tested for a batch fourteen minutes after it was closed
# (#3659).
close_pr() {
  cp_ref=$(gh api "repos/{owner}/{repo}/pulls/$1" --jq .head.ref 2>/dev/null | tr -d '\r')
  queue_note_post "$1" "$2" >/dev/null 2>&1 || true
  if gh_write api -X PATCH "repos/{owner}/{repo}/pulls/$1" -f state=closed >/dev/null 2>&1; then
    echo "closed batch PR #$1: $2"
    [ -z "$cp_ref" ] || cancel_branch_runs "$cp_ref" "its pull request #$1 was closed"
    ! command -v turn_closed >/dev/null 2>&1 || turn_closed "$1" "$2" # its waiting changes start again, or wait for the batch superseding it (queue/turn.sh)
  fi
}

# cancel_branch_runs BRANCH [WHY]: cancel every run of BRANCH that is not finished, queued or running; a run that
# ignores the cancel (jobs already picked up) is force-cancelled. Says so for each when WHY is given.
cancel_branch_runs() {
  gh run list --branch "$1" --json databaseId,status -q '.[] | select(.status != "completed") | .databaseId' 2>/dev/null \
    | while read -r id; do
      [ -n "$id" ] || continue
      gh_write run cancel "$id" >/dev/null 2>&1 || true
      sleep 5
      [ "$(gh api "repos/{owner}/{repo}/actions/runs/$id" --jq .status 2>/dev/null)" = completed ] || gh_write api -X POST "repos/{owner}/{repo}/actions/runs/$id/force-cancel" >/dev/null 2>&1 || true
      [ -z "${2:-}" ] || echo "cancelled run $id on $1: $2"
    done
}

# closed_batch_runs PR: stop the run of a batch pull request the queue just closed, in the same step (#3659). A
# branch that cannot be read cancels nothing: a listing with no branch name would name every run.
closed_batch_runs() {
  cb_ref=$(gh api "repos/{owner}/{repo}/pulls/$1" --jq .head.ref 2>/dev/null | tr -d '\r') || cb_ref=""
  [ -z "$cb_ref" ] || cancel_branch_runs "$cb_ref" "its pull request #$1 was closed"
}

# old_batch_members BP: the member pull requests an open batch pull
# request names, read from its own body (batch_members, rules-serial.sh).
old_batch_members() {
  batch_members "$(gh api "repos/{owner}/{repo}/pulls/$1" --jq '.body // ""' 2>/dev/null)"
}

# batch_member_note BP SHA: the note each member of batch BP gets once it merged as SHA. Under "!prove-once" (#3863) it
# says the batch's run proved the change; without it, the words are as they were, since a change then often ran its
# own tests too, and a batch on an ordinary branch had no full run at all. Never fails.
batch_member_note() {
  if [ "$(prove_once_on "${rules:-}")" = yes ]; then bmn_lead="Proven in batch #$1, whose one full run tested this change; merged into $base (commit $2)"; else bmn_lead="Merged into $base in batch #$1 (commit $2)"; fi
  printf '%s, with its history kept. GitHub may show this pull request as closed rather than merged; its changes are on %s.\n' "$bmn_lead" "$base"
}

# landed_members BP SHA MEMBERS: stop each member's runs and say on it where it went, three at a time (#6119: one after
# another took minutes; all at once is what GitHub's limit on creating content is for). A refused note is tried again, in turn.
landed_members() {
  lm_on=""; lm_no=""; lm_k=0
  for lm_m in $3; do
    { ! command -v stop_landed_runs >/dev/null 2>&1 || stop_landed_runs "$lm_m" || true # no machine goes on for a landed change (#5215)
      queue_note_post "$lm_m" "$(batch_member_note "$1" "$2")" >/dev/null 2>&1; } & lm_on="$lm_on $!:$lm_m"; lm_k=$((lm_k + 1))
    [ $((lm_k % 3)) -ne 0 ] || landed_wait
  done; landed_wait
  for lm_m in $lm_no; do queue_note_post "$lm_m" "$(batch_member_note "$1" "$2")" >/dev/null 2>&1 || echo "The note saying #$lm_m landed in batch #$1 was refused twice; it landed all the same, without the note."; done
}
landed_wait() { for lm_p in $lm_on; do wait "${lm_p%:*}" || lm_no="$lm_no ${lm_p#*:}"; done; lm_on=""; }

# old_batch_land BP BM: merge BP (its members BM, space separated) and start CI on $base unless the merge left main exactly the code BP's own full run
# passed (batch_proves, as batch.sh's own landing; #3891); note and tidy each member's worktree. Prints only the merge commit's sha on standard output
# (its callers capture it; what it says goes to standard error) and returns 0 on success; prints nothing and returns 1 on a refused merge, whose first
# line old_batch_refused then reads back from $gh_err.
old_batch_land() {
  # Proven once (#3863): only a batch branch's head is landed, the head whose required check its caller read (READ_SHA,
  # third), read with main's own rules first (batch_proof_ok) and merged at that very head. One its proof finds
  # wanting is closed, so its changes go to a new batch where the one at fault is found; one that cannot be read
  # waits. The reason is said back through old_batch_refused. Called in $(...) only.
  # First what every landing asks (#3997): each member still open and free to land; one closed, paused or held since
  # the batch was cut closes it (batch_members_open, queue/lock.sh), and its changes are put together again.
  if command -v batch_members_open >/dev/null 2>&1 && ! batch_members_open "$1" "$2" >/dev/null 2>&1; then echo "the queue closed it: ${bmo_why:-a change in it is no longer free to land}" > "$gh_err"; return 1; fi
  ob_pin=""
  if [ "$(prove_once_on "$rules")" = yes ]; then
    ob_head=$(gh api "repos/{owner}/{repo}/pulls/$1" --jq "$QUEUE_BATCH_JQ"'"\(.head.ref)\t\(.head.sha)\t\(if is_queue_pr then "marked" else "plain" end)"' 2>/dev/null | tr -d '\r') || ob_head=""
    case "${ob_head##*	}" in marked) ;; *) echo "the queue held it: an open batch lands only when the queue marked it as a batch, and it is not marked or could not be read" > "$gh_err"; return 1 ;; esac
    ob_pin=${ob_head#*	}; ob_pin=${ob_pin%%	*}
    if [ -n "${3:-}" ] && [ "$3" != "$ob_pin" ]; then echo "the queue held it: its branch moved after its check was read" > "$gh_err"; return 1; fi
    batch_sha=$ob_pin; fetch_base "pull/$1/head" >/dev/null 2>&1 || true
    ob_rc=0; batch_proof_ok >/dev/null 2>&1 || ob_rc=$?
    case $ob_rc in
      0) ;;
      2) if [ "$(batch_unread_end "$1")" = yes ]; then
           close_pr "$1" "Its tests could not be read to prove it for more than ${QUEUE_UNREAD_MINUTES:-180} minutes, so it is closed rather than held for ever, and its changes go into a new batch." >/dev/null 2>&1 || true
           echo "the queue closed it: its checks could not be read for more than ${QUEUE_UNREAD_MINUTES:-180} minutes" > "$gh_err"; return 1
         fi
         echo "the queue held it: its checks could not be read to prove it" > "$gh_err"; return 1 ;;
      *) close_pr "$1" "${bpo_said:-Its tests did not all pass.} Closed, so its changes go into a new batch." >/dev/null 2>&1 || true
         echo "the queue closed it: ${bpo_said:-its tests did not all pass}" > "$gh_err"; return 1 ;;
    esac
  fi
  ob_sha=$(gh_write api -X PUT "repos/{owner}/{repo}/pulls/$1/merge" -f merge_method=merge ${ob_pin:+-f "sha=$ob_pin"} --jq .sha 2>"$gh_err") || return 1
  { ! command -v gather_lap_reset >/dev/null 2>&1 || gather_lap_reset; ! command -v signoff_stretch_say >/dev/null 2>&1 || signoff_stretch_say "${3:-$ob_pin}" "$1"; fetch_base >/dev/null 2>&1 || true; if batch_proves "$ob_sha"; then say "Main is now exactly the code this batch's full run passed; its check is not run a second time."; else ci_dispatch "$base"; fi; ! command -v gather_lap >/dev/null 2>&1 || gather_lap "after a landing: proving main"; } >&2
  ob_t=$(date +%s); landed_members "$1" "$ob_sha" "$2" >&2; echo "  timing: seeing to the members of batch #$1 took $(( $(date +%s) - ob_t ))s" >&2
  for ob_m in $2; do ob_ref=$(cut -f1 "$flaky_dir/pr-$ob_m.tsv" 2>/dev/null | tr -d '\r') || ob_ref=""; tidy_worktree "${ob_ref:-$(pr_field "$ob_m" 1)}" >&2; done # a branch keeps its name, so a record read earlier serves at any age (#6229)
  ! command -v turn_release_for >/dev/null 2>&1 || turn_release_for "$1" >&2; ! command -v gather_lap >/dev/null 2>&1 || gather_lap "after a landing: the members, their folders and the waiting changes" >&2 # landed: the changes kept waiting for it start again (queue/turn.sh)
  printf '%s\n' "$ob_sha"
}

# batch_unread_over CREATED NOW MINUTES: "yes" when a batch pull request made at CREATED (epoch seconds) is older than
# MINUTES at NOW and so can no longer be held for a read that does not come (#4317). "no" for anything unreadable. Pure.
batch_unread_over() {
  for buo_n in "${1:-}" "${2:-}" "${3:-}"; do case "$buo_n" in "" |*[!0-9]*) echo no; return ;; esac; done
  if [ $(( $2 - $1 )) -gt $(( $3 * 60 )) ]; then echo yes; else echo no; fi
}

# batch_unread_end BP: batch_unread_over for open batch BP, its age read from GitHub; "no" when that cannot be read.
batch_unread_end() {
  bue_made=$(gh api "repos/{owner}/{repo}/pulls/$1" --jq .created_at 2>/dev/null | tr -d '\r') || bue_made=""
  batch_unread_made "$bue_made" "$(date -u +%s)" "${QUEUE_UNREAD_MINUTES:-180}"
}

# batch_unread_made MADE NOW MINUTES: batch_unread_over for a batch made at MADE (GitHub's date) at NOW (epoch). An empty
# MADE is never old: "date -d" reads "" as midnight today, which once closed a batch of unreadable age (#4346). Pure.
batch_unread_made() {
  [ -n "${1:-}" ] || { echo no; return 0; }
  bum_epoch=$(date -u -d "$1" +%s 2>/dev/null) || bum_epoch=""
  batch_unread_over "$bum_epoch" "${2:-}" "${3:-}"
}

# batch_close_superseded BP: a new batch is opening and BP, an open batch, was not landed. When old_batch_land already
# closed it, with its own note (a failed proof), it is not closed again with a second, different one; when it only held it
# (its tests could not be read), it stays: its green run still stands and its changes are kept out of the new batch, so
# closing it as replaced would throw the run away and say something untrue (#4318). Any other is closed as superseded.
batch_close_superseded() {
  case "$(old_batch_refused)" in
    "the queue closed it:"*) ;;
    "the queue held it: its checks could not be read"*) say "Batch #$1 is held, not replaced: its checks passed, and it lands once its tests can be read." ;;
    *) superseded_record "$1"; close_pr "$1" "Superseded by a new batch from the queue; its members are carried there if still green." ;;
  esac
}

# superseded_record BP: before batch BP is closed as replaced, what it carried is written into its own body: each change and the commit of it the
# batch took in. A run stopped between the close and the next batch's opening leaves this for the next run to read (#4970). Never fails.
superseded_record() {
  sup_pairs=$(gh api "repos/{owner}/{repo}/pulls/$1/commits?per_page=100" --jq '.[] | select(.commit.message | startswith("Merge PR #")) | "\(.commit.message | split("\n")[0] | ltrimstr("Merge PR #") | split(" ")[0]):\(.parents[1].sha)"' 2>/dev/null | tr -d '\r' | grep -E '^[0-9]+:[0-9a-f]+$' | tr '\n' ' ') || sup_pairs=""
  [ -n "$sup_pairs" ] || return 0
  sup_body=$(gh api "repos/{owner}/{repo}/pulls/$1" --jq '.body // ""' 2>/dev/null | tr -d '\r') || return 0
  [ -n "$sup_body" ] || return 0
  gh_write api -X PATCH "repos/{owner}/{repo}/pulls/$1" -f body="$sup_body
<!-- merge-queue:superseded ${sup_pairs% } -->" >/dev/null 2>&1 || true
}

# carried_rows BATCHES NOW MINUTES: BATCHES is one batch pull request a line, "number<TAB>state<TAB>closed<TAB>body"
# (state open, closed or merged; closed in epoch seconds; the body on one line). Prints "change commit" for each change
# of a batch closed as replaced within MINUTES that no later batch has taken. Pure.
carried_rows() {
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v now="$2" -v max="$3" '
    BEGIN { lead = "<!-- merge-queue:superseded " }
    $1 ~ /^[0-9]+$/ { n++; num[n] = $1 + 0; st[n] = $2; at[n] = $3 + 0; body[n] = $4 }
    END {
      for (i = 1; i <= n; i++) {
        if (st[i] != "closed" || now - at[i] > max * 60) continue
        from = index(body[i], lead)
        if (!from) continue
        rec = substr(body[i], from + length(lead))
        if (!(to = index(rec, "-->"))) continue
        k = split(substr(rec, 1, to - 1), pair, " ")
        for (p = 1; p <= k; p++) {
          if (split(pair[p], f, ":") != 2) continue
          later = 0
          for (j = 1; j <= n; j++) if (num[j] > num[i] && index(body[j], "- #" f[1] " ")) later = 1
          if (!later) print f[1] " " f[2]
        }
      }
    }'
}

# carried_read: sets carried_list, this round's changes left behind by a replaced batch, from one look at the newest
# pull requests. Nothing when it cannot be read.
carried_read() {
  carried_list=""
  ca_batches=$(gh api "repos/{owner}/{repo}/pulls?state=all&sort=created&direction=desc&per_page=50" --jq "$QUEUE_BATCH_JQ"'.[] | select(is_batch) | [.number, (if .merged_at then "merged" else .state end), (if .closed_at then (.closed_at | fromdate) else 0 end), ((.body // "") | gsub("[\r\n\t]+"; " "))] | map(tostring) | join("\t")' 2>/dev/null | tr -d '\r') || return 0
  carried_list=$(carried_rows "$ca_batches" "$(date -u +%s)" "${QUEUE_CARRY_MINUTES:-180}")
}

# carried_rollup PR SHA ROLLUP: ROLLUP (pr_rollup_kept), but a change a replaced batch was carrying counts as green while its head is
# still the commit that batch took in: its own checks were stopped for the batch, not found wanting. A red one stays red.
carried_rollup() {
  ca_r=$3
  case "$ca_r" in
    cancelled|pending|none) ! printf '%s\n' "${carried_list:-}" | grep -qxF "$1 $2" || ca_r=green ;;
  esac
  printf '%s\n' "$ca_r"
}

# old_batch_refused: GitHub's own reason for the last old_batch_land call that returned 1, trimmed to its first line (never swallowed, #3576).
old_batch_refused() {
  head -n 1 "$gh_err" 2>/dev/null | tr -d '\r'
}

# old_batch_settle BP: the drain's settling of batch BP, left open by an earlier run (merge-queue.sh): only one queue runs and a batch finishes within
# its round, so an open batch here was left by one. Sets the drain's members, settled and in_run. A batch one of whose members landed on its own no
# longer matches main and is closed; one whose required check passed is landed (old_batch_land, which first asks that its members are still free to
# land); one GitHub could not merge for a clash, or whose run ended some minutes ago with no sign-off ever reported, is closed with the reason and its
# changes go free, never left to end every drain (#3997); any other refusal is tried again next round (old_batch_refused_step); one whose check failed
# is closed; one past its time is settled out of the round; else it is in its run and its members wait. A read that fails closes nothing.
old_batch_settle() {
  { [ "${bch_of:-}" = "$1" ] && bs_pr=$bch_pr; } || bs_pr=$(gh api "repos/{owner}/{repo}/pulls/$1" --jq '"\(.head.sha)\n\(.body // "")"' 2>/dev/null | tr -d '\r') || bs_pr=""
  bm=$(batch_members "$(printf '%s\n' "$bs_pr" | sed 1d)"); landed=""; bch_of="" # one read gives head and body, batch_close_held's when it just made it (#6229)
  for m in $bm; do [ "$(pr_field "$m" 7)" = open ] || [ "$(gh api "repos/{owner}/{repo}/pulls/$m" --jq '.merged' 2>/dev/null)" != true ] || landed="$landed #$m"; done # open a minute ago is not landed; the last look before a merge reads afresh (#6229)
  bp_sha=$(printf '%s\n' "$bs_pr" | sed -n 1p); bstate=$(required_on "$bp_sha")
  if command -v batch_left_reopened >/dev/null 2>&1 && batch_left_reopened "$1" "$bp_sha"; then
    members="$members $bm $1"; in_run="$in_run $1"; say "round $round: batch #$1 was opened again and its check is still going, so it is left alone until that ends."
  elif [ -n "$landed" ]; then
    queue_note_post "$1" "Closed by the queue: member(s)$landed landed on their own, so this batch no longer matches main. The rest are queued again on their own." >/dev/null 2>&1 || true
    gh_write api -X PATCH "repos/{owner}/{repo}/pulls/$1" -f state=closed >/dev/null 2>&1 && { say "round $round: closed batch #$1, since$landed landed on their own."; closed_batch_runs "$1"; }
    settled="$settled $1 $(printf '%s' "$landed" | tr -d '#')"
  elif [ "$bstate" = passed ] && bsha=$(old_batch_land_for "$1" "$bm" "$bp_sha"); then
    say "round $round: merged batch #$1, left green by an earlier run (members:$(printf ' #%s' $bm))."; settled="$settled $1 $bm"
    ! command -v halving_after_landing >/dev/null 2>&1 || halving_after_landing "$1" || true # a half of a red batch: on to the halves still to run (queue/wake-batch.sh, #4413)
  elif [ "$bstate" = passed ]; then
    old_batch_refused_step "$1" "$(old_batch_refused)"
  elif [ "$bstate" = failed ] && command -v old_batch_woken >/dev/null 2>&1 && old_batch_woken "$1"; then
    old_batch_red "$1" "$bm" "$bp_sha" # left for the finish of its run: halved when red, never only closed (queue/wake-batch.sh)
  elif [ "$bstate" = failed ]; then
    queue_note_post "$1" "Closed by the queue: left open by an earlier run with its required check failed.$(! command -v batch_red_named >/dev/null 2>&1 || batch_red_named "$1" "$bm" "$bp_sha") Its members are queued again on their own." >/dev/null 2>&1 || true
    gh_write api -X PATCH "repos/{owner}/{repo}/pulls/$1" -f state=closed >/dev/null 2>&1 && { say "round $round: closed batch #$1, whose required check failed; its members are queued again."; closed_batch_runs "$1"; }; settled="$settled $1"
  else
    case "$(turn_batch_live "$1")" in
      over) turn_over_say "$1" over; settled="$settled $1" ;; # never an ordinary change of the round (#3997); one time limit for an open batch everywhere (#3952)
      ended) old_batch_ended "$1" ;;
      *) ! command -v batch_ring_unstarted >/dev/null 2>&1 || batch_ring_unstarted "$1" || true; members="$members $bm $1"; in_run="$in_run $1"; ! command -v turn_busy_say >/dev/null 2>&1 || turn_busy_say "$1"; say "round $round: batch #$1 is still running CI; its members$(printf ' #%s' $bm) wait for it." ;;
    esac
  fi
}

# old_batch_refused_step BP ERR: green batch BP's landing was refused, for the reason ERR (old_batch_refused). It is closed only when the queue closed
# it itself or GitHub's words say it clashes with main or cannot be merged, and its changes are put together again. Any other refusal (an error of
# GitHub's own, a dropped connection, "base branch was modified", a sign-in that lacks a right) may pass, so a green batch and its whole run are never
# thrown away for one: it stays open, its members wait, and it is tried again next round. Those tries are counted (batch.refused-BP) and, from the
# third, said in plain words, on the batch once. The hour's limit and the queue's own hold count no try.
old_batch_refused_step() {
  obr_n=""
  case "$2" in
    "the queue closed it"*) say "round $round: closed batch #$1, left green by an earlier run: ${2#the queue closed it: }; its members are put together again."; settled="$settled $1"; return 0 ;;
    *[Nn]"ot mergeable"*|*[Cc]"onflict"*)
      close_pr "$1" "Left open by an earlier run with its checks passed, but GitHub could not merge it: ${2:-no reason given}. Closed, so its changes are put together again in a new batch." >/dev/null 2>&1 || true
      say "round $round: closed batch #$1, which GitHub could not merge (${2:-no reason given}); its members are put together again."; settled="$settled $1"; return 0 ;;
    *[Rr]"equired status check"*) # errored after the run passed: waiting does not change it, so the second refusal sets the batch aside (#5948)
      obr_n=$(batch_refusal_count "$1")
      if [ "$obr_n" -ge 2 ]; then
        close_pr "$1" "Its full run passed, but GitHub refused to merge it twice because a required status stands errored (${2:-no reason given}), and waiting does not change that. Set aside, so its changes are put together again in a new batch." >/dev/null 2>&1 || true
        for obr_m in $bm; do queue_note_post "$obr_m" "The batch carrying this change (#$1) passed its run but could not merge twice: ${2:-no reason given}. It is set aside and this change goes into a new batch." >/dev/null 2>&1 || true; done
        say "round $round: set aside batch #$1, whose run passed but which GitHub refused to merge twice (${2:-no reason given}); its members$(printf ' #%s' $bm) are put together again."; settled="$settled $1"; return 0
      fi ;;
    "the queue held it"*|*[Rr]"ate limit"*) queue_note_post "$1" "Left open by an earlier run with its required check passed, but the queue's merge was refused: ${2:-no detail given}. Trying again next round." >/dev/null 2>&1 || true ;;
    *) obr_n=$(( $(cat "$flaky_dir/batch.refused-$1" 2>/dev/null | tr -cd '0-9' | sed 's/^$/0/') + 1 )); echo "$obr_n" > "$flaky_dir/batch.refused-$1" 2>/dev/null || true ;;
  esac
  members="$members $bm $1"
  if [ "${obr_n:-0}" -ge 3 ]; then
    [ "$obr_n" != 3 ] || queue_note_post "$1" "GitHub has refused to merge this batch three times, though its checks passed: ${2:-no reason given}. It stays open and is tried again each round; nothing in it is lost, and the changes in it wait for it." >/dev/null 2>&1 || true
    say "round $round: GitHub has refused to merge batch #$1 $obr_n times, though its checks passed (${2:-no reason given}); it stays open, its members$(printf ' #%s' $bm) wait for it, and it is tried again next round."
  else
    say "round $round: batch #$1's checks passed, but it did not merge just now: ${2:-no detail given}; it stays open, its members$(printf ' #%s' $bm) wait for it, and it is tried again next round."
  fi
}

# old_batch_ended BP: batch BP's runs have all ended and its required check is neither passed nor failed. Read once
# more: when the sign-off check was never reported, it never will be, so the batch is closed with a note and its
# changes go free; a read that fails, or a check that has just been reported, waits for the next round. The line's word
# past the limit closes it only when the line has no part of it queued or running (turn_line_busy, #5591), never on the clock.
old_batch_ended() {
  obe=unread; [ -z "$bp_sha" ] || obe=$(gh api "repos/{owner}/{repo}/commits/$bp_sha/check-runs?per_page=100" --jq '.check_runs[] | "\(.name)\t\(.status)\t\(.conclusion // "")"' 2>/dev/null) || obe=unread
  if [ "$obe" != unread ] && [ "$(required_check "$obe" "${QUEUE_SUMMARY_CHECK:-CI passed}")" = missing ]; then
    close_pr "$1" "Closed by the queue: its checks ended without the sign-off check ever reporting, so it could never land. Its changes are put together again in a new batch." >/dev/null 2>&1 || true
    say "round $round: closed batch #$1, whose checks ended with no sign-off reported; its members are put together again."; settled="$settled $1"; return 0
  fi
  # Its own run ended and its checks stand with the line, which has said nothing past the batch limit: closed with its changes freed, never held for ever (#4962).
  if [ "$(turn_line_waits "$1")" = yes ] && [ "$(command -v turn_line_busy >/dev/null 2>&1 && turn_line_busy "$1" || echo "0 0")" = "0 0" ] && [ "$(batch_unread_made "$(gh api "repos/{owner}/{repo}/pulls/$1" --jq .created_at 2>/dev/null | tr -d '\r')" "$(date -u +%s)" "${QUEUE_TURN_BATCH_MINUTES:-30}")" = yes ] && [ "$(command -v turn_line_signoff >/dev/null 2>&1 && turn_line_signoff "$1" "${bp_sha:-}" || echo left)" = left ]; then
    close_pr "$1" "Closed by the queue: SipNShip's line had not finished checking it within ${QUEUE_TURN_BATCH_MINUTES:-30} minutes. Its changes are put together again in a new batch." >/dev/null 2>&1 || true
    say "round $round: closed batch #$1, whose checks the line did not finish within ${QUEUE_TURN_BATCH_MINUTES:-30} minutes; its members are put together again."; settled="$settled $1"; return 0
  fi
  ! command -v batch_ring_unstarted >/dev/null 2>&1 || batch_ring_unstarted "$1" || true; members="$members $bm $1"; in_run="$in_run $1"; ! command -v turn_busy_say >/dev/null 2>&1 || turn_busy_say "$1"; say "round $round: batch #$1 is still running CI; its members$(printf ' #%s' $bm) wait for it."
}

# batch_proves SHA: true when SHA is a merge commit whose second parent (a batch's head) has the very same tree and
# passed its checks. The batch's one full run tested exactly this code, so main's own check is not run again on it:
# every landing used to be checked twice, about twenty minutes each, with nothing allowed to land during the second
# (#3695). Anything else (a serial landing, a merge onto a main that had moved) is not proven and is checked as before.
batch_proves() {
  bp_two=$(gitb rev-parse -q --verify "$1^2" 2>/dev/null) || return 1
  [ -n "$bp_two" ] || return 1
  bp_a=$(gitb rev-parse -q --verify "$1^{tree}" 2>/dev/null) || return 1
  [ -n "$bp_a" ] && [ "$bp_a" = "$(gitb rev-parse -q --verify "$bp_two^{tree}" 2>/dev/null)" ] || return 1
  [ "$(pr_rollup "$bp_two")" = green ]
}

# Without queue/wake-batch.sh a batch is landed as old_batch_land does it; with it, one left for a wake also gets what the waiting run did after a green batch (#4379).
command -v old_batch_land_for >/dev/null 2>&1 || old_batch_land_for() { old_batch_land "$@"; }
