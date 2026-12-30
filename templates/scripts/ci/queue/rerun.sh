#!/bin/sh
# The drain's one retry of a red or cancelled pull request, with the reason
# it needs (scripts/ci/QUEUE.md, "A re-run needs a reason"). Sourced by
# scripts/ci/merge-queue.sh; functions only. The rules are red_rerun and
# rerun_choice; this reads the facts and acts on the answer.

# drain_rerun_one PR: re-run the failed jobs of PR's newest run on its head,
# or say why not. Reads $open, $round and $cancel_heads from the drain and
# records the head and text it looked at in a comment on the pull request
# (pr_rerun_note), so the next drain, which may start on a runner with nothing
# remembered, does not re-run the same failure on the same commit.
drain_rerun_one() {
  dr_pr=$1
  dr_rb=$(pr_field "$dr_pr" 1)
  dr_head=$(pr_field "$dr_pr" 2)
  dr_runs=$(gh api "repos/{owner}/{repo}/actions/workflows/${QUEUE_CI_WORKFLOW:-ci.yml}/runs?branch=$dr_rb&per_page=20" --jq '.workflow_runs[] | [.id, .head_sha, .status, (.conclusion // "")] | @tsv' 2>/dev/null)
  # Only the newest run on the current head, only when no run of the pull
  # request is queued or running, and a cancelled head once: re-running an
  # older run cancels the fresh one through CI's concurrency group.
  dr_choice=$(rerun_choice "$dr_runs" "$dr_head" "$cancel_heads")
  case "$dr_choice" in
    rerun\ *)
      dr_rid=${dr_choice#rerun }
      dr_why="a cancelled head, once"
      if [ "$(printf '%s\n' "$open" | awk -F'\t' -v n="$dr_pr" '$1 == n { print $4 }')" = red ]; then
        dr_text=$(gh api "repos/{owner}/{repo}/pulls/$dr_pr" --jq '.title + "\n" + (.body // "")' 2>/dev/null)
        dr_mark=$(body_mark "$dr_text")
        dr_edited=$(time_after "$(gh api "repos/{owner}/{repo}/pulls/$dr_pr" --jq '.updated_at' 2>/dev/null | tr -d '\r')" "$(gh api "repos/{owner}/{repo}/actions/runs/$dr_rid" --jq '.updated_at' 2>/dev/null | tr -d '\r')")
        dr_seen=$(rerun_marks "$(gh api "repos/{owner}/{repo}/issues/$dr_pr/comments?per_page=100" --jq '.[].body' 2>/dev/null)")
        dr_call=$(red_rerun "$(run_jobs_text "$dr_rid")" "$dr_seen" "$dr_head" "$dr_mark" "$dr_edited")
        if [ "$(rerun_seen "$dr_seen" "$dr_head" "$dr_mark")" != same ]; then
          queue_note_post "$dr_pr" "$(pr_rerun_note "$dr_call" "$dr_head" "$dr_mark")" >/dev/null 2>&1 || true
        fi
        dr_why=${dr_call#* }
        if [ "${dr_call%% *}" = skip ]; then
          say "round $round: #$dr_pr is red and not re-run: $dr_why; it is its agent's turn (push, or edit the pull request)."
          return 0
        fi
      fi
      # A refused ask never stops the pass: it is one plain line for this change and the round goes on (#5051).
      # A run already going again counts as retried, which the caller records either way.
      if dr_out=$(gh_write api -X POST "repos/{owner}/{repo}/actions/runs/$dr_rid/rerun-failed-jobs" 2>&1); then
        say "round $round: #$dr_pr re-running the failed jobs of its newest run ($dr_why)."
      elif printf '%s' "$dr_out" | grep -qi 'already running\|in progress'; then
        say "round $round: #$dr_pr already has its failed jobs running again; counted as retried."
      else
        say "round $round: #$dr_pr could not have its failed jobs re-run; GitHub said: $(printf '%s' "$dr_out" | tr '\r\n' '  ' | cut -c1-200)"
      fi
      cancel_heads="$cancel_heads $dr_head" ;;
    twice) attention=$(printf '%s\n%s\tcancelled twice; look at it\n' "$attention" "$dr_pr" | sed '/^$/d' | sort -u -n) ;;
    wait) say "round $round: #$dr_pr has a CI run queued or running; not re-running an older one." ;;
  esac
}

