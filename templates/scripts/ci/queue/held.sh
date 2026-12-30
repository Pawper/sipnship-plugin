#!/bin/sh
# Held steps, at a drain's end.
# Sourced by scripts/ci/merge-queue.sh; functions only.

# held_steps: at a drain's end, before unsticking, read the waits agents
# recorded on their pull requests (scripts/ci/wait-for.sh: the queue:after
# label and a hidden merge-queue:after mark in a comment). For each wait
# whose pull request has landed: merge main in when that was the step (one
# a drain's end, and never while another pull request's CI runs), or name
# the waiting session in the report ("Wake: ..."), and mark the wait done.
# Writes the waits still open to $flaky_dir/after.tsv, which the published
# state carries. Sets held_merged=yes when it merged main into one, so the
# drain's end starts no second re-merge. QUEUE_HELD_STEPS=off turns it off.
held_steps() {
  held_merged=no
  [ "${QUEUE_HELD_STEPS:-on}" != off ] || return 0
  hs_out="$flaky_dir/after.tsv.new"; : > "$hs_out"
  # One listing of the labelled pull requests. A held change uses no runners until the builder lets it land, so main is never merged into it: its wait stays recorded.
  hs_list=$(gh api "repos/{owner}/{repo}/pulls?state=open&per_page=100" --jq '.[] | select([.labels[].name] | index("queue:after")) | "\(.number)\u001f\([.labels[].name] | join(","))\u001f\((.body // "") | gsub("[\r\n]+"; " | "))"' 2>/dev/null | tr -d '\r')
  hs_prs=""; hs_held=""
  while IFS="$(printf '\037')" read -r hh_num hh_labels hh_body; do
    [ -n "$hh_num" ] || continue
    hs_prs="$hs_prs $hh_num"
    hh_why=$(held_reason "$(printf '%s' "$hh_labels" | tr ',' '\n')" "$(printf '%s' "$hh_body" | sed 's/ | /\
/g')")
    [ -z "$hh_why" ] || hs_held="$hs_held $hh_num"
  done <<EOF
$hs_list
EOF
  hs_busy=""
  for hs_pr in $hs_prs; do
    hs_marks=$(after_marks "$(gh api "repos/{owner}/{repo}/issues/$hs_pr/comments?per_page=100" --jq '.[].body' 2>/dev/null)")
    hs_left=0
    while IFS="$tab" read -r hs_after hs_step hs_ses hs_words; do
      [ -n "$hs_after" ] || continue
      hs_landed=no
      [ -n "$(gh api "repos/{owner}/{repo}/pulls/$hs_after" --jq '.merged_at // ""' 2>/dev/null | tr -d '\r')" ] && hs_landed=yes
      if [ "$hs_landed" = yes ] && [ "$hs_step" = merge-main ] && [ -z "$hs_busy" ]; then
        # One CI run at a time: busy when another open pull request is still checking, or this drain's end merged one already.
        if [ "$held_merged" = yes ]; then hs_busy=yes
        else
          hs_busy=no
          for hs_o in $(gh api "repos/{owner}/{repo}/pulls?state=open&per_page=100" --jq "$QUEUE_BATCH_JQ"'.[] | select(.draft == false) | .head.sha' 2>/dev/null | tr -d '\r'); do
            if [ "$(pr_rollup "$hs_o")" = pending ]; then hs_busy=yes; break; fi
          done
        fi
      fi
      [ "$held_merged" = yes ] && hs_busy=yes
      hs_act=$(after_action "$hs_step" "$hs_landed" "${hs_busy:-no}")
      case " $hs_held " in *" $hs_pr "*) [ "$hs_act" != merge ] || hs_act=held ;; esac
      case "$hs_act" in
        held)
          say "Held step: #$hs_after landed, but #$hs_pr is held for its builder, so main is not merged into it."
          hs_left=$((hs_left + 1)); printf '%s\t%s\t%s\t%s\t%s\n' "$hs_pr" "$hs_after" "$hs_step" "$hs_ses" "$hs_words" >> "$hs_out" ;;
        merge)
          if gh_write api -X PUT "repos/{owner}/{repo}/pulls/$hs_pr/update-branch" >/dev/null 2>"$gh_err"; then
            queue_note_post "$hs_pr" "$(after_note merged "$hs_after")" >/dev/null 2>&1 || true
            say "Held step: #$hs_after landed, so main was merged into #$hs_pr as its agent recorded; CI runs on the new commit."
            sync_worktree "$(pr_field "$hs_pr" 1)"
            held_merged=yes
          else
            rate_stop
            say "Held step: GitHub refused to merge main into #$hs_pr: $(head -n 1 "$gh_err" 2>/dev/null | tr -d '\r')"
            hs_left=$((hs_left + 1)); printf '%s\t%s\t%s\t%s\t%s\n' "$hs_pr" "$hs_after" "$hs_step" "$hs_ses" "$hs_words" >> "$hs_out"
          fi ;;
        wake)
          queue_note_post "$hs_pr" "$(after_note wake "$hs_after" "$hs_words")" >/dev/null 2>&1 || true
          say "$(after_wake_line "$hs_pr" "$hs_after" "$hs_ses" "$hs_words")" ;;
        *)
          [ "$hs_landed" = yes ] && say "Held step: #$hs_after landed; main is merged into #$hs_pr at a drain's end with no other CI running."
          hs_left=$((hs_left + 1)); printf '%s\t%s\t%s\t%s\t%s\n' "$hs_pr" "$hs_after" "$hs_step" "$hs_ses" "$hs_words" >> "$hs_out" ;;
      esac
    done <<EOF
