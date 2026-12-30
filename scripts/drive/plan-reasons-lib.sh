#!/bin/sh
# Why each ready issue stays out of this round (#3955, #6096): every hold the plan reads before it places
# the ready issues, in the order that decides which line wins. Moved out of plan.sh, which sources it.

# plan_ready_hold_reasons: reads facts, held_only, pull_links, drive_comments, pr_list, snapshot, us, asked
# and here; sets reasons (one "hold<TAB>NUMBER<TAB>TITLE<TAB>WHY" line each), sent_back and published_count.
plan_ready_hold_reasons() {
  # A ready issue that says it comes after another open one is held, naming what it waits on, read afresh each run.
  reasons=$(hold_reasons "$facts" "$held_only")
  # An open pull request that already closes a Ready issue means no agent is started on it again, held or batched (stale-lib.sh).
  sent_back=$(sent_back_issues "$facts" "$pull_links"); reasons=$(printf '%s\n%s\n' "$reasons" "$(carried_holds "$facts" "$pull_links" "$sent_back" "${pull_parts:-}")" | sed '/^$/d')
  # A started unit counts as running while its pull request is open, whatever State its issues show: none of its Ready issues is proposed for dispatch (one hold line each).
  reasons=$(printf '%s\n%s\n' "$reasons" "$(started_ready_holds "$drive_comments" "$(printf '%s\n' "$pr_list" | cut -d"$us" -f1)" "$facts" "$snapshot")" | sed '/^$/d')
  . "$here/paused-lib.sh"; reasons=$(printf '%s\n%s\n' "$(paused_ready_holds "$facts")" "$reasons" | awk -F'\t' 'NF == 0 { next } $1 == "hold" && seen[$2]++ { next } { print }')  # a paused issue is in no round, and says why (#3663, #3794)
  # An issue a plain "Taken by" note holds is in no round, and the hold says why (claim-lib.sh, #5202).
  . "$here/plan-holds-lib.sh"; PLAN_TAKEN_KEPT=.scratch/drive/taken-kept.tsv; PLAN_DATES_KEPT=.scratch/drive/not-before-kept.tsv  # a look short of time holds from what an earlier one read (#6189)
  # The taken notes are read by every look, short of time or not (#6803): a kept copy is missing on a fresh checkout and
  # old on a kept one.
  reasons=$(printf '%s\n%s\n' "$reasons" "$(taken_ready_holds "$facts")" | sed '/^$/d')
  # A Ready issue another starter holds a live claim on is left out alone, so the rest of its group still starts (claimed-lib.sh, #5522).
  reasons=$(printf '%s\n%s\n' "$reasons" "$(PLAN_CLAIMED_KEPT=.scratch/drive/claims-kept.tsv; plan_hold_read_or claimed_kept_holds claimed_ready_holds "$facts")" | awk -F'\t' 'NF == 0 { next } $1 == "hold" && seen[$2]++ { next } { print }')
  # An issue the release script filed is the script's to build: held, never dispatched to an agent (release-lib.sh, #5775).
  reasons=$(printf '%s\n%s\n' "$reasons" "$(release_issue_holds "$facts")" | awk -F'\t' 'NF == 0 { next } $1 == "hold" && seen[$2]++ { next } { print }')
  # An issue whose text says "Not before <date>" is held until that day on the owner's clock (plan-holds-lib.sh, #5310).
  reasons=$(printf '%s\n%s\n' "$reasons" "$(plan_hold_read_or not_before_kept_holds not_before_ready_holds "$facts")" | sed '/^$/d'); reasons=$(printf '%s\n%s\n' "$reasons" "$(plan_hold_read leftover_ready_holds "$facts")" | awk -F'\t' 'NF == 0 { next } $1 == "hold" && seen[$2]++ { next } { print }')  # a follow-up waits for the change it is left over from (#5865)
  # An issue built and only waiting to be seen live is held with that reason until a later line says it was seen or failed (plan-holds-lib.sh, #5323).
  PLAN_SIGHTING_CACHE=.scratch/drive/sighting-marks.tsv; PLAN_SIGHTING_BODY_KEPT=.scratch/drive/sighting-bodies-kept.tsv; reasons=$(printf '%s\n%s\n' "$reasons" "$(plan_hold_read_or sighting_kept_holds sighting_ready_holds "$facts")" | sed '/^$/d')
  # A dispatch the approval would drop as already done is held until its issue changes, so it takes no place in the round and holds nothing behind it (plan-holds-lib.sh, #5272).
  reasons=$(printf '%s\n%s\n' "$reasons" "$(done_ready_holds "$facts")" | awk -F'\t' 'NF == 0 { next } $1 == "hold" && seen[$2]++ { next } { print }')
  # Work that loosens what an unattended agent may do is never approved for one: it waits for a session the builder is in (plan-holds-lib.sh, #6887).
  reasons=$(printf '%s\n%s\n' "$reasons" "$(loosening_ready_holds "$facts")" | awk -F'\t' 'NF == 0 { next } $1 == "hold" && seen[$2]++ { next } { print }')
  # A Ready issue whose branch already exists with work and no open pull request is one the claim would refuse: held, never proposed (claim-lib.sh, #5181).
  branch_names=$(gitb for-each-ref --format='%(refname:short)' refs/heads refs/remotes/origin 2>/dev/null); reasons=$(printf '%s\n%s\n' "$reasons" "$(if [ "$(plan_is_late_by_soft)" = yes ]; then BRANCH_UNREAD_FILE=.scratch/drive/branch-unread.tsv BRANCH_HOLD_UNREAD=yes branch_ready_holds "$(branched_facts "$facts" "$branch_names")" "$branch_names"; else branch_ready_holds "$(branched_facts "$facts" "$branch_names")" "$branch_names"; fi)" | sed '/^$/d')
  # The holds the drive published in its last round, with their reasons still true, take no slot again (held-round-lib.sh): the slots go to the next ready unit.
  published=$(published_holds "$drive_comments" "$facts" "$(printf '%s\n' "$pr_list" | cut -d"$us" -f1)" "$(plan_running "$drive_comments" "$snapshot" "$pr_list" "$pull_links")" "$asked")
  published=$(printf '%s\n' "$published" | awk -F'\t' -v r="$reasons" 'BEGIN { n = split(r, a, "\n"); for (i = 1; i <= n; i++) { split(a[i], f, "\t"); if (f[1] == "hold") seen[f[2]] = 1 } } NF && !($2 in seen)')  # an issue a hold line already names is not held twice
  reasons=$(printf '%s\n%s\n' "$reasons" "$published" | sed '/^$/d')
  published_count=$(printf '%s\n' "$published" | sed '/^$/d' | cut -f2 | sort -u | wc -l | tr -d ' ')
}
