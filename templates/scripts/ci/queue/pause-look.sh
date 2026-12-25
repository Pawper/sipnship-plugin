#!/bin/sh
# The last look for a Pause, immediately before a change merges (#4090). Sourced by queue/requests.sh; functions only.

# pause_waiting LINES DONE PRS: the changes among PRS (numbers, spaces or lines) whose newest Pause or Resume still
# open is a Pause, one "pr<TAB>id<TAB>by" a line (#4090). LINES are the open requests, one "id kind pr by why" a line,
# oldest first; DONE the ids already answered. Whichever was asked last for a change stands: a Resume after a Pause
# takes it back, a Pause after a landing stops it.
pause_waiting() {
  printf '%s\n' "$2" > "${flaky_dir:-.}/.pw-done.$$" 2>/dev/null || true
  printf '%s\n' "$1" | tr -d '\r' | awk -F'\t' -v want=" $(printf '%s' "$3" | tr '\n' ' ') " -v df="${flaky_dir:-.}/.pw-done.$$" '
    BEGIN { while ((getline l < df) > 0) d[l] = 1 }
    ($2 == "pause" || $2 == "resume") && !($1 in d) && index(want, " " $3 " ") { if (!($3 in o)) o[$3] = ++n; k[$3] = $2; i[$3] = $1; b[$3] = $4 }
    END { for (p in k) if (k[p] == "pause") print o[p] "\t" p "\t" i[p] "\t" b[p] }' | sort -n | cut -f2-
  rm -f "${flaky_dir:-.}/.pw-done.$$" 2>/dev/null || true
}

# requests_pause_look PRS [labels-read]: the last look for a Pause, immediately before a merge (#4090). One read of the
# open requests covers every change in PRS (a batch's members). Each change whose newest Pause or Resume is a Pause
# is paused now, answered, and named in rpl_out (numbers, spaces). A read that fails is tried twice more,
# QUEUE_PAUSE_LOOK_WAIT seconds apart (3). Still unread, the queue goes by the pause label on GitHub itself, as
# "requests never stop the drain": read once for each change, unless the caller has just read them (second word
# "labels-read", a batch's members), and lands with one plain line saying so. Returns 0 to land, 1 when a Pause
# stands, 2 only when GitHub's own label read fails too (GitHub would refuse a landing as well).
requests_pause_look() {
  rpl_out=""; rpl_try=0
  requests_road_set
  while :; do
    rpl_lines=$(requests_open)
    [ -f "$flaky_dir/requests.unread" ] || break
    rpl_try=$((rpl_try + 1)); [ "$rpl_try" -lt 3 ] || break
    sleep "${QUEUE_PAUSE_LOOK_WAIT:-3}"
  done
  if [ -f "$flaky_dir/requests.unread" ]; then
    say "The requests could not be read, so the pause labels on GitHub were used to decide whether to land."
    if [ "${2:-}" != labels-read ]; then
      for rpl_pr in $1; do
        rpl_lab=$(gh api "repos/{owner}/{repo}/issues/$rpl_pr/labels" --jq '[.[].name] | join("\n")' 2>/dev/null) || return 2
        ! printf '%s\n' "$rpl_lab" | tr -d '\r' | grep -qix 'queue:paused' || rpl_out="$rpl_out${rpl_out:+ }$rpl_pr"
      done
    fi
    [ -z "$rpl_out" ] || return 1
    return 0
  fi
  rpl_rows=$(pause_waiting "$rpl_lines" "$(cat "$flaky_dir/requests.done" 2>/dev/null)" "$1")
  [ -n "$rpl_rows" ] || return 0
  while IFS="$tab" read -r rpl_pr rpl_id rpl_by; do
    [ -n "$rpl_pr" ] || continue
    requests_pause "$rpl_id" pause "$rpl_pr" "$rpl_by"
    rpl_out="$rpl_out${rpl_out:+ }$rpl_pr"
  done <<EOF
$rpl_rows
EOF
  return 1
}

# requests_pause_serial PR: one line before a change lands alone. Returns 1 (it does not land) when a Pause waits for
# it, or when neither the requests nor its label on GitHub could be read.
requests_pause_serial() {
  rps_rc=0; requests_pause_look "$1" || rps_rc=$?
  case "$rps_rc" in
    0) return 0 ;;
    1) say "#$1 is not landed: it is paused, so it waits until it is resumed." ;;
    *) say "#$1 is not landed this time: neither the requests nor its labels on GitHub could be read, and a landing cannot be taken back. The next round looks again." ;;
  esac
  return 1
}

# requests_pause_batch BATCH_PR MEMBERS: the same look for a batch, one read of the requests for all its members;
# their labels were read just before by batch_members_open, so an unreadable list adds no read and never closes the
# batch. Closes it as batch_members_open does, and returns 1, only when a Pause request stands for a member; sets
# bmo_out and bmo_why.
requests_pause_batch() {
  rpb_rc=0; requests_pause_look "$(printf '%s\n' "$2" | cut -f1)" labels-read || rpb_rc=$?
  [ "$rpb_rc" = 1 ] || return 0
  bmo_out=${rpl_out%% *}; bmo_why="a Pause was waiting for it when the batch was about to land; it joins no batch and lands only once it is resumed"
  close_pr "$1" "A pull request in this batch ($bmo_out) was paused after the batch was put together, so the batch is not merged. The next batch is built from what is still free to land."
  return 1
}