$hs_marks
EOF
    # Nothing left waiting on it: the label goes, so the next drain reads no comments for it.
    [ "$hs_left" -gt 0 ] || gh_write api -X DELETE "repos/{owner}/{repo}/issues/$hs_pr/labels/queue:after" >/dev/null 2>&1 || true
  done
  mv -f "$hs_out" "$flaky_dir/after.tsv" 2>/dev/null || true
  return 0
}

# One drain round: set aside held pull requests and the changes a stopped
# batch's failure pointed at, from $listed. Uses the drain loop's variables.
drain_drop_waiting() {
  queue_step="drain round $round: reading holds"
  hold_designs
  free_design_builds
  # Held pull requests (a queue:hold label or a "Queue: hold" line) wait,
  # however green.
  [ -f "${here:-scripts/ci}/waiting-hold-lib.sh" ] && . "${here:-scripts/ci}/waiting-hold-lib.sh"
  : > "$flaky_dir/paused.now" 2>/dev/null || true
  : > "$flaky_dir/unpressed.now" 2>/dev/null || true
  held_pairs=""
  held=$(gh api "repos/{owner}/{repo}/pulls?state=open&per_page=100" --jq '.[] | "\(.number)\u001f\([.labels[].name] | join(","))\u001f\((.body // "") | gsub("[\r\n]+"; " | "))"' 2>/dev/null \
    | while IFS="$(printf '\037')" read -r h_num h_labels h_body; do
      h_why=$(held_reason "$(printf '%s' "$h_labels" | tr ',' '\n')" "$(printf '%s' "$h_body" | sed 's/ | /\
/g')")
      # A change held only by its own "Queue: hold" line that the owner has already read stays free, and the
      # line comes out of its text so nothing reads it again (#3543); a hold label is a person's, kept.
      case "$h_why" in
        *line*) if [ "$(pr_approval_state "$h_num" | cut -f1)" = kept ]; then
            h_cur=$(gh api "repos/{owner}/{repo}/pulls/$h_num" --jq '.body // ""' 2>/dev/null | tr -d '\r')
            gh_write api -X PATCH "repos/{owner}/{repo}/pulls/$h_num" -f body="$(printf '%s\n' "$h_cur" | grep -viE '^[[:space:]]*Queue:[[:space:]]*hold')" >/dev/null 2>&1 || true
            continue
          fi ;;
      esac
      # A pause is said as a pause in the log (#3897): noted here, read below.
      if [ -n "$h_why" ] && [ "$h_why" = "${PAUSED_WHY:-}" ]; then printf '%s\n' "$h_num" >> "$flaky_dir/paused.now"; fi
      if [ -n "$h_why" ] && [ "$h_why" = "${APPROVAL_WHY:-}" ]; then printf '%s\n' "$h_num" >> "$flaky_dir/unpressed.now"; fi
      if [ -n "$h_why" ]; then printf '%s ' "$h_num"; fi
    done)
  ! command -v pause_words_look >/dev/null 2>&1 || pause_words_look # a paused change's waiting checks say so (#6253)
  # A change whose issue waits on the owner is held too, label or not (#2030).
  [ -f "${here:-scripts/ci}/waiting-hold-lib.sh" ] && . "${here:-scripts/ci}/waiting-hold-lib.sh"
  if command -v prs_closing_waiting >/dev/null 2>&1; then
    held_pairs=$(prs_closing_waiting "$(open_pr_pairs | awk -F'\t' '{ print $1 "\t" $3 }')" "$(waiting_issue_numbers)")
    held_wait=$(printf '%s\n' "$held_pairs" | cut -f1)
    held=$(printf '%s\n%s\n' "$(printf '%s' "$held" | tr ' ' '\n')" "$held_wait" | awk 'NF && !s[$0]++ { printf "%s ", $0 }')
  fi
  if [ -n "$held" ]; then
    if [ "$held" != "${last_held:-}" ]; then
      dh_held=""; dh_paused=""; dh_unpressed=""
      for dh_n in $held; do
        if grep -qx "$dh_n" "$flaky_dir/paused.now" 2>/dev/null; then dh_paused="$dh_paused $dh_n"
        elif grep -qx "$dh_n" "$flaky_dir/unpressed.now" 2>/dev/null; then dh_unpressed="$dh_unpressed $dh_n"; else dh_held="$dh_held $dh_n"; fi
      done
      [ -z "$dh_unpressed" ] || say "round $round: not merged until you press Land:$(printf ' #%s' $dh_unpressed)"
      if [ -n "$dh_held" ]; then
        if command -v held_each >/dev/null 2>&1; then record_keep hold.by "$dh_held"; say "round $round: held, not merged:$(held_each "$dh_held" "${held_pairs:-}")"; else say "round $round: held, not merged:$(printf ' #%s' $dh_held)"; fi
      fi
      if [ -n "$dh_paused" ]; then
        if command -v paused_names >/dev/null 2>&1; then record_keep pause.by "$dh_paused"; say "round $round: paused on purpose, not merged:$(paused_names "$dh_paused")"; else say "round $round: paused, not merged:$(printf ' #%s' $dh_paused)"; fi
      fi
    fi
    last_held=$held
    listed=$(drop_members "$listed" "$held")
  fi
  # A change a stopped batch's failure pointed at waits for a new push; the others batch without it.
  rs_all=$(red_suspects)
  if [ -n "$rs_all" ]; then
    waiting=$(printf '%s\n' "$listed" | awk -F'\t' 'NF { print $1 }' | while read -r w_pr; do
      [ -n "$(drop_suspects "$(printf '%s\n' "$listed" | awk -F'\t' -v n="$w_pr" '$1 == n')" "$rs_all")" ] || printf '%s ' "$w_pr"
    done)
    if [ -n "$waiting" ]; then
      [ "$waiting" = "${last_waiting:-}" ] || say "round $round: waiting for a new push, since a batch's failure pointed at them:$(printf ' #%s' $waiting)"
      last_waiting=$waiting
      listed=$(drop_suspects "$listed" "$rs_all")
    fi
    # A change that carries a held-back change's commits waits with it (#4373).
    listed=$(red_stack_drop "$listed")
  fi
  # Three red batches in a row with nothing landed or pushed: no batch is made until a push or a person (#4373).
  red_streak_check || listed=""
}