# drain_red_behind: a red change whose branch is behind main by a landing newer than its red run is brought up to
# main (GitHub's update-branch, a merge, never a rebase) so it runs again, once per landing, one change at a time,
# never a held or paused one (#5052), and never one whose red is its own (red_own, #6867). Reads $open from the drain
# and $base. QUEUE_RED_BEHIND=off turns it off.
drain_red_behind() {
  [ "${QUEUE_RED_BEHIND:-on}" != off ] || return 0
  [ -z "${QUEUE_HALVING:-}" ] || return 0
  rb_reds=$(printf '%s\n' "$(rush_unpaused "$open")" | tr -d '\r' | awk -F'\t' -v base="$base" 'NF >= 5 && $2 == "false" && $5 == base && $4 == "red" { print $1 }' | sort -n)
  [ -n "$rb_reds" ] || return 0
  # Another change's update is still running: this one waits for the next round.
  [ -z "$(update_inflight_block 0 || true)" ] || return 0
  rb_tab=$(printf '\t')
  rb_main=$(gh api "repos/{owner}/{repo}/commits/$base" --jq '.sha + "\t" + .commit.committer.date' 2>/dev/null | tr -d '\r')
  rb_sha=${rb_main%%"$rb_tab"*}; rb_mepoch=$(iso_epoch "${rb_main#*"$rb_tab"}")
  [ -n "$rb_sha" ] && [ "$rb_mepoch" -gt 0 ] || return 0
  rb_rows=""; rb_facts=""
  for rb_pr in $rb_reds; do
    rb_head=$(pr_field "$rb_pr" 2); rb_rb=$(pr_field "$rb_pr" 1)
    rb_cmp=$(gh api "repos/{owner}/{repo}/compare/$base...$rb_head" --jq '.behind_by' 2>/dev/null | tr -d '\r')
    [ "${rb_cmp:-0}" -gt 0 ] 2>/dev/null || continue
    rb_ran=$(gh api "repos/{owner}/{repo}/actions/workflows/${QUEUE_CI_WORKFLOW:-ci.yml}/runs?branch=$rb_rb&per_page=20" --jq '[.workflow_runs[] | select(.head_sha == "'"$rb_head"'" and .status == "completed")][0].updated_at // ""' 2>/dev/null | tr -d '\r')
    rb_said=$(gh api "repos/{owner}/{repo}/issues/$rb_pr/comments?per_page=100" --jq '.[].body' 2>/dev/null)
    # What failed now, against what had failed when it was brought up with these same commits of its own (#6867).
    rb_own=$(gh api "repos/{owner}/{repo}/pulls/$rb_pr/commits?per_page=100" --jq '.[] | select((.parents | length) < 2) | .sha' 2>/dev/null | tr -d '\r' | tail -n 1)
    rb_parts=$(red_parts_of "$(gh api "repos/{owner}/{repo}/commits/$rb_head/statuses?per_page=100" --jq '.[] | [.context, .state] | @tsv' 2>/dev/null)" "$(check_lines "$rb_head" 2>/dev/null)" "${QUEUE_SUMMARY_CHECK:-CI passed}")
    if [ "$(red_own "$(red_part_marks "$rb_said")" "$rb_head" "$rb_own" "$rb_parts")" = yes ]; then
      if ! printf '%s\n' "$rb_said" | grep -qF "merge-queue:own-red $rb_own "; then
        queue_note_post "$rb_pr" "$(red_own_note "$rb_own" "$rb_parts")" >/dev/null 2>&1 || true
        say "round $round: #$rb_pr failed the same checks again after main was brought in; its red is its own, so it is not brought up again."
      fi
      continue
    fi
    rb_facts=$(printf '%s\n%s\t%s\t%s' "$rb_facts" "$rb_pr" "$rb_own" "$rb_parts")
    rb_marks=$(red_behind_marks "$rb_said")
    rb_marked=-; if printf '%s\n' "$rb_marks" | grep -qxF "$rb_sha"; then rb_marked=$rb_sha; fi
    rb_held=no; [ -z "$(pr_held "$rb_pr")" ] || rb_held=yes
    rb_rows=$(printf '%s\n%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$rb_rows" "$rb_pr" yes "$rb_mepoch" "$(iso_epoch "$rb_ran")" "$rb_marked" "$rb_sha" "$rb_held")
  done
  rb_pick=$(red_behind_pick "$rb_rows")
  [ -n "$rb_pick" ] || return 0
  rb_old=$(pr_field "$rb_pick" 2)
  if gh_write api -X PUT "repos/{owner}/{repo}/pulls/$rb_pick/update-branch" >/dev/null 2>&1; then
    update_inflight_record "$rb_pick" "$rb_old"
    rb_fact=$(printf '%s\n' "$rb_facts" | awk -F'\t' -v n="$rb_pick" '$1 == n { print; exit }')
    queue_note_post "$rb_pick" "$(red_behind_note "$rb_sha" "$(printf '%s' "$rb_fact" | cut -f2)" "$rb_old" "$(printf '%s' "$rb_fact" | cut -f3)")" >/dev/null 2>&1 || true
    say "round $round: #$rb_pick was red before main's newest landing; brought up to main and running again."
  fi
}