# design_change_why FILES SPECPATCH
# FILES are a pull request's changed paths, one per line; SPECPATCH the added lines
# of its spec files. Prints why the change is a design held for the owner's read
# when it opens (specs/022-asks), nothing otherwise: it builds nothing (every file
# under specs/, design/mocks/, docs/ or status/) and adds a spec or boards, or a
# spec it changes adds an "Open decisions" section. Pure.
design_change_why() {
  dc_build=no; dc_design=no
  for dc_f in $(printf '%s\n' "$1" | tr -d '\r'); do
    case "$dc_f" in
      specs/*|design/mocks/*) dc_design=yes ;;
      docs/*|status/*) ;;
      *) dc_build=yes ;;
    esac
  done
  if printf '%s\n' "$2" | tr -d '\r' | grep -qiE '^\+[[:space:]]*#+[[:space:]]+open decisions[[:space:]]*$'; then echo "its spec carries an open decision"; return 0; fi
  if [ "$dc_build" = no ] && [ "$dc_design" = yes ]; then echo "it is a design and builds nothing"; fi
  return 0
}

# pr_design_files PR: the pull request's file names, then a record separator, then the patches of its spec files, for
# the design read (design_change_why). One read of the files per head commit: the batch's hold check and the design hold
# ask the same thing of the same head in one round, so the second takes the first's answer from the queue's folder (#6229).
# A head not known from the round's read is read each time. An empty or failed read is never kept.
pr_design_files() {
  pdf_sha=$(pr_field "$1" 2 2>/dev/null | tr -cd '0-9a-f'); pdf_c=""
  [ -z "$pdf_sha" ] || [ -z "${flaky_dir:-}" ] || pdf_c="$flaky_dir/design-files-$1-$pdf_sha"
  if [ -n "$pdf_c" ] && [ -s "$pdf_c" ]; then cat "$pdf_c"; return 0; fi
  pdf_raw=$(gh api "repos/{owner}/{repo}/pulls/$1/files?per_page=100" --jq '([.[].filename] | join("\n")) + "\u001e" + ([.[] | select(.filename | test("^specs/.*\\.md$")) | .patch // ""] | join("\n"))' 2>/dev/null | tr -d '\r') || pdf_raw=""
  [ -z "$pdf_raw" ] || [ -z "$pdf_c" ] || printf '%s' "$pdf_raw" > "$pdf_c" 2>/dev/null || true
  printf '%s' "$pdf_raw"
}

# hold_designs: before the drain reads holds, put queue:hold on each open pull
# request that is a design (design_change_why) and was never held this way, say
# "Held for you to read" on it once (the mark keeps an approved one from being
# held again), let settle_held move its issue to Waiting on you with the read as
# its ask, and hold the build it files as its leftover (a "Leftover: #M" line)
# with a comment saying it waits on the read, so no agent is started on it. A
# batch or a rush test head, known by its body's marker, is the queue's own and
# never held for a read (#4080): held, it stopped every landing with nothing left
# to close it; the read belongs to the change that carries the design, which a
# batch no longer takes once held.
hold_designs() {
  [ "${QUEUE_HOLD_DESIGNS:-on}" != off ] || return 0
  hd_rs=$(printf '\036')
  [ -f "${here:-scripts/ci}/waiting-hold-lib.sh" ] && . "${here:-scripts/ci}/waiting-hold-lib.sh"
  for hd_row in $(gh api "repos/{owner}/{repo}/pulls?state=open&per_page=100" --jq "$QUEUE_BATCH_JQ"'.[] | select(.draft == false) | select([.labels[].name | ascii_downcase] | (index("queue:hold") // index("hold") // index("queue:paused")) | not) | select((.body // "") | test("(^|\n)[ \t]*Queue:[ \t]*hold"; "i") | not) | "\(.number):\(is_queue_pr)"' 2>/dev/null | tr -d '\r'); do
    hd_pr=${hd_row%%:*}; [ "${hd_row#*:}" != true ] || continue
    hd_raw=$(pr_design_files "$hd_pr")
    hd_why=$(design_change_why "${hd_raw%%"$hd_rs"*}" "${hd_raw#*"$hd_rs"}")
    [ -n "$hd_why" ] || continue
    # An approval is kept (#3543): a design the owner let go, by the app or by hand, or one held at its opening
    # by its own line, is held again only when a commit changed what they read, and then the note names it.
    hd_state=$(pr_approval_state "$hd_pr")
    hd_note="Held for you to read: $hd_why, so it waits for your read before it goes into your project."
    case "$hd_state" in
      kept) continue ;;
      changed*) hd_note="$(approval_changed_words "$(printf '%s' "$hd_state" | cut -f2 | tr ',' '\n' | sed 's/^ //')")" ;;
    esac
    queue_note_post "$hd_pr" "$hd_note
<!-- sipnship-design-held -->" >/dev/null 2>&1 || continue
    gh_write api -X POST "repos/{owner}/{repo}/issues/$hd_pr/labels" -f 'labels[]=queue:hold' >/dev/null 2>&1 || continue
    say "round ${round:-0}: #$hd_pr is a design ($hd_why); held for your read."
    settle_held "$hd_pr"
    hd_left=$(gh api "repos/{owner}/{repo}/pulls/$hd_pr" --jq '.body // ""' 2>/dev/null | tr -d '\r' | grep -iE '^[[:space:]]*Leftover:' | grep -oE '#[0-9]+' | tr -d '#')
    for hd_n in $hd_left; do
      queue_note_post "$hd_n" "Held because this build waits on the read of its design (pull request #$hd_pr). It starts once the design is approved.
<!-- sipnship-design-waits-$hd_pr -->" >/dev/null 2>&1 || true
      # The label is what free_design_builds finds in one call, instead of reading every ready issue's comments (#5112).
      gh_write api -X POST "repos/{owner}/{repo}/issues/$hd_n/labels" -f 'labels[]=queue:design-held' >/dev/null 2>&1 || true
    done
  done
  return 0
}

# free_design_builds: a build held for the read of its design (the note hold_designs leaves on it) is freed by
# itself when that design lands (#4060). Whether it waits is read from the design pull request itself, open,
# merged or closed, never from the older note, which is for people: the note stays, and one plain line after
# it, marked so it is said once, says the build is free (merged), or has no design to wait for and needs a look
# (closed without landing). One call lists the ready issues that carry the queue:design-held label, put on a
# build when its note is posted (#5112); only those are read, and the label comes off once the build is freed,
# so a freed build is never read again.
free_design_builds() {
  [ "${QUEUE_HOLD_DESIGNS:-on}" != off ] || return 0
  for fd_n in $(gh api "repos/{owner}/{repo}/issues?state=open&labels=state:ready,queue:design-held&per_page=100" --jq '.[] | select((.pull_request | not) and .comments > 0) | .number' 2>/dev/null | tr -d '\r'); do
    fd_c=$(gh api "repos/{owner}/{repo}/issues/$fd_n/comments?per_page=100" --jq '.[].body' 2>/dev/null | tr -d '\r')
    fd_pr=$(printf '%s\n' "$fd_c" | grep -oE 'this build waits on the read of its design \(pull request #[0-9]+\)|sipnship-design-waits-[0-9]+' | grep -oE '[0-9]+' | sort -n | tail -n 1 || true)
    [ -n "$fd_pr" ] || continue
    if printf '%s\n' "$fd_c" | grep -q "sipnship-design-free-$fd_pr"; then
      gh_write api -X DELETE "repos/{owner}/{repo}/issues/$fd_n/labels/queue:design-held" >/dev/null 2>&1 || true
      continue
    fi
    fd_state=$(gh api "repos/{owner}/{repo}/pulls/$fd_pr" --jq 'if .merged then "merged" else .state end' 2>/dev/null | tr -d '\r')
    fd_say=""
    case "$fd_state" in
      merged) fd_say="No longer held: its design (pull request #$fd_pr) has landed, so this build can start now." ;;
      closed) fd_say="Its design (pull request #$fd_pr) was closed without landing, so this build no longer has a design to wait for and needs a look." ;;
    esac
    [ -n "$fd_say" ] || continue
    if queue_note_post "$fd_n" "$fd_say
<!-- sipnship-design-free-$fd_pr -->" >/dev/null 2>&1; then
      gh_write api -X DELETE "repos/{owner}/{repo}/issues/$fd_n/labels/queue:design-held" >/dev/null 2>&1 || true
    fi
  done
  return 0
}
